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
            ContentView()
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }
}

struct ContentView: View {
    @Query private var accounts: [Account]
    @Query private var categories: [Category]
    @Query private var transactions: [Transaction]
    @Query private var logs: [ShortcutDebugLog]

    private var appVersion: String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(shortVersion) (\(buildNumber))"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 16) {
                Text("MyMoney")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(.white)

                Text("Phase 2 Core Pipeline Ready · \(appVersion)")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)

                HStack(spacing: 20) {
                    statItem(label: "계좌", count: accounts.count)
                    statItem(label: "카테고리", count: categories.count)
                    statItem(label: "거래", count: transactions.count)
                    statItem(label: "로그", count: logs.count)
                }
                .padding(.top, 8)
            }
            .padding()
        }
    }

    private func statItem(label: String, count: Int) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(try! AppModelContainer.makeInMemoryContainer())
        .preferredColorScheme(.dark)
}
