import SwiftData
import SwiftUI

struct HomeView: View {
    let onRequestAddTransaction: () -> Void

    @Query(sort: \Transaction.date, order: .reverse) private var allTransactions: [Transaction]
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query(sort: \Goal.createdAt) private var goals: [Goal]
    @Query(sort: \RecurringRule.name) private var recurringRules: [RecurringRule]

    @State private var displayedMonth: Date = .now
    @State private var weeklyReferenceDate: Date = .now
    @State private var selectedFilterDate: Date?
    @State private var selectedTransaction: Transaction?

    private let calendar = Calendar.current

    private var aggregatableTransactions: [AggregatableTransaction] {
        TransactionAggregator.snapshot(allTransactions)
    }

    private var analyticsTransactions: [AnalyticsTransaction] {
        InsightsAnalytics.snapshot(allTransactions)
    }

    private var budgetOverview: BudgetOverview {
        InsightsAnalytics.evaluateBudgets(
            budgets: InsightsAnalytics.budgetInputs(budgets, categories: categories),
            transactions: analyticsTransactions,
            targetMonth: displayedMonth,
            asOf: .now,
            calendar: calendar
        )
    }

    private var categoryBreakdown: [CategorySpendingItem] {
        InsightsAnalytics.categoryBreakdown(
            transactions: analyticsTransactions,
            targetMonth: displayedMonth,
            calendar: calendar
        )
    }

    private var subscriptionOverview: SubscriptionOverview {
        InsightsAnalytics.subscriptionOverview(
            rules: InsightsAnalytics.recurringRuleInputs(recurringRules),
            transactions: analyticsTransactions,
            targetMonth: displayedMonth,
            asOf: .now,
            horizonDays: 7,
            calendar: calendar
        )
    }

    private var monthlySummary: MonthlySummary {
        TransactionAggregator.monthlySummary(
            for: aggregatableTransactions,
            targetMonth: displayedMonth,
            asOf: .now,
            calendar: calendar
        )
    }

    private var weeklySummary: WeeklySummary {
        TransactionAggregator.weeklySummary(
            for: aggregatableTransactions,
            containing: weeklyReferenceDate,
            calendar: calendar
        )
    }

    private var isViewingCurrentMonth: Bool {
        calendar.isDate(displayedMonth, equalTo: .now, toGranularity: .month)
    }

    private var isViewingCurrentWeek: Bool {
        calendar.isDate(weeklyReferenceDate, equalTo: .now, toGranularity: .weekOfYear)
    }

    private var filteredTransactions: [Transaction] {
        if let filterDate = selectedFilterDate {
            return allTransactions.filter { calendar.isDate($0.date, inSameDayAs: filterDate) }
        }
        return allTransactions.filter {
            calendar.isDate($0.date, equalTo: displayedMonth, toGranularity: .month)
        }
    }

    private var groupedTransactions: [(day: Date, items: [Transaction])] {
        let grouped = Dictionary(grouping: filteredTransactions) { tx in
            calendar.startOfDay(for: tx.date)
        }
        return grouped
            .map { (day: $0.key, items: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        monthHeader
                        monthlySummaryCard
                        WeeklyBarChartCard(
                            summary: weeklySummary,
                            selectedDate: $selectedFilterDate,
                            onPreviousWeek: { shiftWeek(by: -1) },
                            onNextWeek: { shiftWeek(by: 1) },
                            onResetToCurrentWeek: {
                                weeklyReferenceDate = .now
                                selectedFilterDate = nil
                            },
                            isCurrentWeek: isViewingCurrentWeek
                        )
                        HomeBudgetsCard(overview: budgetOverview)
                        HomeCategoryDonutCard(
                            items: categoryBreakdown,
                            totalMonthlySpending: monthlySummary.netExpense
                        )
                        HomeSubscriptionsCard(overview: subscriptionOverview)
                        HomeGoalsCard(goals: goals)
                        transactionListSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedTransaction) { tx in
                TransactionEditorSheet(mode: .edit(tx))
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var monthHeader: some View {
        HStack {
            HStack(spacing: 10) {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(AppTheme.surface))
                }
                .buttonStyle(.plain)

                Text(monthTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppTheme.primaryText)

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(AppTheme.surface))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if !isViewingCurrentMonth {
                Button("이번 달") {
                    displayedMonth = .now
                    weeklyReferenceDate = .now
                    selectedFilterDate = nil
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(AppTheme.surfaceElevated))
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private var monthlySummaryCard: some View {
        let summary = monthlySummary

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(isViewingCurrentMonth ? "이번 달 순지출" : "\(summary.month)월 순지출")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryText)

                Spacer()

                Text(summary.elapsedDayIndicator)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.surfaceElevated))
            }

            Text(KRWFormatter.format(summary.netExpense))
                .font(.system(size: 34, weight: .bold).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            comparisonRow(summary: summary)

            if summary.totalIncome > 0 || summary.totalRefund > 0 {
                HStack(spacing: 10) {
                    if summary.totalIncome > 0 {
                        summaryMiniPill(
                            label: "수입",
                            value: "+\(KRWFormatter.format(summary.totalIncome))",
                            tint: AppTheme.incomeAccent
                        )
                    }
                    if summary.totalRefund > 0 {
                        summaryMiniPill(
                            label: "환불/취소 차감",
                            value: "-\(KRWFormatter.format(summary.totalRefund))",
                            tint: AppTheme.refundAccent
                        )
                    }
                }
            }
        }
        .padding(20)
        .darkCardStyle(cornerRadius: 24)
    }

