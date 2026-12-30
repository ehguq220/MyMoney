import Foundation

struct SplitNotificationMessage: Sendable, Equatable {
    let title: String
    let subtitle: String?
    let body: String
}

enum NotificationMessageSplitter {
    /// Splits a unified Shortcuts notification string (e.g. `[제목] / [부제] / [본문]`,
    /// `[제목] / [본문]`, `[제목]//[본문]`, or multi-line `[제목]\n[본문]`) into
    /// `(title, subtitle, body)` without breaking pipe-delimited (`|`) notification bodies.
    static func split(_ rawMessage: String) -> SplitNotificationMessage {
        let normalizedLineEndings = rawMessage
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let trimmedWhole = normalizedLineEndings.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedWhole.isEmpty else {
            return SplitNotificationMessage(title: "", subtitle: nil, body: "")
        }

        // 1. Primary Shortcuts format: `[제목] / [부제] / [본문]` or `[제목] / [본문]`
        // Keep leading horizontal whitespace intact so empty-title `" /  / <body>"` still splits.
        let lineTrimmed = normalizedLineEndings.trimmingCharacters(in: .newlines)
        if let slashSplit = splitBySlashDelimiter(lineTrimmed) {
            return slashSplit
        }

        // 2. Compact empty-subtitle format without spaces: `[제목]//[본문]`
        if let doubleSlashRange = trimmedWhole.range(of: "//") {
            let left = String(trimmedWhole[..<doubleSlashRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(trimmedWhole[doubleSlashRange.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.contains("|") || right.contains("|") {
                return SplitNotificationMessage(title: left, subtitle: nil, body: right)
            }
        }

        // 3. Multi-line format: `[제목]\n[본문]` (only when first line isn't already a `|`-delimited body)
        let lines = trimmedWhole
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if lines.count >= 2, !lines[0].contains("|") {
            let first = lines[0]
            let rest = lines.dropFirst().joined(separator: "\n")
            return SplitNotificationMessage(title: first, subtitle: nil, body: rest)
        }

        // 4. Single body-only message
        return SplitNotificationMessage(title: "", subtitle: nil, body: trimmedWhole)
    }

    private static func splitBySlashDelimiter(_ text: String) -> SplitNotificationMessage? {
        guard let firstRange = text.range(of: " / ") else {
            return nil
        }

        let part1Raw = String(text[..<firstRange.lowerBound])
        let remainder1 = text[firstRange.upperBound...]

        var parts: [String] = [part1Raw]

        if remainder1.hasPrefix("/ ") {
            // Handles single-space empty subtitle: `"제목 / / 본문"` (even if body itself contains `" / "`)
            parts.append("")
            parts.append(String(remainder1.dropFirst(2)))
        } else if remainder1 == "/" {
            parts.append("")
            parts.append("")
        } else if let secondRange = remainder1.range(of: " / ") {
            parts.append(String(remainder1[..<secondRange.lowerBound]))
            parts.append(String(remainder1[secondRange.upperBound...]))
        } else {
            parts.append(String(remainder1))
        }

        let trimmedParts = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        // Guard: if the first part already contains `|` and none of the remaining parts do,
        // the `" / "` occurred inside a body-only notification (e.g. merchant name `"카페 A / B"`).
        let laterHasPipe = trimmedParts.dropFirst().contains { $0.contains("|") }
        if trimmedParts[0].contains("|") && !laterHasPipe {
            return nil
        }

        if trimmedParts.count == 3 {
            let title = trimmedParts[0]
            let subtitle = trimmedParts[1].isEmpty ? nil : trimmedParts[1]
            let body = trimmedParts[2]
            return SplitNotificationMessage(title: title, subtitle: subtitle, body: body)
        } else {
            let title = trimmedParts[0]
            let body = trimmedParts[1]
            return SplitNotificationMessage(title: title, subtitle: nil, body: body)
        }
    }
}
