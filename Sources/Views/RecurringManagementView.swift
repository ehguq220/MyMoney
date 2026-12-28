import SwiftData
import SwiftUI

struct RecurringManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RecurringRule.name) private var rules: [RecurringRule]
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]

    @State private var isShowingAddSheet = false
    @State private var editingRule: RecurringRule?
    @State private var ruleToDelete: RecurringRule?

    private var statusByRuleId: [UUID: SubscriptionRuleStatus] {
        let overview = InsightsAnalytics.subscriptionOverview(
            rules: InsightsAnalytics.recurringRuleInputs(rules),
            transactions: InsightsAnalytics.snapshot(transactions),
            targetMonth: .now,
            asOf: .now
        )
        return Dictionary(uniqueKeysWithValues: overview.ruleStatuses.map { ($0.id, $0) })
    }

    private var monthlyNormalizedTotal: Int {
        rules.filter(\.isActive).reduce(0) { $0 + $1.monthlyNormalizedAmount }
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("활성 구독 월 환산 합계")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text(KRWFormatter.won(monthlyNormalizedTotal))
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .darkCardStyle(cornerRadius: 20)

                    if rules.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "repeat")
                                .font(.title2)
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text("등록된 반복(구독) 지출이 없습니다")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .darkCardStyle(cornerRadius: 20)
                    } else {
                        ForEach(rules) { rule in
                            ruleCard(rule)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("반복(구독) 관리")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                }
            }
        }
        .sheet(isPresented: $isShowingAddSheet) {
            RecurringEditorSheet(rule: nil)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingRule) { rule in
            RecurringEditorSheet(rule: rule)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "이 반복(구독) 규칙을 삭제할까요?",
            isPresented: Binding(
                get: { ruleToDelete != nil },
                set: { if !$0 { ruleToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let target = ruleToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                }
                ruleToDelete = nil
            }
            Button("취소", role: .cancel) {
                ruleToDelete = nil
            }
        }
    }

    private func ruleCard(_ rule: RecurringRule) -> some View {
        let color = Color(hex: rule.category?.colorHex ?? "#8E82E8")
        let symbol = rule.category?.sfSymbol ?? "repeat"

        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                .background(Circle().fill(color.opacity(0.16)))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(rule.isActive ? AppTheme.primaryText : AppTheme.tertiaryText)
                    if !rule.isActive {
                        Text("일시중지")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.tertiaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AppTheme.surfaceElevated))
                    }
                }
                Text(scheduleSubtitle(for: rule))
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                if let status = statusByRuleId[rule.id],
                   status.hasActualPayment,
                   let actual = status.actualSpentThisMonth
                {
                    Text("실결제 \(KRWFormatter.won(actual))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(status.hasSurcharge ? AppTheme.warningAccent : AppTheme.incomeAccent)
                    if let variance = status.variance, variance != 0 {
                        let sign = variance > 0 ? "+" : "-"
                        Text("예정 \(KRWFormatter.won(rule.amount)) (\(sign)\(KRWFormatter.won(abs(variance))))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(variance > 0 ? AppTheme.dangerAccent : AppTheme.incomeAccent)
                    } else {
                        Text("이번 달 결제됨")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.incomeAccent)
                    }
                } else {
                    Text(KRWFormatter.won(rule.amount))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(rule.isActive ? AppTheme.primaryText : AppTheme.tertiaryText)
                    if rule.cycle == .yearly {
                        Text("월 \(KRWFormatter.won(rule.monthlyNormalizedAmount))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(AppTheme.tertiaryText)
                    }
                }
            }

            Menu {
                Button("편집") { editingRule = rule }
                Button(rule.isActive ? "일시중지" : "활성화") {
                    rule.isActive.toggle()
                    try? modelContext.save()
                }
                Button("삭제", role: .destructive) { ruleToDelete = rule }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 18)
    }

    private func scheduleSubtitle(for rule: RecurringRule) -> String {
        let cyclePart: String
        switch rule.cycle {
        case .monthly:
            cyclePart = "매월 \(rule.billingDay)일"
        case .yearly:
            cyclePart = "매년 \(rule.billingMonth ?? 1)월 \(rule.billingDay)일"
        }
        if let accountName = rule.account?.name {
            return "\(cyclePart) · \(accountName)"
        }
        return cyclePart
    }
}

