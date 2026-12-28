import Foundation

// MARK: - Immutable Analytics Snapshots

struct AnalyticsTransaction: Sendable, Equatable {
    let id: UUID
    let date: Date
    let amount: Int
    let type: TransactionType
    let merchant: String
    let categoryId: UUID?
    let categoryName: String
    let categorySymbol: String
    let categoryColorHex: String
    let accountId: UUID?
    let accountName: String?

    init(
        id: UUID = UUID(),
        date: Date,
        amount: Int,
        type: TransactionType,
        merchant: String = "",
        categoryId: UUID? = nil,
        categoryName: String = "미분류",
        categorySymbol: String = "questionmark.circle.fill",
        categoryColorHex: String = "#9CA3AF",
        accountId: UUID? = nil,
        accountName: String? = nil
    ) {
        self.id = id
        self.date = date
        self.amount = amount
        self.type = type
        self.merchant = merchant
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.categorySymbol = categorySymbol
        self.categoryColorHex = categoryColorHex
        self.accountId = accountId
        self.accountName = accountName
    }
}

struct BudgetInput: Sendable, Equatable {
    let id: UUID
    let categoryId: UUID?
    let title: String
    let sfSymbol: String
    let colorHex: String
    let monthlyLimit: Int
}

struct RecurringRuleInput: Sendable, Equatable {
    let id: UUID
    let name: String
    let amount: Int
    let cycle: RecurringCycle
    let billingDay: Int
    let billingMonth: Int?
    let categoryName: String?
    let categorySymbol: String
    let categoryColorHex: String
    let accountName: String?
    let isActive: Bool

    var monthlyNormalizedAmount: Int {
        cycle == .monthly ? amount : (amount / 12)
    }
}

// MARK: - Output Models

struct BudgetEvaluation: Sendable, Equatable, Identifiable {
    let id: UUID
    let categoryId: UUID?
    let title: String
    let sfSymbol: String
    let colorHex: String
    let spent: Int
    let monthlyLimit: Int
    let remaining: Int
    let projectedMonthEndSpend: Int
    let dailyRemainingAllowance: Int
    let elapsedDays: Int
    let totalDaysInMonth: Int
    let remainingDays: Int

    var progress: Double {
        guard monthlyLimit > 0 else { return 0 }
        return min(max(Double(max(0, spent)) / Double(monthlyLimit), 0), 1)
    }

    var isOverBudget: Bool {
        spent > monthlyLimit
    }

    var isWarning: Bool {
        spent > monthlyLimit || projectedMonthEndSpend > monthlyLimit
    }
}

struct BudgetOverview: Sendable, Equatable {
    let evaluations: [BudgetEvaluation]

    var warningCount: Int {
        evaluations.filter(\.isWarning).count
    }

    var safeCount: Int {
        evaluations.count - warningCount
    }

    var headerSummary: String {
        "예산 · 주의 \(warningCount) · 여유 \(safeCount)"
    }
}

struct CategorySpendingItem: Sendable, Equatable, Identifiable {
    let id: String
    let categoryId: UUID?
    let name: String
    let sfSymbol: String
    let colorHex: String
    let netExpense: Int
    let previousMonthNetExpense: Int
    let share: Double
    let transactionCount: Int

    var deltaFromPreviousMonth: Int {
        netExpense - previousMonthNetExpense
    }

    var sharePercentage: Int {
        Int((share * 100).rounded())
    }
}

struct UpcomingBillingItem: Sendable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let amount: Int
    let cycle: RecurringCycle
    let nextBillingDate: Date
    let daysUntilBilling: Int
    let categorySymbol: String
    let categoryColorHex: String
    let accountName: String?

    var daysLabel: String {
        daysUntilBilling == 0 ? "오늘" : "\(daysUntilBilling)일 후"
    }
}

struct SubscriptionRuleStatus: Sendable, Equatable, Identifiable {
    let rule: RecurringRuleInput
    let actualSpentThisMonth: Int?
    let matchedTransactionCount: Int

    var id: UUID { rule.id }

    var hasActualPayment: Bool {
        matchedTransactionCount > 0 && (actualSpentThisMonth ?? 0) > 0
    }

    /// Difference between actual billed amount this month and the configured recurring amount.
    var variance: Int? {
        guard hasActualPayment, let actual = actualSpentThisMonth else { return nil }
        return actual - rule.amount
    }

    var hasSurcharge: Bool {
        (variance ?? 0) > 0
    }
}

