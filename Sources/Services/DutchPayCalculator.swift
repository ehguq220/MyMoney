import Foundation

struct DutchPaySplitResult: Sendable, Equatable {
    let originalAmount: Int
    let divisor: Int
    let roundedShare: Int
    let exactValue: Double

    /// Exact divided value formatted to 3 decimal places with grouping separator (e.g. `3,333.333원`).
    var exactFormatted: String {
        Self.formatThreeDecimals(exactValue)
    }

    static func formatThreeDecimals(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.minimumFractionDigits = 3
        formatter.maximumFractionDigits = 3
        formatter.roundingMode = .halfUp
        if let formatted = formatter.string(from: NSNumber(value: value)) {
            return "\(formatted)원"
        }
        return String(format: "%.3f원", value)
    }
}

enum DutchPayCalculator {
    /// Divides `originalAmount` equally among `divisor` people using half-up integer rounding.
    static func split(originalAmount: Int, divisor: Int) -> DutchPaySplitResult {
        let safeOriginal = max(0, originalAmount)
        let safeDivisor = max(1, divisor)
        let exact = Double(safeOriginal) / Double(safeDivisor)
        let rounded = Int(exact.rounded(.toNearestOrAwayFromZero))
        return DutchPaySplitResult(
            originalAmount: safeOriginal,
            divisor: safeDivisor,
            roundedShare: rounded,
            exactValue: exact
        )
    }
}
