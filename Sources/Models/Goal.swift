import Foundation
import SwiftData

@Model
final class Goal {
    @Attribute(.unique) var id: UUID
    var title: String
    var sfSymbol: String
    var targetAmount: Int
    var currentAmount: Int
    var createdAt: Date

    var progress: Double {
        guard targetAmount > 0 else { return 0 }
        return min(max(Double(currentAmount) / Double(targetAmount), 0), 1)
    }

    var progressPercentage: Int {
        Int((progress * 100).rounded())
    }

    init(
        id: UUID = UUID(),
        title: String,
        sfSymbol: String = "target",
        targetAmount: Int,
        currentAmount: Int = 0,
        createdAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.sfSymbol = sfSymbol
        self.targetAmount = max(0, targetAmount)
        self.currentAmount = max(0, currentAmount)
        self.createdAt = createdAt
    }
}
