import Foundation
import SwiftData

@Model
final class Category {
    @Attribute(.unique) var id: UUID
    var name: String
    var sfSymbol: String
    var colorHex: String
    var isIncome: Bool
    var sortOrder: Int

    @Relationship(deleteRule: .nullify, inverse: \Transaction.category)
    var transactions: [Transaction] = []

    @Relationship(deleteRule: .nullify, inverse: \RecurringRule.category)
    var recurringRules: [RecurringRule] = []

    init(
        id: UUID = UUID(),
        name: String,
        sfSymbol: String,
        colorHex: String,
        isIncome: Bool = false,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.sfSymbol = sfSymbol
        self.colorHex = colorHex
        self.isIncome = isIncome
        self.sortOrder = sortOrder
    }
}
