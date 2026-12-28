import Foundation
import SwiftData

@Model
final class ShortcutDebugLog {
    @Attribute(.unique) var id: UUID
    var timestamp: Date
    var sourceRaw: String
    var rawInput: String
    var statusRaw: String
    var reason: String

    var source: ShortcutLogSource {
        get { ShortcutLogSource(rawValue: sourceRaw) ?? .notification }
        set { sourceRaw = newValue.rawValue }
    }

    var status: ShortcutLogStatus {
        get { ShortcutLogStatus(rawValue: statusRaw) ?? .failed }
        set { statusRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        source: ShortcutLogSource,
        rawInput: String,
        status: ShortcutLogStatus,
        reason: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sourceRaw = source.rawValue
        self.rawInput = rawInput
        self.statusRaw = status.rawValue
        self.reason = reason
    }
}
