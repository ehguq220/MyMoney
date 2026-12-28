import Foundation
import SwiftData

struct IncomingTransactionCandidate {
    let date: Date
    let amount: Int
    let type: TransactionType
    let merchant: String
    let memo: String?
    let source: TransactionSource
    let account: Account?
    let category: Category?
    let rawInput: String
}

enum DeduplicationOutcome {
    case saved(Transaction)
    case merged(Transaction)
}

enum UnmergeError: LocalizedError, Sendable {
    case notMerged
    case missingRawPayload
    case invalidRawPayload(String)

    var errorDescription: String? {
        switch self {
        case .notMerged:
            return "병합된 거래가 아닙니다."
        case .missingRawPayload:
            return "병합 원본 데이터가 없어 해제할 수 없습니다."
        case .invalidRawPayload(let detail):
            return "병합 원본 데이터를 복원할 수 없습니다: \(detail)"
        }
    }
}

@MainActor
enum DeduplicationEngine {
    static let matchWindowSeconds: TimeInterval = 120

    static func canCrossSourceMerge(
        existingSource: TransactionSource,
        existingIsMerged: Bool,
        existingAmount: Int,
        existingType: TransactionType,
        existingDate: Date,
        candidateSource: TransactionSource,
        candidateAmount: Int,
        candidateType: TransactionType,
        candidateDate: Date
    ) -> Bool {
        // Safety Rule: never re-merge an already merged transaction.
        guard !existingIsMerged else { return false }

        // Safety Rule: strictly cross-source (applePay <-> notification ONLY).
        let isCrossSource =
            (existingSource == .applePay && candidateSource == .notification) ||
            (existingSource == .notification && candidateSource == .applePay)
        guard isCrossSource else { return false }

        // Exact amount and matching direction (e.g., never merge expense with refund).
        guard existingAmount == candidateAmount, existingType == candidateType else { return false }

        // Within 120 seconds absolute difference.
        return abs(existingDate.timeIntervalSince(candidateDate)) <= matchWindowSeconds
    }

    static func saveOrMerge(
        candidate: IncomingTransactionCandidate,
        in context: ModelContext
    ) throws -> DeduplicationOutcome {
        let lowerBound = candidate.date.addingTimeInterval(-matchWindowSeconds)
        let upperBound = candidate.date.addingTimeInterval(matchWindowSeconds)
        let targetAmount = candidate.amount
        let targetTypeRaw = candidate.type.rawValue

        let descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate {
                $0.amount == targetAmount &&
                $0.typeRaw == targetTypeRaw &&
                $0.isMerged == false &&
                $0.date >= lowerBound &&
                $0.date <= upperBound
            }
        )

        let nearbyTransactions = try context.fetch(descriptor)
        let matchingCandidates = nearbyTransactions.filter { existing in
            canCrossSourceMerge(
                existingSource: existing.source,
                existingIsMerged: existing.isMerged,
                existingAmount: existing.amount,
                existingType: existing.type,
                existingDate: existing.date,
                candidateSource: candidate.source,
                candidateAmount: candidate.amount,
                candidateType: candidate.type,
                candidateDate: candidate.date
            )
        }

        // Pick closest timestamp match if any cross-source match exists.
        if let existing = matchingCandidates.min(by: {
            abs($0.date.timeIntervalSince(candidate.date)) < abs($1.date.timeIntervalSince(candidate.date))
        }) {
            let merged = try merge(existing: existing, incoming: candidate, in: context)
            return .merged(merged)
        }

