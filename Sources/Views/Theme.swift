import SwiftUI
import UIKit

enum AppTheme {
    static let background = Color.black
    static let surface = Color(red: 0.08, green: 0.08, blue: 0.09)
    static let surfaceElevated = Color(red: 0.13, green: 0.13, blue: 0.15)
    static let border = Color.white.opacity(0.08)
    static let primaryText = Color.white
    static let secondaryText = Color(white: 0.62)
    static let tertiaryText = Color(white: 0.42)

    static let incomeAccent = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let refundAccent = Color(red: 0.18, green: 0.78, blue: 0.75)
    static let warningAccent = Color(red: 0.96, green: 0.68, blue: 0.24)
    static let dangerAccent = Color(red: 0.97, green: 0.44, blue: 0.44)
    static let transferAccent = Color(red: 0.58, green: 0.64, blue: 0.72)
    static let toggleLavender = Color(red: 0.56, green: 0.51, blue: 0.91) // #8E82E8

    static let curatedCategoryColors: [String] = [
        "#F97316", "#A16207", "#3B82F6", "#EC4899",
        "#22C55E", "#EF4444", "#8B5CF6", "#06B6D4",
        "#64748B", "#10B981", "#14B8A6", "#EAB308",
        "#9CA3AF", "#F43F5E",
    ]

    static let curatedCategorySymbols: [String] = [
        // Food & Cafe
        "fork.knife", "cup.and.saucer.fill", "takeoutbag.and.cup.and.straw.fill", "wineglass.fill", "birthday.cake.fill",
        // Groceries & Daily Life
        "cart.fill", "basket.fill", "bag.fill", "tshirt.fill", "scissors",
        // Transport & Travel
        "tram.fill", "bus.fill", "car.fill", "fuelpump.fill", "bicycle", "airplane", "suitcase.fill",
        // Housing, Utilities & Tech
        "house.fill", "bolt.fill", "drop.fill", "wifi", "iphone", "laptopcomputer",
        // Health, Fitness & Pets
        "cross.case.fill", "pills.fill", "heart.fill", "dumbbell.fill", "pawprint.fill",
        // Leisure, Culture & Education
        "ticket.fill", "film.fill", "music.note", "gamecontroller.fill", "book.fill", "graduationcap.fill",
        // Social, Subscriptions & Finance
        "gift.fill", "person.2.fill", "repeat", "creditcard.fill", "arrow.left.arrow.right",
        "banknote.fill", "chart.line.uptrend.xyaxis", "plus.circle.fill", "arrow.uturn.backward.circle.fill",
        "star.fill", "tag.fill", "questionmark.circle.fill",
    ]

    static let curatedGoalSymbols: [String] = [
        "target", "shield.fill", "airplane", "house.fill",
        "car.fill", "laptopcomputer", "gift.fill", "graduationcap.fill",
        "heart.fill", "banknote.fill", "star.fill", "sparkles",
    ]
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)

        let r, g, b: Double
        switch cleaned.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        default:
            r = 0.6
            g = 0.6
            b = 0.6
        }
        self.init(red: r, green: g, blue: b)
    }

    /// Converts this SwiftUI Color to an uppercase 6-digit `#RRGGBB` sRGB hex string.
    func toHexString() -> String? {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0

        if let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = uiColor.cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
           let components = converted.components
        {
            if components.count >= 3 {
                r = components[0]
                g = components[1]
                b = components[2]
            } else if components.count >= 1 {
                r = components[0]
                g = components[0]
                b = components[0]
            } else {
                return nil
            }
        } else if !uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return nil
        }

        let ri = Int((min(max(r, 0), 1) * 255.0).rounded())
        let gi = Int((min(max(g, 0), 1) * 255.0).rounded())
        let bi = Int((min(max(b, 0), 1) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

enum KRWFormatter {
    static func format(_ amount: Int) -> String {
        "\(amount.formatted(.number.grouping(.automatic)))원"
    }

    static func won(_ amount: Int) -> String {
        let sign = amount < 0 ? "-" : ""
        return "\(sign)₩\(abs(amount).formatted(.number.grouping(.automatic)))"
    }

    static func formatSigned(_ amount: Int, type: TransactionType) -> String {
        let absFormatted = format(abs(amount))
        switch type {
        case .expense:
            return "-\(absFormatted)"
        case .income, .refund:
            return "+\(absFormatted)"
        case .transfer:
            return absFormatted
        }
    }

    static func compact(_ amount: Int) -> String {
        let absValue = abs(amount)
        if absValue >= 10_000 {
            let man = Double(absValue) / 10_000.0
            if man >= 10 || man.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(man.rounded()))만"
            }
            return String(format: "%.1f만", man)
        } else if absValue >= 1_000 {
            let chun = Double(absValue) / 1_000.0
            if chun.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(chun))천"
            }
            return String(format: "%.1f천", chun)
        }
        return "\(absValue)"
    }
}

extension View {
    func darkCardStyle(cornerRadius: CGFloat = 20) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppTheme.border, lineWidth: 1)
            )
    }
}
