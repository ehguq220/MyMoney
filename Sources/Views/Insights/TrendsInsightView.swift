import Charts
import SwiftData
import SwiftUI

private struct TrendChartEntry: Identifiable {
    let id: String
    let monthLabel: String
    let series: String
    let amount: Int
}

struct TrendsInsightView: View {
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @State private var selectedPeriod: TrendPeriod = .threeMonths

    private var summary: TrendsSummary {
        InsightsAnalytics.trendsSummary(
            transactions: InsightsAnalytics.snapshot(transactions),
            period: selectedPeriod,
            endingIn: .now
        )
    }

    private var chartEntries: [TrendChartEntry] {
        summary.points.flatMap { point in
            [
                TrendChartEntry(
                    id: "\(point.id)-income",
                    monthLabel: point.label,
                    series: "수입",
                    amount: max(0, point.income)
                ),
                TrendChartEntry(
                    id: "\(point.id)-expense",
                    monthLabel: point.label,
                    series: "지출",
                    amount: max(0, point.netExpense)
                ),
            ]
        }
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    periodSelector
                    savingsRateCard
                    incomeExpenseChartCard
                    averagesRow
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("트렌드")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var periodSelector: some View {
        HStack(spacing: 6) {
            ForEach(TrendPeriod.allCases) { period in
                let isSelected = (selectedPeriod == period)
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        selectedPeriod = period
                    }
                } label: {
                    Text(period.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white : AppTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? AppTheme.toggleLavender : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .darkCardStyle(cornerRadius: 16)
    }

    private var savingsRateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("기간 저축률 (\(selectedPeriod.rawValue))")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(summary.savingsRatePercentage)%")
                    .font(.system(size: 36, weight: .bold).monospacedDigit())
                    .foregroundStyle(summary.savingsRate >= 0 ? AppTheme.primaryText : AppTheme.dangerAccent)

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("총 수입 \(KRWFormatter.won(summary.totalIncome))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(AppTheme.incomeAccent)
                    Text("총 순지출 \(KRWFormatter.won(summary.totalNetExpense))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(AppTheme.toggleLavender)
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 20)
    }

    private var incomeExpenseChartCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("월별 수입 · 지출")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                HStack(spacing: 12) {
                    legendDot(color: AppTheme.incomeAccent, label: "수입")
                    legendDot(color: AppTheme.toggleLavender, label: "지출")
                }
            }

            Chart(chartEntries) { entry in
                BarMark(
                    x: .value("월", entry.monthLabel),
                    y: .value("금액", entry.amount)
                )
                .foregroundStyle(by: .value("구분", entry.series))
                .position(by: .value("구분", entry.series))
                .cornerRadius(4)
            }
            .chartForegroundStyleScale([
                "수입": AppTheme.incomeAccent,
                "지출": AppTheme.toggleLavender,
            ])
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel {
                        if let amount = value.as(Int.self) {
                            Text(KRWFormatter.compact(amount))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                        .font(.caption2)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .frame(height: 210)
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 20)
    }

    private var averagesRow: some View {
        HStack(spacing: 10) {
            averageCard(title: "평균 수입", amount: summary.averageIncome, accent: AppTheme.incomeAccent)
            averageCard(title: "평균 지출", amount: summary.averageExpense, accent: AppTheme.toggleLavender)
            averageCard(
                title: "평균 저축",
                amount: summary.averageSavings,
                accent: summary.averageSavings >= 0 ? AppTheme.primaryText : AppTheme.dangerAccent
            )
        }
    }

    private func averageCard(title: String, amount: Int, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
            Text(KRWFormatter.won(amount))
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .darkCardStyle(cornerRadius: 16)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
        }
    }
}