        let created = Transaction(
            date: candidate.date,
            amount: candidate.amount,
            type: candidate.type,
            merchant: candidate.merchant,
            memo: candidate.memo,
            source: candidate.source,
            account: candidate.account,
            category: candidate.category,
            isMerged: false,
            mergedRawSourcesJSON: nil
        )
        context.insert(created)
        try context.save()
        return .saved(created)
    }

    private static func merge(
        existing: Transaction,
        incoming: IncomingTransactionCandidate,
        in context: ModelContext
    ) throws -> Transaction {
        let existingSnapshot = MergedSourceSnapshot(
            originalId: existing.id,
            date: existing.date,
            amount: existing.amount,
            type: existing.type,
            merchant: existing.merchant,
            memo: existing.memo,
            source: existing.source,
            accountId: existing.account?.id,
            categoryId: existing.category?.id,
            rawInput: nil
        )

        let incomingSnapshot = MergedSourceSnapshot(
            originalId: UUID(),
            date: incoming.date,
            amount: incoming.amount,
            type: incoming.type,
            merchant: incoming.merchant,
            memo: incoming.memo,
            source: incoming.source,
            accountId: incoming.account?.id,
            categoryId: incoming.category?.id,
            rawInput: incoming.rawInput
        )

        let applePaySnapshot: MergedSourceSnapshot
        let notificationSnapshot: MergedSourceSnapshot
        let applePayAccount: Account?
        let notificationAccount: Account?
        let applePayCategory: Category?
        let notificationCategory: Category?

        if existing.source == .applePay {
            applePaySnapshot = existingSnapshot
            notificationSnapshot = incomingSnapshot
            applePayAccount = existing.account
            notificationAccount = incoming.account
            applePayCategory = existing.category
            notificationCategory = incoming.category
        } else {
            applePaySnapshot = incomingSnapshot
            notificationSnapshot = existingSnapshot
            applePayAccount = incoming.account
            notificationAccount = existing.account
            applePayCategory = incoming.category
            notificationCategory = existing.category
        }

        let payload = MergedRawSourcesPayload(
            applePay: applePaySnapshot,
            notification: notificationSnapshot
        )
        let payloadJSON = try encodeMergedPayload(payload)

        // Combine Apple Pay's exact timestamp & default account with Notification's detailed merchant & memo.
        let combinedMerchant: String
        let trimmedNotifMerchant = notificationSnapshot.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotifMerchant.isEmpty {
            combinedMerchant = trimmedNotifMerchant
        } else {
            combinedMerchant = applePaySnapshot.merchant
        }

        let combinedMemo = combineMemos(
            notificationMemo: notificationSnapshot.memo,
            applePayMemo: applePaySnapshot.memo
        )

        let preferredCategory = choosePreferredCategory(
            applePayCategory: applePayCategory,
            notificationCategory: notificationCategory
        )

        existing.date = applePaySnapshot.date
        existing.amount = applePaySnapshot.amount
        existing.type = applePaySnapshot.type
        existing.merchant = combinedMerchant
        existing.memo = combinedMemo
        existing.source = .applePay
        existing.account = applePayAccount ?? notificationAccount
        existing.category = preferredCategory
        existing.isMerged = true
        existing.mergedRawSourcesJSON = payloadJSON

        try context.save()
        return existing
    }

    static func unmerge(
        _ transaction: Transaction,
        in context: ModelContext
    ) throws -> (applePay: Transaction, notification: Transaction) {
        guard transaction.isMerged else {
            throw UnmergeError.notMerged
        }
        guard let rawJSON = transaction.mergedRawSourcesJSON else {
            throw UnmergeError.missingRawPayload
        }

        let payload = try decodeMergedPayload(rawJSON)

        let accountsById = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<Account>())).map { ($0.id, $0) }
        )
        let categoriesById = Dictionary(
            uniqueKeysWithValues: (try context.fetch(FetchDescriptor<Category>())).map { ($0.id, $0) }
        )

        // Restore the Apple Pay entry onto the existing transaction record.
        transaction.date = payload.applePay.date
        transaction.amount = payload.applePay.amount
        transaction.type = payload.applePay.type
        transaction.merchant = payload.applePay.merchant
        transaction.memo = payload.applePay.memo
        transaction.source = .applePay
        transaction.account = payload.applePay.accountId.flatMap { accountsById[$0] }
        transaction.category = payload.applePay.categoryId.flatMap { categoriesById[$0] }
        transaction.isMerged = false
        transaction.mergedRawSourcesJSON = nil

        // Recreate the Notification entry as a separate transaction.
        let notificationTransaction = Transaction(
            id: UUID(),
            date: payload.notification.date,
            amount: payload.notification.amount,
            type: payload.notification.type,
            merchant: payload.notification.merchant,
            memo: payload.notification.memo,
            source: .notification,
            account: payload.notification.accountId.flatMap { accountsById[$0] },
            category: payload.notification.categoryId.flatMap { categoriesById[$0] },
            isMerged: false,
            mergedRawSourcesJSON: nil
        )
        context.insert(notificationTransaction)
        try context.save()

        return (applePay: transaction, notification: notificationTransaction)
    }

    static func encodeMergedPayload(_ payload: MergedRawSourcesPayload) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(payload)
        return String(decoding: data, as: UTF8.self)
    }

    static func decodeMergedPayload(_ json: String) throws -> MergedRawSourcesPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = json.data(using: .utf8) else {
            throw UnmergeError.invalidRawPayload("UTF-8 인코딩 오류")
        }
        do {
            return try decoder.decode(MergedRawSourcesPayload.self, from: data)
        } catch {
            throw UnmergeError.invalidRawPayload(error.localizedDescription)
        }
    }

    private static func combineMemos(notificationMemo: String?, applePayMemo: String?) -> String? {
        let parts = [notificationMemo, applePayMemo]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        if parts.count == 2, parts[0] == parts[1] {
            return parts[0]
        }
        return parts.joined(separator: " · ")
    }

    private static func choosePreferredCategory(
        applePayCategory: Category?,
        notificationCategory: Category?
    ) -> Category? {
        if let notif = notificationCategory, notif.name != DefaultDataSeeder.uncategorizedName {
            return notif
        }
        if let ap = applePayCategory, ap.name != DefaultDataSeeder.uncategorizedName {
            return ap
        }
        return applePayCategory ?? notificationCategory
    }
}
