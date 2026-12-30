import AppIntents
import Foundation
import SwiftData

struct AccountAppEntity: AppEntity, Sendable {
    let id: UUID
    let name: String
    let typeDisplayName: String
    let sfSymbol: String

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "계좌")
    static let defaultQuery = AccountEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(typeDisplayName)",
            image: .init(systemName: sfSymbol)
        )
    }
}

struct AccountEntityQuery: EntityStringQuery, Sendable {
    func entities(for identifiers: [UUID]) async throws -> [AccountAppEntity] {
        let all = await Self.fetchAllEntities()
        let idSet = Set(identifiers)
        return all.filter { idSet.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [AccountAppEntity] {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = await Self.fetchAllEntities()
        guard !trimmed.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    func suggestedEntities() async throws -> [AccountAppEntity] {
        await Self.fetchAllEntities()
    }

    @MainActor
    private static func fetchAllEntities() -> [AccountAppEntity] {
        let context = ModelContext(AppModelContainer.shared)
        try? DefaultDataSeeder.seedIfNeeded(in: context)
        let descriptor = FetchDescriptor<Account>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        let accounts = (try? context.fetch(descriptor)) ?? []
        return accounts.map { account in
            AccountAppEntity(
                id: account.id,
                name: account.name,
                typeDisplayName: account.type.displayName,
                sfSymbol: account.type.sfSymbol
            )
        }
    }
}
