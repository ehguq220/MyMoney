import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BackupPayload: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let exportedAt: Date
    let accounts: [AccountDTO]
    let categories: [CategoryDTO]
    let transactions: [TransactionDTO]
    let merchantCategoryCaches: [MerchantCategoryCacheDTO]
    let shortcutDebugLogs: [ShortcutDebugLogDTO]

    struct AccountDTO: Codable, Sendable, Equatable {
        let id: UUID
        let name: String
        let type: AccountType
        let isDefaultApplePay: Bool
        let createdAt: Date
    }

    struct CategoryDTO: Codable, Sendable, Equatable {
        let id: UUID
        let name: String
        let sfSymbol: String
        let colorHex: String
        let isIncome: Bool
        let sortOrder: Int
    }

    struct TransactionDTO: Codable, Sendable, Equatable {
        let id: UUID
        let date: Date
        let amount: Int
        let type: TransactionType
        let merchant: String
        let memo: String?
        let source: TransactionSource
        let accountId: UUID?
        let categoryId: UUID?
        let isMerged: Bool
        let mergedRawSourcesJSON: String?
    }

    struct MerchantCategoryCacheDTO: Codable, Sendable, Equatable {
        let normalizedMerchant: String
        let categoryId: UUID
        let updatedAt: Date
    }

    struct ShortcutDebugLogDTO: Codable, Sendable, Equatable {
        let id: UUID
        let timestamp: Date
        let source: ShortcutLogSource
        let rawInput: String
        let status: ShortcutLogStatus
        let reason: String
    }
}

struct BackupRestoreSummary: Sendable, Equatable {
    let accountCount: Int
    let categoryCount: Int
    let transactionCount: Int
    let cacheCount: Int
    let logCount: Int
}

enum BackupCodecError: LocalizedError, Sendable {
    case unsupportedSchemaVersion(Int)
    case corruptedData(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "지원하지 않는 백업 버전입니다 (v\(version))."
        case .corruptedData(let message):
            return "백업 파일을 읽을 수 없습니다: \(message)"
        }
    }
}

