import Foundation
import SwiftData

struct MergedSourceSnapshot: Codable, Sendable, Equatable {
    let originalId: UUID
    let date: Date
    let amount: Int
    let type: TransactionType
    let merchant: String
    let memo: String?
    let source: TransactionSource
    let accountId: UUID?
    let categoryId: UUID?
    let rawInput: String?
}

struct MergedRawSourcesPayload: Codable, Sendable, Equatable {
    let applePay: MergedSourceSnapshot
    let notification: MergedSourceSnapshot
}

@Model
final class Transaction {
    @Attribute(.unique) var id: UUID
    var date: Date
    var amount: Int
    var typeRaw: String
    var merchant: String
    var memo: String?
    var sourceRaw: String
    var account: Account?
    var category: Category?
    var isMerged: Bool
    var mergedRawSourcesJSON: String?
    /// Stores pre-split total amount when Dutch Pay is applied; `nil` when not split.
    var originalAmount: Int?
    /// Stores divisor `N` for N-way split; `nil` for custom-amount split or when not split.
    var splitCount: Int?

    var isDutchPayApplied: Bool {
        originalAmount != nil
    }

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var source: TransactionSource {
        get { TransactionSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        date: Date = .now,
        amount: Int,
        type: TransactionType,
        merchant: String,
        memo: String? = nil,
        source: TransactionSource,
        account: Account? = nil,
        category: Category? = nil,
        isMerged: Bool = false,
        mergedRawSourcesJSON: String? = nil,
        originalAmount: Int? = nil,
        splitCount: Int? = nil
    ) {
        self.id = id
        self.date = date
        self.amount = amount
        self.typeRaw = type.rawValue
        self.merchant = merchant
        self.memo = memo
        self.sourceRaw = source.rawValue
        self.account = account
        self.category = category
        self.isMerged = isMerged
        self.mergedRawSourcesJSON = mergedRawSourcesJSON
        self.originalAmount = originalAmount
        self.splitCount = splitCount
    }

    func applyDutchPay(divisor: Int) {
        let baseTotal = originalAmount ?? amount
        let result = DutchPayCalculator.split(originalAmount: baseTotal, divisor: divisor)
        self.originalAmount = baseTotal
        self.splitCount = result.divisor
        self.amount = result.roundedShare
    }

    func applyDutchPay(customShare: Int) {
        let baseTotal = originalAmount ?? amount
        self.originalAmount = baseTotal
        self.splitCount = nil
        self.amount = max(0, customShare)
    }

    func clearDutchPay() {
        guard let original = originalAmount else { return }
        self.amount = original
        self.originalAmount = nil
        self.splitCount = nil
    }
}
