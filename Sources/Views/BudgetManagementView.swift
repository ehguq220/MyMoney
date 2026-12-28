import SwiftData
import SwiftUI

struct BudgetManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query(sort: \Category.sortOrder) private var categories: [Category]

    @State private var isShowingAddSheet = false
    @State private var editingBudget: Budget?
    @State private var budgetToDelete: Budget?

    private var categoriesById: [UUID: Category] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if budgets.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "chart.pie")
                                .font(.title2)
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text("설정된 월 예산이 없습니다")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                            Text("우측 상단 + 버튼으로 전체 예산 또는 카테고리별 예산을 추가해 보세요.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.tertiaryText)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .darkCardStyle(cornerRadius: 20)
                    } else {
                        ForEach(budgets) { budget in
                            budgetCard(budget)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("예산 관리")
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
            BudgetEditorSheet(budget: nil)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingBudget) { budget in
            BudgetEditorSheet(budget: budget)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "이 예산을 삭제할까요?",
            isPresented: Binding(
                get: { budgetToDelete != nil },
                set: { if !$0 { budgetToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let target = budgetToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                }
                budgetToDelete = nil
            }
            Button("취소", role: .cancel) {
                budgetToDelete = nil
            }
        }
    }

    private func budgetCard(_ budget: Budget) -> some View {
        let cat = budget.categoryId.flatMap { categoriesById[$0] }
        let title = budget.categoryId == nil ? "전체 월 예산" : (cat?.name ?? DefaultDataSeeder.uncategorizedName)
        let symbol = cat?.sfSymbol ?? "chart.pie.fill"
        let color = Color(hex: cat?.colorHex ?? "#8E82E8")

        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                .background(Circle().fill(color.opacity(0.16)))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("월 한도 \(KRWFormatter.won(budget.monthlyLimit))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            Menu {
                Button("편집") { editingBudget = budget }
                Button("삭제", role: .destructive) { budgetToDelete = budget }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 18)
    }
}

private struct BudgetEditorSheet: View {
    let budget: Budget?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.sortOrder) private var categories: [Category]

    @State private var selectedCategoryId: UUID?
    @State private var limitText: String = ""
    @State private var didInit = false

    private var expenseCategories: [Category] {
        categories.filter { !$0.isIncome }
    }

    private var parsedLimit: Int {
        Int(limitText.filter(\.isNumber)) ?? 0
    }

    private var canSave: Bool {
        parsedLimit > 0
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                VStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("대상")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        HStack {
                            Text("예산 범위")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.primaryText)
                            Spacer()
                            Picker("예산 범위", selection: $selectedCategoryId) {
                                Text("전체 월 예산").tag(UUID?.none)
                                ForEach(expenseCategories) { category in
                                    Text(category.name).tag(UUID?.some(category.id))
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(.white)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AppTheme.surfaceElevated)
                        )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("월 예산 한도 (KRW)")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        HStack {
                            TextField("예: 500000", text: $limitText)
                                .keyboardType(.numberPad)
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                            Text("원")
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AppTheme.surfaceElevated)
                        )
                    }

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(budget == nil ? "예산 추가" : "예산 편집")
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
                if let budget {
                    selectedCategoryId = budget.categoryId
                    limitText = "\(budget.monthlyLimit)"
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        guard parsedLimit > 0 else { return }
        if let budget {
            budget.categoryId = selectedCategoryId
            budget.monthlyLimit = parsedLimit
        } else {
            modelContext.insert(
                Budget(categoryId: selectedCategoryId, monthlyLimit: parsedLimit)
            )
        }
        try? modelContext.save()
        dismiss()
    }
}