struct BackupFileDocument: FileDocument, Sendable {
    static let readableContentTypes: [UTType] = [.json]

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let fileData = configuration.file.regularFileContents else {
            throw BackupCodecError.corruptedData("파일 내용이 비어 있습니다.")
        }
        self.data = fileData
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum BackupCodec {
    static func defaultFilename(for date: Date = .now, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let year = components.year ?? 2026
        let month = components.month ?? 1
        let day = components.day ?? 1
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(
            format: "AnyMoneyBackup_%04d%02d%02d_%02d%02d.json",
            year, month, day, hour, minute
        )
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func encode(_ payload: BackupPayload) throws -> Data {
        try makeEncoder().encode(payload)
    }

    static func decode(_ data: Data) throws -> BackupPayload {
        let payload: BackupPayload
        do {
            payload = try makeDecoder().decode(BackupPayload.self, from: data)
        } catch {
            throw BackupCodecError.corruptedData(error.localizedDescription)
        }

        guard payload.schemaVersion <= BackupPayload.currentSchemaVersion else {
            throw BackupCodecError.unsupportedSchemaVersion(payload.schemaVersion)
        }
        return payload
    }

    @MainActor
    static func exportBackup(from context: ModelContext, exportedAt: Date = .now) throws -> Data {
        let accounts = try context.fetch(
            FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        )
        let categories = try context.fetch(
            FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder, order: .forward)])
        )
        let transactions = try context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        )
        let caches = try context.fetch(
            FetchDescriptor<MerchantCategoryCache>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        )
        let logs = try context.fetch(
            FetchDescriptor<ShortcutDebugLog>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        )

        let payload = BackupPayload(
            schemaVersion: BackupPayload.currentSchemaVersion,
            exportedAt: exportedAt,
            accounts: accounts.map {
                BackupPayload.AccountDTO(
                    id: $0.id,
                    name: $0.name,
                    type: $0.type,
                    isDefaultApplePay: $0.isDefaultApplePay,
                    createdAt: $0.createdAt
                )
            },
            categories: categories.map {
                BackupPayload.CategoryDTO(
                    id: $0.id,
                    name: $0.name,
                    sfSymbol: $0.sfSymbol,
                    colorHex: $0.colorHex,
                    isIncome: $0.isIncome,
                    sortOrder: $0.sortOrder
                )
            },
            transactions: transactions.map {
                BackupPayload.TransactionDTO(
                    id: $0.id,
                    date: $0.date,
                    amount: $0.amount,
                    type: $0.type,
                    merchant: $0.merchant,
                    memo: $0.memo,
                    source: $0.source,
                    accountId: $0.account?.id,
                    categoryId: $0.category?.id,
                    isMerged: $0.isMerged,
                    mergedRawSourcesJSON: $0.mergedRawSourcesJSON
                )
            },
            merchantCategoryCaches: caches.map {
                BackupPayload.MerchantCategoryCacheDTO(
                    normalizedMerchant: $0.normalizedMerchant,
                    categoryId: $0.categoryId,
                    updatedAt: $0.updatedAt
                )
            },
            shortcutDebugLogs: logs.prefix(ShortcutLogStore.maxLogCount).map {
                BackupPayload.ShortcutDebugLogDTO(
                    id: $0.id,
                    timestamp: $0.timestamp,
                    source: $0.source,
                    rawInput: $0.rawInput,
                    status: $0.status,
                    reason: $0.reason
                )
            }
        )

        return try encode(payload)
    }

    @MainActor
    static func restoreBackup(from data: Data, into context: ModelContext) throws -> BackupRestoreSummary {
        // Validate the full payload before modifying any existing SwiftData state.
        let payload = try decode(data)

        // Delete existing models cleanly (transactions first so relationships release cleanly).
        for tx in try context.fetch(FetchDescriptor<Transaction>()) {
            context.delete(tx)
        }
        for cache in try context.fetch(FetchDescriptor<MerchantCategoryCache>()) {
            context.delete(cache)
        }
        for log in try context.fetch(FetchDescriptor<ShortcutDebugLog>()) {
            context.delete(log)
        }
        for account in try context.fetch(FetchDescriptor<Account>()) {
            context.delete(account)
        }
        for category in try context.fetch(FetchDescriptor<Category>()) {
            context.delete(category)
        }

        var accountsById: [UUID: Account] = [:]
        var hasAssignedDefaultApplePay = false
        for dto in payload.accounts {
            let isDefault = dto.isDefaultApplePay && !hasAssignedDefaultApplePay
            if isDefault {
                hasAssignedDefaultApplePay = true
            }
            let account = Account(
                id: dto.id,
                name: dto.name,
                type: dto.type,
                isDefaultApplePay: isDefault,
                createdAt: dto.createdAt
            )
            context.insert(account)
            accountsById[dto.id] = account
        }

        var categoriesById: [UUID: Category] = [:]
        for dto in payload.categories {
            let category = Category(
                id: dto.id,
                name: dto.name,
                sfSymbol: dto.sfSymbol,
                colorHex: dto.colorHex,
                isIncome: dto.isIncome,
                sortOrder: dto.sortOrder
            )
            context.insert(category)
            categoriesById[dto.id] = category
        }

        for dto in payload.transactions {
            let transaction = Transaction(
                id: dto.id,
                date: dto.date,
                amount: dto.amount,
                type: dto.type,
                merchant: dto.merchant,
                memo: dto.memo,
                source: dto.source,
                account: dto.accountId.flatMap { accountsById[$0] },
                category: dto.categoryId.flatMap { categoriesById[$0] },
                isMerged: dto.isMerged,
                mergedRawSourcesJSON: dto.mergedRawSourcesJSON
            )
            context.insert(transaction)
        }

        // Deduplicate cache keys defensively in case an edited backup file repeats a key.
        var seenCacheKeys: Set<String> = []
        var restoredCacheCount = 0
        for dto in payload.merchantCategoryCaches {
            let key = MerchantCategoryCache.normalize(dto.normalizedMerchant)
            guard !key.isEmpty, seenCacheKeys.insert(key).inserted else { continue }
            let cache = MerchantCategoryCache(
                normalizedMerchant: key,
                categoryId: dto.categoryId,
                updatedAt: dto.updatedAt
            )
            context.insert(cache)
            restoredCacheCount += 1
        }

        let sortedLogs = payload.shortcutDebugLogs
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(ShortcutLogStore.maxLogCount)
        for dto in sortedLogs {
            let log = ShortcutDebugLog(
                id: dto.id,
                timestamp: dto.timestamp,
                source: dto.source,
                rawInput: dto.rawInput,
                status: dto.status,
                reason: dto.reason
            )
            context.insert(log)
        }

        try context.save()

        return BackupRestoreSummary(
            accountCount: payload.accounts.count,
            categoryCount: payload.categories.count,
            transactionCount: payload.transactions.count,
            cacheCount: restoredCacheCount,
            logCount: sortedLogs.count
        )
    }
}