struct SubscriptionOverview: Sendable, Equatable {
    let activeRules: [RecurringRuleInput]
    let ruleStatuses: [SubscriptionRuleStatus]
    let monthlyNormalizedTotal: Int
    let upcomingWithin7Days: [UpcomingBillingItem]
}

enum TrendPeriod: String, CaseIterable, Identifiable, Sendable {
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1Y"

    var id: String { rawValue }

    var monthCount: Int {
        switch self {
        case .threeMonths: return 3
        case .sixMonths: return 6
        case .oneYear: return 12
        }
    }
}

struct MonthlyTrendPoint: Sendable, Equatable, Identifiable {
    let year: Int
    let month: Int
    let label: String
    let income: Int
    let netExpense: Int

    var id: String { "\(year)-\(month)" }
    var savings: Int { income - netExpense }
}

struct TrendsSummary: Sendable, Equatable {
    let period: TrendPeriod
    let points: [MonthlyTrendPoint]
    let totalIncome: Int
    let totalNetExpense: Int
    let averageIncome: Int
    let averageExpense: Int
    let averageSavings: Int
    let savingsRate: Double

    var savingsRatePercentage: Int {
        Int((savingsRate * 100).rounded())
    }
}

struct AccountFlowItem: Sendable, Equatable, Identifiable {
    let id: String
    let accountId: UUID?
    let accountName: String
    let income: Int
    let netExpense: Int
    let transfer: Int
    let transactionCount: Int

    var netFlow: Int {
        income - netExpense
    }
}

struct CalendarDaySummary: Sendable, Equatable, Identifiable {
    let date: Date
    let dayNumber: Int
    let netExpense: Int
    let income: Int
    let transactionCount: Int

    var id: Date { date }
    var hasTransactions: Bool { transactionCount > 0 }
}

struct MonthlyRecapSummary: Sendable, Equatable {
    let year: Int
    let month: Int
    let totalIncome: Int
    let netExpense: Int
    let totalRefund: Int
    let netSavings: Int
    let topCategories: [CategorySpendingItem]
    let transactionCount: Int
}

// MARK: - Deterministic Analytics Engine

enum InsightsAnalytics {
    static let unassignedAccountName = "미지정"

    @MainActor
    static func snapshot(_ transactions: [Transaction]) -> [AnalyticsTransaction] {
        transactions.map { tx in
            AnalyticsTransaction(
                id: tx.id,
                date: tx.date,
                amount: tx.amount,
                type: tx.type,
                merchant: tx.merchant,
                categoryId: tx.category?.id,
                categoryName: tx.category?.name ?? DefaultDataSeeder.uncategorizedName,
                categorySymbol: tx.category?.sfSymbol ?? "questionmark.circle.fill",
                categoryColorHex: tx.category?.colorHex ?? "#9CA3AF",
                accountId: tx.account?.id,
                accountName: tx.account?.name
            )
        }
    }

    @MainActor
    static func budgetInputs(_ budgets: [Budget], categories: [Category]) -> [BudgetInput] {
        let categoriesById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        return budgets.map { budget in
            if let catId = budget.categoryId, let cat = categoriesById[catId] {
                return BudgetInput(
                    id: budget.id,
                    categoryId: catId,
                    title: cat.name,
                    sfSymbol: cat.sfSymbol,
                    colorHex: cat.colorHex,
                    monthlyLimit: budget.monthlyLimit
                )
            }
            return BudgetInput(
                id: budget.id,
                categoryId: budget.categoryId,
                title: budget.categoryId == nil ? "전체 예산" : DefaultDataSeeder.uncategorizedName,
                sfSymbol: "chart.pie.fill",
                colorHex: "#8E82E8",
                monthlyLimit: budget.monthlyLimit
            )
        }
    }

    @MainActor
    static func recurringRuleInputs(_ rules: [RecurringRule]) -> [RecurringRuleInput] {
        rules.map { rule in
            RecurringRuleInput(
                id: rule.id,
                name: rule.name,
                amount: rule.amount,
                cycle: rule.cycle,
                billingDay: rule.billingDay,
                billingMonth: rule.billingMonth,
                categoryName: rule.category?.name,
                categorySymbol: rule.category?.sfSymbol ?? "repeat",
                categoryColorHex: rule.category?.colorHex ?? "#8E82E8",
                accountName: rule.account?.name,
                isActive: rule.isActive
            )
        }
    }

    // MARK: - 1. Budget Pace Calculation (Refund-Adjusted)

