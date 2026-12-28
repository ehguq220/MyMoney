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
        mergedRawSourcesJSON: String? = nil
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
    }
}
