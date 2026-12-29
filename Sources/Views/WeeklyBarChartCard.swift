import SwiftUI

struct WeeklyBarChartCard: View {
    let summary: WeeklySummary
    @Binding var selectedDate: Date?
    let onPreviousWeek: () -> Void
    let onNextWeek: () -> Void
    let onResetToCurrentWeek: () -> Void
    let isCurrentWeek: Bool

    private let calendar = Calendar.current
    private let maxBarHeight: CGFloat = 108

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            barsRow
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 22)
    }

    private var headerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("주간 지출")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text(weekRangeLabel)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            if !isCurrentWeek {
                Button("이번 주") {
                    onResetToCurrentWeek()
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(AppTheme.surfaceElevated))
                .buttonStyle(.plain)
            }

            HStack(spacing: 4) {
                Button(action: onPreviousWeek) {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(AppTheme.surfaceElevated))
                }
                .buttonStyle(.plain)

                Button(action: onNextWeek) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(AppTheme.surfaceElevated))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var barsRow: some View {
        let maxValue = max(summary.maxDailyNetExpense, 1)

        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(summary.days) { day in
                let isSelected = selectedDate.map { calendar.isDate($0, inSameDayAs: day.date) } ?? false
                let isToday = calendar.isDateInToday(day.date)
                let positiveAmount = max(0, day.netExpense)
                let heightRatio = CGFloat(positiveAmount) / CGFloat(maxValue)
                let barHeight = positiveAmount > 0 ? max(10, heightRatio * maxBarHeight) : 4

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        if isSelected {
                            selectedDate = calendar.startOfDay(for: .now)
                        } else {
                            selectedDate = day.date
                        }
                    }
                } label: {
                    VStack(spacing: 6) {
                        Text(positiveAmount > 0 ? KRWFormatter.compact(positiveAmount) : "")
                            .font(.system(size: 10, weight: isSelected ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(isSelected ? AppTheme.primaryText : AppTheme.tertiaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(height: 14)

                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.04))
                                .frame(height: maxBarHeight)

                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(barFill(isSelected: isSelected, hasSpending: positiveAmount > 0))
                                .frame(height: barHeight)
                        }

                        VStack(spacing: 2) {
                            Text(day.weekdayLabel)
                                .font(.caption2.weight(isSelected || isToday ? .bold : .medium))
                                .foregroundStyle(
                                    isSelected ? AppTheme.primaryText :
                                        (isToday ? Color.white.opacity(0.85) : AppTheme.secondaryText)
                                )
                            Circle()
                                .fill(isToday ? Color.white : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(0.08) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(day.weekdayLabel)요일 \(KRWFormatter.format(day.netExpense))")
            }
        }
    }

    private func barFill(isSelected: Bool, hasSpending: Bool) -> Color {
        if isSelected {
            return AppTheme.toggleLavender
        }
        return hasSpending ? Color.white.opacity(0.38) : Color.white.opacity(0.10)
    }

    private var weekRangeLabel: String {
        guard let first = summary.days.first?.date, let last = summary.days.last?.date else {
            return ""
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M.d"
        return "\(formatter.string(from: first)) – \(formatter.string(from: last)) · 합계 \(KRWFormatter.format(summary.totalNetExpense))"
    }
}