    private func comparisonRow(summary: MonthlySummary) -> some View {
        let diff = summary.differenceFromPreviousMonth
        let icon: String
        let color: Color
        let text: String

        if diff > 0 {
            icon = "arrow.up.right"
            color = AppTheme.dangerAccent
            text = "지난달 같은 기간보다 \(KRWFormatter.format(diff)) 더 썼어요"
        } else if diff < 0 {
            icon = "arrow.down.right"
            color = AppTheme.incomeAccent
            text = "지난달 같은 기간보다 \(KRWFormatter.format(abs(diff))) 덜 썼어요"
        } else {
            icon = "equal"
            color = AppTheme.secondaryText
            text = "지난달 같은 기간과 지출이 같아요"
        }

        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
            Text(text)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
        }
    }

    private func summaryMiniPill(label: String, value: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
            Text(value)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(AppTheme.surfaceElevated)
        )
    }

    private var transactionListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let filterDate = selectedFilterDate {
                    Text(dayHeaderTitle(filterDate))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedFilterDate = nil
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("필터 해제")
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("거래 내역")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                }

                Spacer()

                Text("\(filteredTransactions.count)건")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 4)

            if groupedTransactions.isEmpty {
                emptyStateCard
            } else {
                ForEach(groupedTransactions, id: \.day) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        dayGroupHeader(day: group.day, items: group.items)

                        VStack(spacing: 0) {
                            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, tx in
                                Button {
                                    selectedTransaction = tx
                                } label: {
                                    transactionRow(tx)
                                }
                                .buttonStyle(.plain)

                                if index < group.items.count - 1 {
                                    Divider()
                                        .overlay(AppTheme.border)
                                        .padding(.leading, 56)
                                }
                            }
                        }
                        .darkCardStyle(cornerRadius: 18)
                    }
                }
            }
        }
    }

    private func dayGroupHeader(day: Date, items: [Transaction]) -> some View {
        let dayNetExpense = items.reduce(0) { partial, tx in
            switch tx.type {
            case .expense: return partial + tx.amount
            case .refund: return partial - tx.amount
            case .income, .transfer: return partial
            }
        }

        return HStack {
            Text(dayHeaderTitle(day))
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.secondaryText)
            Spacer()
            if dayNetExpense != 0 {
                Text(dayNetExpense > 0 ? "-\(KRWFormatter.format(dayNetExpense))" : "+\(KRWFormatter.format(abs(dayNetExpense)))")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
        .padding(.top, 4)
    }

    private func transactionRow(_ tx: Transaction) -> some View {
        let categoryColor = Color(hex: tx.category?.colorHex ?? "#9CA3AF")
        let symbol = tx.category?.sfSymbol ?? "questionmark.circle.fill"

        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(categoryColor)
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(categoryColor.opacity(0.15))
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tx.merchant)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)

                    if tx.isMerged {
                        Text("병합")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AppTheme.warningAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AppTheme.warningAccent.opacity(0.16)))
                    }
                }

                HStack(spacing: 6) {
                    Text(tx.category?.name ?? DefaultDataSeeder.uncategorizedName)
                    if let accountName = tx.account?.name {
                        Text("·")
                        Text(accountName)
                    }
                    Text("·")
                    Text(timeString(tx.date))
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(KRWFormatter.formatSigned(tx.amount, type: tx.type))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(amountColor(for: tx.type))

                if tx.type == .refund || tx.type == .transfer {
                    Text(tx.type.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func amountColor(for type: TransactionType) -> Color {
        switch type {
        case .expense: return AppTheme.primaryText
        case .income: return AppTheme.incomeAccent
        case .refund: return AppTheme.refundAccent
        case .transfer: return AppTheme.transferAccent
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray")
                .font(.title2)
                .foregroundStyle(AppTheme.tertiaryText)
            Text(selectedFilterDate == nil ? "이 달에 기록된 거래가 없습니다" : "선택한 날짜에 거래가 없습니다")
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
            Button("직접 거래 추가하기") {
                onRequestAddTransaction()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.white))
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .darkCardStyle(cornerRadius: 20)
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy년 M월"
        return formatter.string(from: displayedMonth)
    }

    private func dayHeaderTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일 (E)"
        return formatter.string(from: date)
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func shiftMonth(by delta: Int) {
        if let updated = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = updated
            selectedFilterDate = nil
            if calendar.isDate(updated, equalTo: .now, toGranularity: .month) {
                weeklyReferenceDate = .now
            } else if let firstDay = calendar.date(from: calendar.dateComponents([.year, .month], from: updated)) {
                weeklyReferenceDate = firstDay
            }
        }
    }

    private func shiftWeek(by delta: Int) {
        if let updated = calendar.date(byAdding: .day, value: delta * 7, to: weeklyReferenceDate) {
            weeklyReferenceDate = updated
            selectedFilterDate = nil
        }
    }
}