    static func evaluateBudgets(
        budgets: [BudgetInput],
        transactions: [AnalyticsTransaction],
        targetMonth: Date,
        asOf referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> BudgetOverview {
        let bounds = monthBounds(for: targetMonth, calendar: calendar)
        let elapsedDays = computeElapsedDays(
            monthStart: bounds.start,
            totalDays: bounds.totalDays,
            asOf: referenceDate,
            calendar: calendar
        )
        let remainingDays = max(1, bounds.totalDays - elapsedDays)

        let monthTxs = transactions.filter { $0.date >= bounds.start && $0.date < bounds.end }

        let evaluations: [BudgetEvaluation] = budgets.map { budget in
            let scopedTxs: [AnalyticsTransaction]
            if let targetCatId = budget.categoryId {
                scopedTxs = monthTxs.filter { $0.categoryId == targetCatId }
            } else {
                scopedTxs = monthTxs
            }

            let netSpent = netExpense(of: scopedTxs)
            let remaining = budget.monthlyLimit - netSpent

            let projected: Int
            if elapsedDays > 0 && netSpent > 0 {
                projected = Int(((Double(netSpent) / Double(elapsedDays)) * Double(bounds.totalDays)).rounded())
            } else {
                projected = 0
            }

            let dailyAllowance = remaining > 0 ? (remaining / remainingDays) : 0

            return BudgetEvaluation(
                id: budget.id,
                categoryId: budget.categoryId,
                title: budget.title,
                sfSymbol: budget.sfSymbol,
                colorHex: budget.colorHex,
                spent: netSpent,
                monthlyLimit: budget.monthlyLimit,
                remaining: remaining,
                projectedMonthEndSpend: projected,
                dailyRemainingAllowance: dailyAllowance,
                elapsedDays: elapsedDays,
                totalDaysInMonth: bounds.totalDays,
                remainingDays: remainingDays
            )
        }
        .sorted { lhs, rhs in
            if lhs.categoryId == nil && rhs.categoryId != nil { return true }
            if lhs.categoryId != nil && rhs.categoryId == nil { return false }
            if lhs.isWarning != rhs.isWarning { return lhs.isWarning }
            return lhs.progress > rhs.progress
        }

        return BudgetOverview(evaluations: evaluations)
    }

    // MARK: - 2. Category Breakdown & MoM Deltas (Refund-Adjusted)

    static func categoryBreakdown(
        transactions: [AnalyticsTransaction],
        targetMonth: Date,
        calendar: Calendar = .current
    ) -> [CategorySpendingItem] {
        let currentBounds = monthBounds(for: targetMonth, calendar: calendar)
        let prevMonthDate = calendar.date(byAdding: .month, value: -1, to: currentBounds.start) ?? currentBounds.start
        let prevBounds = monthBounds(for: prevMonthDate, calendar: calendar)

        struct Bucket {
            let key: String
            let categoryId: UUID?
            let name: String
            let symbol: String
            let colorHex: String
            var currentNet: Int = 0
            var previousNet: Int = 0
            var currentCount: Int = 0
        }

        var buckets: [String: Bucket] = [:]

        func keyFor(_ tx: AnalyticsTransaction) -> String {
            tx.categoryId?.uuidString ?? "uncategorized::\(tx.categoryName)"
        }

        for tx in transactions where tx.type == .expense || tx.type == .refund {
            let signedAmount = (tx.type == .expense) ? tx.amount : -tx.amount
            let key = keyFor(tx)

            if tx.date >= currentBounds.start && tx.date < currentBounds.end {
                var bucket = buckets[key] ?? Bucket(
                    key: key,
                    categoryId: tx.categoryId,
                    name: tx.categoryName,
                    symbol: tx.categorySymbol,
                    colorHex: tx.categoryColorHex
                )
                bucket.currentNet += signedAmount
                bucket.currentCount += 1
                buckets[key] = bucket
            } else if tx.date >= prevBounds.start && tx.date < prevBounds.end {
                var bucket = buckets[key] ?? Bucket(
                    key: key,
                    categoryId: tx.categoryId,
                    name: tx.categoryName,
                    symbol: tx.categorySymbol,
                    colorHex: tx.categoryColorHex
                )
                bucket.previousNet += signedAmount
                buckets[key] = bucket
            }
        }

        let totalPositive = buckets.values.reduce(0) { $0 + max(0, $1.currentNet) }

        return buckets.values
            .filter { $0.currentNet != 0 || $0.previousNet != 0 }
            .map { bucket in
                let share = totalPositive > 0 ? Double(max(0, bucket.currentNet)) / Double(totalPositive) : 0
                return CategorySpendingItem(
                    id: bucket.key,
                    categoryId: bucket.categoryId,
                    name: bucket.name,
                    sfSymbol: bucket.symbol,
                    colorHex: bucket.colorHex,
                    netExpense: bucket.currentNet,
                    previousMonthNetExpense: bucket.previousNet,
                    share: share,
                    transactionCount: bucket.currentCount
                )
            }
            .sorted { lhs, rhs in
                if lhs.netExpense != rhs.netExpense {
                    return lhs.netExpense > rhs.netExpense
                }
                return lhs.name < rhs.name
            }
    }

    // MARK: - 3. Subscriptions & Upcoming 7 Days

    static func subscriptionOverview(
        rules: [RecurringRuleInput],
        transactions: [AnalyticsTransaction] = [],
        targetMonth: Date? = nil,
        asOf referenceDate: Date = .now,
        horizonDays: Int = 7,
        calendar: Calendar = .current
    ) -> SubscriptionOverview {
        let active = rules.filter(\.isActive)
        let normalizedTotal = active.reduce(0) { $0 + $1.monthlyNormalizedAmount }
        let startOfToday = calendar.startOfDay(for: referenceDate)

        let monthBoundsValue = monthBounds(for: targetMonth ?? referenceDate, calendar: calendar)
        let monthExpenseOrRefundTxs = transactions.filter {
            ($0.type == .expense || $0.type == .refund) &&
            $0.date >= monthBoundsValue.start &&
            $0.date < monthBoundsValue.end
        }

        let sortedActive = active.sorted { $0.monthlyNormalizedAmount > $1.monthlyNormalizedAmount }
        let ruleStatuses: [SubscriptionRuleStatus] = sortedActive.map { rule in
            let matched = monthExpenseOrRefundTxs.filter { matchesSubscription(transaction: $0, rule: rule) }
            guard !matched.isEmpty else {
                return SubscriptionRuleStatus(rule: rule, actualSpentThisMonth: nil, matchedTransactionCount: 0)
            }
            let netActual = netExpense(of: matched)
            return SubscriptionRuleStatus(
                rule: rule,
                actualSpentThisMonth: netActual > 0 ? netActual : nil,
                matchedTransactionCount: matched.count
            )
        }

        var upcoming: [UpcomingBillingItem] = []
        for rule in active {
            guard let nextDate = nextBillingDate(for: rule, from: startOfToday, calendar: calendar) else {
                continue
            }
            let diff = calendar.dateComponents([.day], from: startOfToday, to: nextDate).day ?? Int.max
            if diff >= 0 && diff <= horizonDays {
                upcoming.append(
                    UpcomingBillingItem(
                        id: rule.id,
                        name: rule.name,
                        amount: rule.amount,
                        cycle: rule.cycle,
                        nextBillingDate: nextDate,
                        daysUntilBilling: diff,
                        categorySymbol: rule.categorySymbol,
                        categoryColorHex: rule.categoryColorHex,
                        accountName: rule.accountName
                    )
                )
            }
        }

        upcoming.sort { lhs, rhs in
            if lhs.daysUntilBilling != rhs.daysUntilBilling {
                return lhs.daysUntilBilling < rhs.daysUntilBilling
            }
            return lhs.amount > rhs.amount
        }

        return SubscriptionOverview(
            activeRules: sortedActive,
            ruleStatuses: ruleStatuses,
            monthlyNormalizedTotal: normalizedTotal,
            upcomingWithin7Days: upcoming
        )
    }

    private static func matchesSubscription(transaction: AnalyticsTransaction, rule: RecurringRuleInput) -> Bool {
        let normalizedRule = compactMatchKey(rule.name)
        let normalizedMerchant = compactMatchKey(transaction.merchant)
        guard normalizedRule.count >= 2, normalizedMerchant.count >= 2 else { return false }
        return normalizedMerchant.contains(normalizedRule) || normalizedRule.contains(normalizedMerchant)
    }

    private static func compactMatchKey(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "(주)", with: "")
            .replacingOccurrences(of: "㈜", with: "")
            .replacingOccurrences(of: "주식회사", with: "")
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    static func nextBillingDate(
        for rule: RecurringRuleInput,
        from referenceDate: Date,
        calendar: Calendar = .current
    ) -> Date? {
        let today = calendar.startOfDay(for: referenceDate)
        let comps = calendar.dateComponents([.year, .month], from: today)
        guard let currentYear = comps.year, let currentMonth = comps.month else { return nil }

        switch rule.cycle {
        case .monthly:
            if let thisMonth = clampedDate(year: currentYear, month: currentMonth, day: rule.billingDay, calendar: calendar),
               thisMonth >= today
            {
                return thisMonth
            }
            guard let nextMonthStart = calendar.date(byAdding: .month, value: 1, to: clampedDate(year: currentYear, month: currentMonth, day: 1, calendar: calendar) ?? today) else {
                return nil
            }
            let nextComps = calendar.dateComponents([.year, .month], from: nextMonthStart)
            guard let ny = nextComps.year, let nm = nextComps.month else { return nil }
            return clampedDate(year: ny, month: nm, day: rule.billingDay, calendar: calendar)

        case .yearly:
            let targetMonth = min(max(rule.billingMonth ?? 1, 1), 12)
            if let thisYear = clampedDate(year: currentYear, month: targetMonth, day: rule.billingDay, calendar: calendar),
               thisYear >= today
            {
                return thisYear
            }
            return clampedDate(year: currentYear + 1, month: targetMonth, day: rule.billingDay, calendar: calendar)
        }
    }

    // MARK: - 4. Multi-Month Trends (3M / 6M / 1Y)

    static func trendsSummary(
        transactions: [AnalyticsTransaction],
        period: TrendPeriod,
        endingIn referenceMonth: Date = .now,
        calendar: Calendar = .current
    ) -> TrendsSummary {
        let count = period.monthCount
        let endBounds = monthBounds(for: referenceMonth, calendar: calendar)

        var points: [MonthlyTrendPoint] = []
        points.reserveCapacity(count)

        for offset in stride(from: -(count - 1), through: 0, by: 1) {
            let monthStart = calendar.date(byAdding: .month, value: offset, to: endBounds.start) ?? endBounds.start
            let bounds = monthBounds(for: monthStart, calendar: calendar)
            let monthTxs = transactions.filter { $0.date >= bounds.start && $0.date < bounds.end }

            let income = monthTxs.reduce(0) { $0 + ($1.type == .income ? $1.amount : 0) }
            let expense = netExpense(of: monthTxs)

            points.append(
                MonthlyTrendPoint(
                    year: bounds.year,
                    month: bounds.month,
                    label: "\(bounds.month)월",
                    income: income,
                    netExpense: expense
                )
            )
        }

        let totalIncome = points.reduce(0) { $0 + $1.income }
        let totalNetExpense = points.reduce(0) { $0 + $1.netExpense }
        let totalSavings = totalIncome - totalNetExpense

        let divisor = max(1, points.count)
        let averageIncome = totalIncome / divisor
        let averageExpense = totalNetExpense / divisor
        let averageSavings = totalSavings / divisor
        let savingsRate = totalIncome > 0 ? Double(totalIncome - totalNetExpense) / Double(totalIncome) : 0.0

        return TrendsSummary(
            period: period,
            points: points,
            totalIncome: totalIncome,
            totalNetExpense: totalNetExpense,
            averageIncome: averageIncome,
            averageExpense: averageExpense,
            averageSavings: averageSavings,
            savingsRate: savingsRate
        )
    }

    // MARK: - 5. Account Flow Breakdown

    static func accountBreakdown(
        transactions: [AnalyticsTransaction],
        targetMonth: Date,
        calendar: Calendar = .current
    ) -> [AccountFlowItem] {
        let bounds = monthBounds(for: targetMonth, calendar: calendar)
        let monthTxs = transactions.filter { $0.date >= bounds.start && $0.date < bounds.end }

        struct Bucket {
            let key: String
            let accountId: UUID?
            let name: String
            var income: Int = 0
            var netExpense: Int = 0
            var transfer: Int = 0
            var count: Int = 0
        }

        var buckets: [String: Bucket] = [:]

        for tx in monthTxs {
            let key = tx.accountId?.uuidString ?? "unassigned"
            let name = tx.accountName ?? unassignedAccountName
            var bucket = buckets[key] ?? Bucket(key: key, accountId: tx.accountId, name: name)
            bucket.count += 1
            switch tx.type {
            case .expense:
                bucket.netExpense += tx.amount
            case .refund:
                bucket.netExpense -= tx.amount
            case .income:
                bucket.income += tx.amount
            case .transfer:
                bucket.transfer += tx.amount
            }
            buckets[key] = bucket
        }

        return buckets.values
            .map {
                AccountFlowItem(
                    id: $0.key,
                    accountId: $0.accountId,
                    accountName: $0.name,
                    income: $0.income,
                    netExpense: $0.netExpense,
                    transfer: $0.transfer,
                    transactionCount: $0.count
                )
            }
            .sorted { lhs, rhs in
                if lhs.accountId == nil && rhs.accountId != nil { return false }
                if lhs.accountId != nil && rhs.accountId == nil { return true }
                return lhs.netExpense > rhs.netExpense
            }
    }

    // MARK: - 6. Calendar Month Grid

    static func calendarMonthDays(
        transactions: [AnalyticsTransaction],
        targetMonth: Date,
        calendar: Calendar = .current
    ) -> [CalendarDaySummary] {
        let bounds = monthBounds(for: targetMonth, calendar: calendar)
        let monthTxs = transactions.filter { $0.date >= bounds.start && $0.date < bounds.end }

        let grouped = Dictionary(grouping: monthTxs) { calendar.startOfDay(for: $0.date) }

        var days: [CalendarDaySummary] = []
        days.reserveCapacity(bounds.totalDays)

        for day in 1...bounds.totalDays {
            guard let date = calendar.date(from: DateComponents(year: bounds.year, month: bounds.month, day: day)) else {
                continue
            }
            let dayStart = calendar.startOfDay(for: date)
            let items = grouped[dayStart] ?? []
            let expense = netExpense(of: items)
            let income = items.reduce(0) { $0 + ($1.type == .income ? $1.amount : 0) }
            days.append(
                CalendarDaySummary(
                    date: dayStart,
                    dayNumber: day,
                    netExpense: expense,
                    income: income,
                    transactionCount: items.count
                )
            )
        }
        return days
    }

    // MARK: - 7. Monthly Recap

    static func monthlyRecap(
        transactions: [AnalyticsTransaction],
        targetMonth: Date,
        calendar: Calendar = .current
    ) -> MonthlyRecapSummary {
        let bounds = monthBounds(for: targetMonth, calendar: calendar)
        let monthTxs = transactions.filter { $0.date >= bounds.start && $0.date < bounds.end }

        var grossExpense = 0
        var totalRefund = 0
        var totalIncome = 0

        for tx in monthTxs {
            switch tx.type {
            case .expense:
                grossExpense += tx.amount
            case .refund:
                totalRefund += tx.amount
            case .income:
                totalIncome += tx.amount
            case .transfer:
                break
            }
        }

        let netSpending = grossExpense - totalRefund
        let topCategories = Array(
            categoryBreakdown(transactions: transactions, targetMonth: targetMonth, calendar: calendar)
                .filter { $0.netExpense > 0 }
                .prefix(3)
        )

        return MonthlyRecapSummary(
            year: bounds.year,
            month: bounds.month,
            totalIncome: totalIncome,
            netExpense: netSpending,
            totalRefund: totalRefund,
            netSavings: totalIncome - netSpending,
            topCategories: topCategories,
            transactionCount: monthTxs.count
        )
    }

    // MARK: - Helpers

    private static func netExpense(of transactions: [AnalyticsTransaction]) -> Int {
        var gross = 0
        var refund = 0
        for tx in transactions {
            switch tx.type {
            case .expense:
                gross += tx.amount
            case .refund:
                refund += tx.amount
            case .income, .transfer:
                break
            }
        }
        return gross - refund
    }

    private struct MonthBounds {
        let year: Int
        let month: Int
        let start: Date
        let end: Date
        let totalDays: Int
    }

    private static func monthBounds(for date: Date, calendar: Calendar) -> MonthBounds {
        let comps = calendar.dateComponents([.year, .month], from: date)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? calendar.startOfDay(for: date)
        let totalDays = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start.addingTimeInterval(Double(totalDays) * 86_400)
        return MonthBounds(year: year, month: month, start: start, end: end, totalDays: totalDays)
    }

    private static func computeElapsedDays(
        monthStart: Date,
        totalDays: Int,
        asOf referenceDate: Date,
        calendar: Calendar
    ) -> Int {
        let startComps = calendar.dateComponents([.year, .month], from: monthStart)
        let refComps = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        if startComps.year == refComps.year && startComps.month == refComps.month {
            return min(max(refComps.day ?? 1, 1), totalDays)
        } else if referenceDate < monthStart {
            return 0
        } else {
            return totalDays
        }
    }

    private static func clampedDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        guard let monthStart = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: monthStart)
        else {
            return nil
        }
        let clampedDay = min(max(day, 1), range.count)
        return calendar.date(from: DateComponents(year: year, month: month, day: clampedDay))
    }
}
