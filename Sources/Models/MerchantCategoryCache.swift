import Foundation
import SwiftData

@Model
final class MerchantCategoryCache {
    @Attribute(.unique) var normalizedMerchant: String
    var categoryId: UUID
    var updatedAt: Date

    init(
        normalizedMerchant: String,
        categoryId: UUID,
        updatedAt: Date = .now
    ) {
        self.normalizedMerchant = Self.normalize(normalizedMerchant)
        self.categoryId = categoryId
        self.updatedAt = updatedAt
    }

    static func normalize(_ raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of: "(주)", with: " ")
            .replacingOccurrences(of: "㈜", with: " ")
            .replacingOccurrences(of: "주식회사", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let collapsed = stripped
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        return collapsed
    }
}