private struct RecurringEditorSheet: View {
    let rule: RecurringRule?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var name: String = ""
    @State private var amountText: String = ""
    @State private var cycle: RecurringCycle = .monthly
    @State private var billingDay: Int = 1
    @State private var billingMonth: Int = 1
    @State private var selectedCategoryId: UUID?
    @State private var selectedAccountId: UUID?
    @State private var isActive: Bool = true
    @State private var didInit = false

    private var parsedAmount: Int { Int(amountText.filter(\.isNumber)) ?? 0 }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsedAmount > 0
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("구독 / 고정지출 이름")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            TextField("예: 클라우드 스토리지, 멤버십", text: $name)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("결제 금액 (KRW)")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            TextField("예: 12000", text: $amountText)
                                .keyboardType(.numberPad)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("결제 주기")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            Picker("주기", selection: $cycle) {
                                ForEach(RecurringCycle.allCases) { item in
                                    Text(item.displayName).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        VStack(spacing: 12) {
                            if cycle == .yearly {
                                HStack {
                                    Text("결제 월")
                                        .font(.subheadline)
                                        .foregroundStyle(AppTheme.secondaryText)
                                    Spacer()
                                    Picker("결제 월", selection: $billingMonth) {
                                        ForEach(1...12, id: \.self) { m in
                                            Text("\(m)월").tag(m)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(.white)
                                }
                                Divider().overlay(AppTheme.border)
                            }

                            HStack {
                                Text("결제 일")
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.secondaryText)
                                Spacer()
                                Picker("결제 일", selection: $billingDay) {
                                    ForEach(1...31, id: \.self) { d in
                                        Text("\(d)일").tag(d)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(.white)
                            }

                            Divider().overlay(AppTheme.border)

                            HStack {
                                Text("카테고리")
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.secondaryText)
                                Spacer()
                                Picker("카테고리", selection: $selectedCategoryId) {
                                    Text("선택 안 함").tag(UUID?.none)
                                    ForEach(categories.filter { !$0.isIncome }) { cat in
                                        Text(cat.name).tag(UUID?.some(cat.id))
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(.white)
                            }

                            Divider().overlay(AppTheme.border)

                            HStack {
                                Text("결제수단")
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.secondaryText)
                                Spacer()
                                Picker("결제수단", selection: $selectedAccountId) {
                                    Text("선택 안 함").tag(UUID?.none)
                                    ForEach(accounts) { account in
                                        Text(account.name).tag(UUID?.some(account.id))
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(.white)
                            }
                        }
                        .padding(16)
                        .darkCardStyle(cornerRadius: 16)

                        Toggle("활성 상태 (홈 대시보드 및 합계에 포함)", isOn: $isActive)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.primaryText)
                            .tint(AppTheme.toggleLavender)
                            .padding(.horizontal, 4)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(rule == nil ? "반복(구독) 추가" : "반복(구독) 편집")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                        .foregroundStyle(AppTheme.secondaryText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { save() }
                        .fontWeight(.semibold)
                        .foregroundStyle(canSave ? Color.white : AppTheme.tertiaryText)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                guard !didInit else { return }
                didInit = true
                if let rule {
                    name = rule.name
                    amountText = "\(rule.amount)"
                    cycle = rule.cycle
                    billingDay = rule.billingDay
                    billingMonth = rule.billingMonth ?? 1
                    selectedCategoryId = rule.category?.id
                    selectedAccountId = rule.account?.id
                    isActive = rule.isActive
                } else {
                    selectedAccountId = accounts.first(where: { $0.isDefaultApplePay })?.id
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, parsedAmount > 0 else { return }

        let chosenCategory = categories.first(where: { $0.id == selectedCategoryId })
        let chosenAccount = accounts.first(where: { $0.id == selectedAccountId })

        if let rule {
            rule.name = trimmed
            rule.amount = parsedAmount
            rule.cycle = cycle
            rule.billingDay = billingDay
            rule.billingMonth = (cycle == .yearly) ? billingMonth : nil
            rule.category = chosenCategory
            rule.account = chosenAccount
            rule.isActive = isActive
        } else {
            modelContext.insert(
                RecurringRule(
                    name: trimmed,
                    amount: parsedAmount,
                    cycle: cycle,
                    billingDay: billingDay,
                    billingMonth: (cycle == .yearly) ? billingMonth : nil,
                    category: chosenCategory,
                    account: chosenAccount,
                    isActive: isActive
                )
            )
        }
        try? modelContext.save()
        dismiss()
    }
}
