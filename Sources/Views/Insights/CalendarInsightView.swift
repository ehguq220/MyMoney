import SwiftData
import SwiftUI

struct CalendarInsightView: View {
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]

    @State private var displayedMonth: Date
    @State private var selectedDate: Date
    @State private var editingTransaction: Transaction?

    private let calendar = Calendar.current

    init(initialMonth: Date = .now) {
        let cal = Calendar.current
        _displayedMonth = State(initialValue: initialMonth)
        if cal.isDate(initialMonth, equalTo: .now, toGranularity: .month) {
            _selectedDate = State(initialValue: cal.startOfDay(for: .now))
        } else if let first = cal.date(from: cal.dateComponents([.year, .month], from: initialMonth)) {
            _selectedDate = State(initialValue: cal.startOfDay(for: first))
        } else {
            _selectedDate = State(initialValue: cal.startOfDay(for: initialMonth))
        }
    }
    private let weekdays = ["일", "월", "화", "수", "목", "금", "토"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    private var snapshot: [AnalyticsTransaction] {
        InsightsAnalytics.snapshot(transactions)
    }

    private var monthDays: [CalendarDaySummary] {
        InsightsAnalytics.calendarMonthDays(
            transactions: snapshot,
            targetMonth: displayedMonth,
            calendar: calendar
        )
    }

    private var monthSummary: MonthlySummary {
        TransactionAggregator.monthlySummary(
            for: TransactionAggregator.snapshot(transactions),
            targetMonth: displayedMonth,
            asOf: .now,
            calendar: calendar
        )
    }

    private var leadingEmptySlots: Int {
        guard let firstDay = monthDays.first?.date else { return 0 }
        let weekday = calendar.component(.weekday, from: firstDay) // 1 = Sun ... 7 = Sat
        return max(0, weekday - 1)
    }

    private var selectedDayTransactions: [Transaction] {
        transactions
            .filter { calendar.isDate($0.date, inSameDayAs: selectedDate) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    MonthSwitcherBar(displayedMonth: $displayedMonth) { newMonth in
                        if calendar.isDate(newMonth, equalTo: .now, toGranularity: .month) {
                            selectedDate = calendar.startOfDay(for: .now)
                        } else if let first = calendar.date(from: calendar.dateComponents([.year, .month], from: newMonth)) {
                            selectedDate = calendar.startOfDay(for: first)
                        }
                    }

                    monthlyTotalsCard
                    calendarGridCard
                    selectedDaySection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("캘린더")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingTransaction) { tx in
            TransactionEditorSheet(mode: .edit(tx))
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var monthlyTotalsCard: some View {
        let netIncome = monthSummary.totalIncome - monthSummary.netExpense

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("순수입")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                Text(netIncome >= 0 ? "+\(KRWFormatter.won(netIncome))" : KRWFormatter.won(netIncome))
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(netIncome >= 0 ? AppTheme.incomeAccent : AppTheme.dangerAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider().overlay(AppTheme.border).frame(height: 36)

            VStack(alignment: .leading, spacing: 4) {
                Text("지금까지 지출")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                Text(KRWFormatter.won(monthSummary.netExpense))
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 20)
    }

    private var calendarGridCard: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(weekdays, id: \.self) { label in
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(0..<leadingEmptySlots, id: \.self) { _ in
                    Color.clear.frame(height: 52)
                }

                ForEach(monthDays) { day in
                    dayCell(day)
                }
            }
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 20)
    }

    private func dayCell(_ day: CalendarDaySummary) -> some View {
        let isToday = calendar.isDateInToday(day.date)
        let isSelected = calendar.isDate(day.date, inSameDayAs: selectedDate)

        return Button {
            withAnimation(.snappy(duration: 0.18)) {
                selectedDate = day.date
            }
        } label: {
            VStack(spacing: 4) {
                Text("\(day.dayNumber)")
                    .font(.caption.weight(isToday || isSelected ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(isSelected || isToday ? AppTheme.primaryText : AppTheme.secondaryText)

                if day.netExpense > 0 {
                    Text(KRWFormatter.compact(day.netExpense))
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(AppTheme.toggleLavender)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else if day.income > 0 {
                    Text("+\(KRWFormatter.compact(day.income))")
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(AppTheme.incomeAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else if day.hasTransactions {
                    Circle()
                        .fill(AppTheme.toggleLavender)
                        .frame(width: 5, height: 5)
                } else {
                    Text(" ")
                        .font(.system(size: 9))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? AppTheme.toggleLavender.opacity(0.20) : Color.white.opacity(0.02))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        (isSelected || isToday) ? AppTheme.toggleLavender : Color.clear,
                        lineWidth: isSelected ? 1.8 : 1.1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var selectedDaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(selectedDateTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text("\(selectedDayTransactions.count)건")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 4)

            if selectedDayTransactions.isEmpty {
                Text("선택한 날짜에 거래가 없습니다")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .darkCardStyle(cornerRadius: 18)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(selectedDayTransactions.enumerated()), id: \.element.id) { index, tx in
                        Button {
                            editingTransaction = tx
                        } label: {
                            HStack(spacing: 12) {
                                let catColor = Color(hex: tx.category?.colorHex ?? "#9CA3AF")
                                Image(systemName: tx.category?.sfSymbol ?? "questionmark.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(catColor)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(catColor.opacity(0.16)))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(tx.merchant)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(AppTheme.primaryText)
                                            .lineLimit(1)
                                        if tx.isDutchPayApplied {
                                            Text("더치")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(AppTheme.toggleLavender)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(AppTheme.toggleLavender.opacity(0.18)))
                                        }
                                    }
                                    Text("\(tx.category?.name ?? DefaultDataSeeder.uncategorizedName) · \(tx.account?.name ?? "미지정")")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text(KRWFormatter.formatSigned(tx.amount, type: tx.type))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(tx.type == .income ? AppTheme.incomeAccent : (tx.type == .refund ? AppTheme.refundAccent : AppTheme.primaryText))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < selectedDayTransactions.count - 1 {
                            Divider().overlay(AppTheme.border).padding(.leading, 56)
                        }
                    }
                }
                .darkCardStyle(cornerRadius: 18)
            }
        }
    }

    private var selectedDateTitle: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일 (E)"
        return formatter.string(from: selectedDate)
    }
}
