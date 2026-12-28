import SwiftData
import SwiftUI

@main
struct MyMoneyApp: App {
    private let container = AppModelContainer.shared

    init() {
        try? DefaultDataSeeder.seedIfNeeded(in: container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }
}
