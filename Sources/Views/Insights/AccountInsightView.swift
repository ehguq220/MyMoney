import SwiftData
import SwiftUI

struct AccountInsightView: View {
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @State private var displayedMonth: Date = .now

    private var flows: [AccountFlowItem] {
        InsightsAnalytics.accountBreakdown(
            transactions: InsightsAnalytics.snapshot(transactions),
            targetMonth: displayedMonth
        )
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    MonthSwitcherBar(displayedMonth: $displayedMonth)

                    if flows.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "creditcard")
                                .font(.title2)
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text("이 달 계좌별 거래 내역이 없습니다")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .darkCardStyle(cornerRadius: 20)
                    } else {
                        VStack(spacing: 12) {
                            ForEach(flows) { flow in
                                accountFlowCard(flow)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("계좌별")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func accountFlowCard(_ flow: AccountFlowItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: flow.accountId == nil ? "questionmark.circle" : "creditcard.fill")
                        .font(.subheadline)
                        .foregroundStyle(flow.accountId == nil ? AppTheme.secondaryText : AppTheme.toggleLavender)
                    Text(flow.accountName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                }

                Spacer()

                Text("\(flow.transactionCount)건")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)
            }

            HStack(spacing: 10) {
                metricColumn(title: "수입", value: "+\(KRWFormatter.won(flow.income))", color: AppTheme.incomeAccent)
                metricColumn(title: "순지출", value: "-\(KRWFormatter.won(flow.netExpense))", color: AppTheme.primaryText)
                metricColumn(
                    title: "순흐름",
                    value: flow.netFlow >= 0 ? "+\(KRWFormatter.won(flow.netFlow))" : KRWFormatter.won(flow.netFlow),
                    color: flow.netFlow >= 0 ? AppTheme.incomeAccent : AppTheme.dangerAccent
                )
            }
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 18)
    }

    private func metricColumn(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
            Text(value)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.surfaceElevated)
        )
    }
}
