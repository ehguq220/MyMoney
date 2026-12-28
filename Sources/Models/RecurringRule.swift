import Foundation
import SwiftData

@Model
final class RecurringRule {
    @Attribute(.unique) var id: UUID
    var name: String
    var amount: Int
    var cycleRaw: String
    var billingDay: Int
    var billingMonth: Int?
    var category: Category?
    var account: Account?
    var isActive: Bool

    var cycle: RecurringCycle {
        get { RecurringCycle(rawValue: cycleRaw) ?? .monthly }
        set { cycleRaw = newValue.rawValue }
    }

    /// Monthly normalized cost (yearly rules converted via `amount / 12`).
    var monthlyNormalizedAmount: Int {
        switch cycle {
        case .monthly:
            return amount
        case .yearly:
            return amount / 12
        }
    }

    init(
        id: UUID = UUID(),
        name: String,
        amount: Int,
        cycle: RecurringCycle = .monthly,
        billingDay: Int = 1,
        billingMonth: Int? = nil,
        category: Category? = nil,
        account: Account? = nil,
        isActive: Bool = true
    ) {
        self.id = id
        self.name = name
        self.amount = max(0, amount)
        self.cycleRaw = cycle.rawValue
        self.billingDay = min(max(billingDay, 1), 31)
        self.billingMonth = billingMonth.map { min(max($0, 1), 12) }
        self.category = category
        self.account = account
        self.isActive = isActive
    }
}
