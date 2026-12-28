import Foundation
import SwiftData

@MainActor
enum ShortcutLogStore {
    static let maxLogCount = 50

    @discardableResult
    static func append(
        source: ShortcutLogSource,
        rawInput: String,
        status: ShortcutLogStatus,
        reason: String,
        timestamp: Date = .now,
        in context: ModelContext
    ) throws -> ShortcutDebugLog {
        let log = ShortcutDebugLog(
            timestamp: timestamp,
            source: source,
            rawInput: rawInput,
            status: status,
            reason: reason
        )
        context.insert(log)
        try pruneOldLogs(in: context)
        try context.save()
        return log
    }

    static func pruneOldLogs(in context: ModelContext) throws {
        let descriptor = FetchDescriptor<ShortcutDebugLog>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        let allLogs = try context.fetch(descriptor)
        guard allLogs.count > maxLogCount else { return }
        for staleLog in allLogs.dropFirst(maxLogCount) {
            context.delete(staleLog)
        }
    }
}
