import Foundation
import SwiftData

@Model
final class Budget {
    @Attribute(.unique) var id: UUID
    /// `nil` represents the overall monthly budget; non-nil targets a specific `Category.id`.
    var categoryId: UUID?
    var monthlyLimit: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        categoryId: UUID? = nil,
        monthlyLimit: Int,
        createdAt: Date = .now
    ) {
        self.id = id
        self.categoryId = categoryId
        self.monthlyLimit = max(0, monthlyLimit)
        self.createdAt = createdAt
    }
}
