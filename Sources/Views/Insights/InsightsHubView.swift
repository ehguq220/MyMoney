import SwiftData
import SwiftUI

struct InsightsHubView: View {
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]

    private var snapshot: [AnalyticsTransaction] {
        InsightsAnalytics.snapshot(transactions)
    }

    private var currentTrends: TrendsSummary {
        InsightsAnalytics.trendsSummary(transactions: snapshot, period: .threeMonths, endingIn: .now)
    }

    private var currentCategories: [CategorySpendingItem] {
        InsightsAnalytics.categoryBreakdown(transactions: snapshot, targetMonth: .now)
            .filter { $0.netExpense > 0 }
    }

    private var currentAccounts: [AccountFlowItem] {
        InsightsAnalytics.accountBreakdown(transactions: snapshot, targetMonth: .now)
    }

    private var currentRecap: MonthlyRecapSummary {
        InsightsAnalytics.monthlyRecap(transactions: snapshot, targetMonth: .now)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("인사이트")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(AppTheme.primaryText)
                            Spacer()
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)

                        VStack(spacing: 12) {
                            NavigationLink {
                                TrendsInsightView()
                            } label: {
                                hubCard(
                                    icon: "chart.bar.fill",
                                    title: "트렌드",
                                    subtitle: "최근 3개월 저축률 \(currentTrends.savingsRatePercentage)% · 월 평균 지출 \(KRWFormatter.won(currentTrends.averageExpense))"
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                CategoryInsightView()
                            } label: {
                                hubCard(
                                    icon: "square.grid.2x2.fill",
                                    title: "카테고리별",
                                    subtitle: topCategorySubtitle
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                AccountInsightView()
                            } label: {
                                hubCard(
                                    icon: "creditcard.fill",
                                    title: "계좌별",
                                    subtitle: "이번 달 활성 계좌 \(currentAccounts.count)개 흐름 비교"
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                CalendarInsightView()
                            } label: {
                                hubCard(
                                    icon: "calendar",
                                    title: "캘린더",
                                    subtitle: "일별 지출·수입 달력 및 거래 내역 조회"
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                MonthlyRecapInsightView()
                            } label: {
                                hubCard(
                                    icon: "sparkles.rectangle.stack.fill",
                                    title: "월 결산",
                                    subtitle: "이번 달 순저축 \(KRWFormatter.won(currentRecap.netSavings)) · 이미지 공유"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var topCategorySubtitle: String {
        if let top = currentCategories.first {
            return "이번 달 1위: \(top.name) (\(top.sharePercentage)%, \(KRWFormatter.won(top.netExpense)))"
        }
        return "이번 달 카테고리별 지출 비중 및 전월 대비 변화"
    }

    private func hubCard(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(AppTheme.toggleLavender)
                .frame(width: 42, height: 42)
                .background(Circle().fill(AppTheme.toggleLavender.opacity(0.16)))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 20)
        .contentShape(Rectangle())
    }
}

struct MonthSwitcherBar: View {
    @Binding var displayedMonth: Date
    var onMonthChanged: ((Date) -> Void)? = nil

    private let calendar = Calendar.current

    private var isCurrentMonth: Bool {
        calendar.isDate(displayedMonth, equalTo: .now, toGranularity: .month)
    }

    private var titleText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy년 M월"
        return formatter.string(from: displayedMonth)
    }

    var body: some View {
        HStack {
            HStack(spacing: 10) {
                Button {
                    shift(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(AppTheme.surface))
                }
                .buttonStyle(.plain)

                Text(titleText)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.primaryText)

                Button {
                    shift(by: 1)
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

            if !isCurrentMonth {
                Button("이번 달") {
                    displayedMonth = .now
                    onMonthChanged?(.now)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(AppTheme.surfaceElevated))
                .buttonStyle(.plain)
            }
        }
    }

    private func shift(by delta: Int) {
        if let updated = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = updated
            onMonthChanged?(updated)
        }
    }
}
