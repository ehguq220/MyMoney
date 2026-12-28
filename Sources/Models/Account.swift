import Foundation
import SwiftData

@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeRaw: String
    var isDefaultApplePay: Bool
    var createdAt: Date

    @Relationship(deleteRule: .nullify, inverse: \Transaction.account)
    var transactions: [Transaction] = []

    @Relationship(deleteRule: .nullify, inverse: \RecurringRule.account)
    var recurringRules: [RecurringRule] = []

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .credit }
        set { typeRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        name: String,
        type: AccountType,
        isDefaultApplePay: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.typeRaw = type.rawValue
        self.isDefaultApplePay = isDefaultApplePay
        self.createdAt = createdAt
    }
}
