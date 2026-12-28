import Foundation
import SwiftData

enum AppModelContainer {
    static let schema = Schema([
        Account.self,
        Category.self,
        Transaction.self,
        MerchantCategoryCache.self,
        ShortcutDebugLog.self,
        Budget.self,
        Goal.self,
        RecurringRule.self,
    ])

    static let shared: ModelContainer = {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize MyMoney ModelContainer: \(error)")
        }
    }()

    static func makeInMemoryContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
