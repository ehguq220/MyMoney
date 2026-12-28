import Foundation

struct AggregatableTransaction: Sendable, Equatable {
    let date: Date
    let amount: Int
    let type: TransactionType

    init(date: Date, amount: Int, type: TransactionType) {
        self.date = date
        self.amount = amount
        self.type = type
    }
}

struct MonthlySummary: Sendable, Equatable {
    let year: Int
    let month: Int
    let grossExpense: Int
    let totalRefund: Int
    let netExpense: Int
    let totalIncome: Int
    let totalTransfer: Int
    let elapsedDays: Int
    let totalDaysInMonth: Int
    let previousMonthSamePeriodNetExpense: Int

    var differenceFromPreviousMonth: Int {
        netExpense - previousMonthSamePeriodNetExpense
    }

    var elapsedDayIndicator: String {
        "\(elapsedDays)/\(totalDaysInMonth)일"
    }
}

struct DailySpending: Sendable, Equatable, Identifiable {
    let date: Date
    let weekdayIndex: Int // 0 = Sun ... 6 = Sat
    let weekdayLabel: String
    let grossExpense: Int
    let totalRefund: Int
    let netExpense: Int
    let transactionCount: Int

    var id: Date { date }
}

struct WeeklySummary: Sendable, Equatable {
    let weekStartDate: Date
    let days: [DailySpending]

    var totalNetExpense: Int {
        days.reduce(0) { $0 + $1.netExpense }
    }

    var maxDailyNetExpense: Int {
        days.map { max(0, $0.netExpense) }.max() ?? 0
    }
}

enum TransactionAggregator {
    private static let koreanWeekdays = ["일", "월", "화", "수", "목", "금", "토"]

    @MainActor
    static func snapshot(_ transactions: [Transaction]) -> [AggregatableTransaction] {
        transactions.map {
            AggregatableTransaction(date: $0.date, amount: $0.amount, type: $0.type)
        }
    }

    /// Deterministic monthly aggregation with refund adjustments and same-period previous-month comparison.
    static func monthlySummary(
        for transactions: [AggregatableTransaction],
        targetMonth: Date,
        asOf referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> MonthlySummary {
        let monthComponents = calendar.dateComponents([.year, .month], from: targetMonth)
        let year = monthComponents.year ?? 2026
        let month = monthComponents.month ?? 1

        guard
            let monthStart = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
            let monthRange = calendar.range(of: .day, in: .month, for: monthStart),
            let nextMonthStart = calendar.date(byAdding: .month, value: 1, to: monthStart)
        else {
            return MonthlySummary(
                year: year,
                month: month,
                grossExpense: 0,
                totalRefund: 0,
                netExpense: 0,
                totalIncome: 0,
                totalTransfer: 0,
                elapsedDays: 1,
                totalDaysInMonth: 30,
                previousMonthSamePeriodNetExpense: 0
            )
        }

        let totalDays = monthRange.count
        let refComponents = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        let elapsedDays: Int
        if refComponents.year == year && refComponents.month == month {
            elapsedDays = min(max(refComponents.day ?? 1, 1), totalDays)
        } else if referenceDate < monthStart {
            elapsedDays = 0
        } else {
            elapsedDays = totalDays
        }

        var grossExpense = 0
        var totalRefund = 0
        var totalIncome = 0
        var totalTransfer = 0

        for tx in transactions where tx.date >= monthStart && tx.date < nextMonthStart {
            switch tx.type {
            case .expense:
                grossExpense += tx.amount
            case .refund:
                totalRefund += tx.amount
            case .income:
                totalIncome += tx.amount
            case .transfer:
                totalTransfer += tx.amount
            }
        }

        let prevSamePeriodNet = previousMonthSamePeriodNetExpense(
            transactions: transactions,
            currentMonthStart: monthStart,
            elapsedDays: elapsedDays,
            calendar: calendar
        )

        return MonthlySummary(
            year: year,
            month: month,
            grossExpense: grossExpense,
            totalRefund: totalRefund,
            netExpense: grossExpense - totalRefund,
            totalIncome: totalIncome,
            totalTransfer: totalTransfer,
            elapsedDays: elapsedDays,
            totalDaysInMonth: totalDays,
            previousMonthSamePeriodNetExpense: prevSamePeriodNet
        )
    }

    private static func previousMonthSamePeriodNetExpense(
        transactions: [AggregatableTransaction],
        currentMonthStart: Date,
        elapsedDays: Int,
        calendar: Calendar
    ) -> Int {
        guard
            elapsedDays > 0,
            let prevMonthStart = calendar.date(byAdding: .month, value: -1, to: currentMonthStart),
            let prevRange = calendar.range(of: .day, in: .month, for: prevMonthStart)
        else {
            return 0
        }

        let cappedDays = min(elapsedDays, prevRange.count)
        guard let prevPeriodEnd = calendar.date(byAdding: .day, value: cappedDays, to: prevMonthStart) else {
            return 0
        }

        var prevGross = 0
        var prevRefund = 0
        for tx in transactions where tx.date >= prevMonthStart && tx.date < prevPeriodEnd {
            switch tx.type {
            case .expense:
                prevGross += tx.amount
            case .refund:
                prevRefund += tx.amount
            case .income, .transfer:
                break
            }
        }
        return prevGross - prevRefund
    }

    /// Deterministic Sun-Sat weekly summary for the week containing `referenceDate`.
    static func weeklySummary(
        for transactions: [AggregatableTransaction],
        containing referenceDate: Date,
        calendar: Calendar = .current
    ) -> WeeklySummary {
        let startOfDay = calendar.startOfDay(for: referenceDate)
        let weekday = calendar.component(.weekday, from: startOfDay) // 1 = Sun ... 7 = Sat
        let offsetFromSunday = weekday - 1
        let sunday = calendar.date(byAdding: .day, value: -offsetFromSunday, to: startOfDay) ?? startOfDay

        var days: [DailySpending] = []
        days.reserveCapacity(7)

        for index in 0..<7 {
            let dayStart = calendar.date(byAdding: .day, value: index, to: sunday) ?? sunday
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart

            var gross = 0
            var refund = 0
            var count = 0

            for tx in transactions where tx.date >= dayStart && tx.date < dayEnd {
                count += 1
                switch tx.type {
                case .expense:
                    gross += tx.amount
                case .refund:
                    refund += tx.amount
                case .income, .transfer:
                    break
                }
            }

            days.append(
                DailySpending(
                    date: dayStart,
                    weekdayIndex: index,
                    weekdayLabel: koreanWeekdays[index],
                    grossExpense: gross,
                    totalRefund: refund,
                    netExpense: gross - refund,
                    transactionCount: count
                )
            )
        }

        return WeeklySummary(weekStartDate: sunday, days: days)
    }
}
