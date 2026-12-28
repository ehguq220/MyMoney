import SwiftData
import SwiftUI

struct GoalManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Goal.createdAt) private var goals: [Goal]

    @State private var isShowingAddSheet = false
    @State private var editingGoal: Goal?
    @State private var goalToDelete: Goal?

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if goals.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "target")
                                .font(.title2)
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text("등록된 저축 목표가 없습니다")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .darkCardStyle(cornerRadius: 20)
                    } else {
                        ForEach(goals) { goal in
                            goalCard(goal)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("목표 관리")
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
            GoalEditorSheet(goal: nil)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingGoal) { goal in
            GoalEditorSheet(goal: goal)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "이 목표를 삭제할까요?",
            isPresented: Binding(
                get: { goalToDelete != nil },
                set: { if !$0 { goalToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let target = goalToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                }
                goalToDelete = nil
            }
            Button("취소", role: .cancel) {
                goalToDelete = nil
            }
        }
    }

    private func goalCard(_ goal: Goal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: goal.sfSymbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.toggleLavender)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(AppTheme.toggleLavender.opacity(0.18)))

                VStack(alignment: .leading, spacing: 3) {
                    Text(goal.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text("\(KRWFormatter.won(goal.currentAmount)) / \(KRWFormatter.won(goal.targetAmount))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer()

                Text("\(goal.progressPercentage)%")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(AppTheme.toggleLavender)

                Menu {
                    Button("편집") { editingGoal = goal }
                    Button("삭제", role: .destructive) { goalToDelete = goal }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 28, height: 28)
                }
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
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 18)
    }
}

private struct GoalEditorSheet: View {
    let goal: Goal?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var title: String = ""
    @State private var sfSymbol: String = "target"
    @State private var targetText: String = ""
    @State private var currentText: String = "0"
    @State private var didInit = false

    private var parsedTarget: Int { Int(targetText.filter(\.isNumber)) ?? 0 }
    private var parsedCurrent: Int { Int(currentText.filter(\.isNumber)) ?? 0 }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsedTarget > 0
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("목표 이름")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            TextField("예: 비상금, 여행 자금", text: $title)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("목표 금액 (KRW)")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            TextField("예: 5000000", text: $targetText)
                                .keyboardType(.numberPad)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("현재 모은 금액 (KRW)")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            TextField("0", text: $currentText)
                                .keyboardType(.numberPad)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text("아이콘")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 10)], spacing: 10) {
                                ForEach(AppTheme.curatedGoalSymbols, id: \.self) { symbol in
                                    let isSelected = (sfSymbol == symbol)
                                    Button {
                                        sfSymbol = symbol
                                    } label: {
                                        Image(systemName: symbol)
                                            .font(.body)
                                            .foregroundStyle(isSelected ? Color.white : AppTheme.secondaryText)
                                            .frame(width: 46, height: 46)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(isSelected ? AppTheme.toggleLavender : AppTheme.surfaceElevated)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(goal == nil ? "목표 추가" : "목표 편집")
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
                if let goal {
                    title = goal.title
                    sfSymbol = goal.sfSymbol
                    targetText = "\(goal.targetAmount)"
                    currentText = "\(goal.currentAmount)"
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, parsedTarget > 0 else { return }

        if let goal {
            goal.title = trimmed
            goal.sfSymbol = sfSymbol
            goal.targetAmount = parsedTarget
            goal.currentAmount = parsedCurrent
        } else {
            modelContext.insert(
                Goal(
                    title: trimmed,
                    sfSymbol: sfSymbol,
                    targetAmount: parsedTarget,
                    currentAmount: parsedCurrent
                )
            )
        }
        try? modelContext.save()
        dismiss()
    }
}
