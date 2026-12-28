import Foundation
import SwiftData

@MainActor
enum DefaultDataSeeder {
    nonisolated static let uncategorizedName = "미분류"

    struct CategorySeed: Sendable {
        let name: String
        let sfSymbol: String
        let colorHex: String
        let isIncome: Bool
        let sortOrder: Int
    }

    static let defaultCategories: [CategorySeed] = [
        CategorySeed(name: "식비", sfSymbol: "fork.knife", colorHex: "#F97316", isIncome: false, sortOrder: 0),
        CategorySeed(name: "카페·간식", sfSymbol: "cup.and.saucer.fill", colorHex: "#A16207", isIncome: false, sortOrder: 1),
        CategorySeed(name: "교통", sfSymbol: "tram.fill", colorHex: "#3B82F6", isIncome: false, sortOrder: 2),
        CategorySeed(name: "쇼핑", sfSymbol: "bag.fill", colorHex: "#EC4899", isIncome: false, sortOrder: 3),
        CategorySeed(name: "생활·마트", sfSymbol: "cart.fill", colorHex: "#22C55E", isIncome: false, sortOrder: 4),
        CategorySeed(name: "의료·건강", sfSymbol: "cross.case.fill", colorHex: "#EF4444", isIncome: false, sortOrder: 5),
        CategorySeed(name: "문화·여가", sfSymbol: "ticket.fill", colorHex: "#8B5CF6", isIncome: false, sortOrder: 6),
        CategorySeed(name: "주거·통신", sfSymbol: "house.fill", colorHex: "#06B6D4", isIncome: false, sortOrder: 7),
        CategorySeed(name: "이체", sfSymbol: "arrow.left.arrow.right", colorHex: "#64748B", isIncome: false, sortOrder: 8),
        CategorySeed(name: uncategorizedName, sfSymbol: "questionmark.circle.fill", colorHex: "#9CA3AF", isIncome: false, sortOrder: 99),
        CategorySeed(name: "급여", sfSymbol: "banknote.fill", colorHex: "#10B981", isIncome: true, sortOrder: 100),
        CategorySeed(name: "용돈·기타수입", sfSymbol: "plus.circle.fill", colorHex: "#34D399", isIncome: true, sortOrder: 101),
        CategorySeed(name: "환급·캐시백", sfSymbol: "arrow.uturn.backward.circle.fill", colorHex: "#14B8A6", isIncome: true, sortOrder: 102),
    ]

    static func seedIfNeeded(in context: ModelContext) throws {
        let existingCategoryCount = try context.fetchCount(FetchDescriptor<Category>())
        if existingCategoryCount == 0 {
            for seed in defaultCategories {
                context.insert(
                    Category(
                        name: seed.name,
                        sfSymbol: seed.sfSymbol,
                        colorHex: seed.colorHex,
                        isIncome: seed.isIncome,
                        sortOrder: seed.sortOrder
                    )
                )
            }
        }

        let existingAccountCount = try context.fetchCount(FetchDescriptor<Account>())
        if existingAccountCount == 0 {
            context.insert(
                Account(
                    name: "기본 결제수단",
                    type: .credit,
                    isDefaultApplePay: true
                )
            )
        }

        if context.hasChanges {
            try context.save()
        }
    }

    static func ensureUncategorizedCategory(in context: ModelContext) throws -> Category {
        let targetName = uncategorizedName
        let descriptor = FetchDescriptor<Category>(
            predicate: #Predicate { $0.name == targetName }
        )
        if let existing = try context.fetch(descriptor).first {
            return existing
        }
        let created = Category(
            name: uncategorizedName,
            sfSymbol: "questionmark.circle.fill",
            colorHex: "#9CA3AF",
            isIncome: false,
            sortOrder: 99
        )
        context.insert(created)
        try context.save()
        return created
    }
}
