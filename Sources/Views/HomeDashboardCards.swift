import Charts
import SwiftUI

// MARK: - 1. Budgets Dashboard Card

struct HomeBudgetsCard: View {
    let overview: BudgetOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(overview.headerSummary)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
            }

            if overview.evaluations.isEmpty {
                compactEmptyRow(icon: "chart.pie", text: "더보기 > 예산 관리에서 월 예산을 설정해 보세요")
            } else {
                VStack(spacing: 14) {
                    ForEach(overview.evaluations) { item in
                        budgetRow(item)
                    }
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 22)
    }

    private func budgetRow(_ item: BudgetEvaluation) -> some View {
        let barColor: Color = item.isOverBudget
            ? AppTheme.dangerAccent
            : (item.isWarning ? AppTheme.warningAccent : AppTheme.toggleLavender)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: item.sfSymbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(hex: item.colorHex))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color(hex: item.colorHex).opacity(0.16)))

                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                }

                Spacer()

                Text(item.remaining >= 0 ? "\(KRWFormatter.won(item.remaining)) 남음" : "\(KRWFormatter.won(abs(item.remaining))) 초과")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(item.remaining >= 0 ? AppTheme.primaryText : AppTheme.dangerAccent)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 8)

                    Capsule()
                        .fill(barColor)
                        .frame(width: max(item.progress > 0 ? 8 : 0, proxy.size.width * item.progress), height: 8)
                }
            }
            .frame(height: 8)

            HStack {
                Text("\(KRWFormatter.won(item.spent)) / \(KRWFormatter.won(item.monthlyLimit))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)

                Spacer()

                if item.isWarning {
                    Text("이 속도면 \(KRWFormatter.won(item.projectedMonthEndSpend))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(item.isOverBudget ? AppTheme.dangerAccent : AppTheme.warningAccent)
                } else {
                    Text("하루 \(KRWFormatter.won(item.dailyRemainingAllowance))")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(AppTheme.toggleLavender)
                }
            }
        }
    }
}

// MARK: - 2. Category Donut Chart Card ("어디에 썼을까요")

struct HomeCategoryDonutCard: View {
    let items: [CategorySpendingItem]
    let totalMonthlySpending: Int

    private var positiveItems: [CategorySpendingItem] {
        items.filter { $0.netExpense > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("어디에 썼을까요")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)

            if positiveItems.isEmpty {
                compactEmptyRow(icon: "chart.pie.fill", text: "이 달 지출 내역이 쌓이면 카테고리 비율이 표시됩니다")
            } else {
                Chart(positiveItems) { item in
                    SectorMark(
                        angle: .value("지출", item.netExpense),
                        innerRadius: .ratio(0.62),
                        angularInset: 2
                    )
                    .cornerRadius(4)
                    .foregroundStyle(Color(hex: item.colorHex))
                }
                .frame(height: 196)
                .chartLegend(.hidden)
                .chartBackground { proxy in
                    GeometryReader { geo in
                        if let plotFrame = proxy.plotFrame {
                            let frame = geo[plotFrame]
                            VStack(spacing: 3) {
                                Text("총 순지출")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.secondaryText)
                                Text(KRWFormatter.won(totalMonthlySpending))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(width: frame.width * 0.56)
                            .position(x: frame.midX, y: frame.midY)
                        }
                    }
                }

                VStack(spacing: 10) {
                    ForEach(positiveItems) { item in
                        HStack(spacing: 10) {
                            Image(systemName: item.sfSymbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color(hex: item.colorHex))
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color(hex: item.colorHex).opacity(0.16)))

                            Text(item.name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)

                            Text("\(item.sharePercentage)%")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(AppTheme.surfaceElevated))

                            Spacer()

                            Text(KRWFormatter.won(item.netExpense))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                        }
                    }
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 22)
    }
}

// MARK: - 3. Subscriptions & Upcoming 7 Days Card

