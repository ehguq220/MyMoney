import SwiftData
import SwiftUI

struct CategoryInsightView: View {
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @State private var displayedMonth: Date = .now

    private var items: [CategorySpendingItem] {
        InsightsAnalytics.categoryBreakdown(
            transactions: InsightsAnalytics.snapshot(transactions),
            targetMonth: displayedMonth
        )
    }

    private var totalNetExpense: Int {
        items.reduce(0) { $0 + $1.netExpense }
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    MonthSwitcherBar(displayedMonth: $displayedMonth)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("월 카테고리 순지출 합계")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text(KRWFormatter.won(totalNetExpense))
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .darkCardStyle(cornerRadius: 20)

                    if items.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "square.grid.2x2")
                                .font(.title2)
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text("이 달 카테고리 지출 내역이 없습니다")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .darkCardStyle(cornerRadius: 20)
                    } else {
                        VStack(spacing: 12) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                categoryRankCard(rank: index + 1, item: item)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("카테고리별")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func categoryRankCard(rank: Int, item: CategorySpendingItem) -> some View {
        let color = Color(hex: item.colorHex)
        let delta = item.deltaFromPreviousMonth

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(AppTheme.tertiaryText)
                    .frame(width: 18)

                Image(systemName: item.sfSymbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(color.opacity(0.16)))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        Text("\(item.sharePercentage)%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Text("\(item.transactionCount)건")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(KRWFormatter.won(item.netExpense))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(AppTheme.primaryText)

                    Text(deltaLabel(delta))
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(deltaColor(delta))
                }
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 6)
                    Capsule()
                        .fill(color)
                        .frame(width: max(item.share > 0 ? 6 : 0, proxy.size.width * item.share), height: 6)
                }
            }
            .frame(height: 6)
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 18)
    }

    private func deltaLabel(_ delta: Int) -> String {
        if delta > 0 {
            return "전월 대비 +\(KRWFormatter.won(delta))"
        } else if delta < 0 {
            return "전월 대비 -\(KRWFormatter.won(abs(delta)))"
        }
        return "전월과 동일"
    }

    private func deltaColor(_ delta: Int) -> Color {
        if delta > 0 { return AppTheme.dangerAccent }
        if delta < 0 { return AppTheme.incomeAccent }
        return AppTheme.tertiaryText
    }
}