struct HomeSubscriptionsCard: View {
    let overview: SubscriptionOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("구독 · 월 \(KRWFormatter.won(overview.monthlyNormalizedTotal))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                if !overview.activeRules.isEmpty {
                    Text("\(overview.activeRules.count)건")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            if overview.activeRules.isEmpty {
                compactEmptyRow(icon: "repeat", text: "더보기 > 반복(구독) 관리에서 고정지출을 등록해 보세요")
            } else {
                VStack(spacing: 12) {
                    ForEach(overview.ruleStatuses) { status in
                        let rule = status.rule
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 10) {
                                Image(systemName: rule.categorySymbol)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color(hex: rule.categoryColorHex))
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(Color(hex: rule.categoryColorHex).opacity(0.16)))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rule.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .lineLimit(1)
                                    Text(billingScheduleText(for: rule))
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.secondaryText)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    if status.hasActualPayment, let actual = status.actualSpentThisMonth {
                                        Text("실결제 \(KRWFormatter.won(actual))")
                                            .font(.caption.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(status.hasSurcharge ? AppTheme.warningAccent : AppTheme.incomeAccent)
                                        if let variance = status.variance, variance != 0 {
                                            let sign = variance > 0 ? "+" : "-"
                                            Text("예정 \(KRWFormatter.won(rule.amount)) (\(sign)\(KRWFormatter.won(abs(variance))))")
                                                .font(.system(size: 10, weight: .medium).monospacedDigit())
                                                .foregroundStyle(variance > 0 ? AppTheme.dangerAccent : AppTheme.incomeAccent)
                                        } else {
                                            Text("이번 달 결제됨")
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(AppTheme.incomeAccent)
                                        }
                                    } else {
                                        Text(KRWFormatter.won(rule.amount))
                                            .font(.caption.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(AppTheme.primaryText)
                                        if rule.cycle == .yearly {
                                            Text("월 \(KRWFormatter.won(rule.monthlyNormalizedAmount))")
                                                .font(.system(size: 10).monospacedDigit())
                                                .foregroundStyle(AppTheme.tertiaryText)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if !overview.upcomingWithin7Days.isEmpty {
                    Divider().overlay(AppTheme.border)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("예정 · 7일")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.secondaryText)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(overview.upcomingWithin7Days) { item in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(item.daysLabel)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(AppTheme.toggleLavender)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(Capsule().fill(AppTheme.toggleLavender.opacity(0.18)))
                                            Spacer()
                                        }

                                        Text(item.name)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(AppTheme.primaryText)
                                            .lineLimit(1)

                                        Text(KRWFormatter.won(item.amount))
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(AppTheme.secondaryText)
                                    }
                                    .frame(width: 132, alignment: .leading)
                                    .padding(12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(AppTheme.surfaceElevated)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(AppTheme.border, lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 22)
    }

    private func billingScheduleText(for rule: RecurringRuleInput) -> String {
        switch rule.cycle {
        case .monthly:
            return "매월 \(rule.billingDay)일"
        case .yearly:
            return "매년 \(rule.billingMonth ?? 1)월 \(rule.billingDay)일"
        }
    }
}

// MARK: - 4. Goals Dashboard Card

struct HomeGoalsCard: View {
    let goals: [Goal]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("목표")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                if !goals.isEmpty {
                    Text("\(goals.count)개")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            if goals.isEmpty {
                compactEmptyRow(icon: "target", text: "더보기 > 목표 관리에서 저축 목표를 추가해 보세요")
            } else {
                VStack(spacing: 14) {
                    ForEach(goals) { goal in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                HStack(spacing: 8) {
                                    Image(systemName: goal.sfSymbol)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.toggleLavender)
                                        .frame(width: 24, height: 24)
                                        .background(Circle().fill(AppTheme.toggleLavender.opacity(0.18)))

                                    Text(goal.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text("\(goal.progressPercentage)%")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(AppTheme.toggleLavender)
                            }

                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.white.opacity(0.08))
                                        .frame(height: 8)

                                    Capsule()
                                        .fill(AppTheme.toggleLavender)
                                        .frame(width: max(goal.progress > 0 ? 8 : 0, proxy.size.width * goal.progress), height: 8)
                                }
                            }
                            .frame(height: 8)

                            Text("\(KRWFormatter.won(goal.currentAmount)) / \(KRWFormatter.won(goal.targetAmount))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 22)
    }
}

private func compactEmptyRow(icon: String, text: String) -> some View {
    HStack(spacing: 10) {
        Image(systemName: icon)
            .font(.subheadline)
            .foregroundStyle(AppTheme.tertiaryText)
        Text(text)
            .font(.caption)
            .foregroundStyle(AppTheme.secondaryText)
    }
    .padding(.vertical, 6)
}
