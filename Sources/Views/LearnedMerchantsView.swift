import SwiftData
import SwiftUI

struct LearnedMerchantsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \MerchantCategoryCache.updatedAt, order: .reverse) private var entries: [MerchantCategoryCache]
    @Query(sort: \Category.sortOrder) private var categories: [Category]

    @State private var searchText: String = ""
    @State private var isShowingAddSheet = false
    @State private var editingEntry: MerchantCategoryCache?
    @State private var entryToDelete: MerchantCategoryCache?

    private var categoriesById: [UUID: Category] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    private var filteredEntries: [MerchantCategoryCache] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return entries }
        return entries.filter { entry in
            let merchantMatch = entry.normalizedMerchant.lowercased().contains(query)
            let categoryName = categoriesById[entry.categoryId]?.name.lowercased() ?? ""
            return merchantMatch || categoryName.contains(query)
        }
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if filteredEntries.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "brain.head.profile")
                                .font(.title2)
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text(entries.isEmpty ? "아직 기억한 가맹점이 없습니다" : "검색 결과가 없습니다")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                            Text("거래를 기록하면 가맹점별 카테고리가 자동으로 학습되며, 여기에서 언제든 수정하거나 추가할 수 있습니다.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.tertiaryText)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .darkCardStyle(cornerRadius: 20)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(filteredEntries.enumerated()), id: \.element.normalizedMerchant) { index, entry in
                                learnedMerchantRow(entry)

                                if index < filteredEntries.count - 1 {
                                    Divider().overlay(AppTheme.border).padding(.leading, 56)
                                }
                            }
                        }
                        .darkCardStyle(cornerRadius: 18)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("기억한 가맹점 (\(entries.count))")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "가맹점 또는 카테고리 검색")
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
            LearnedMerchantEditorSheet(existingEntry: nil)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingEntry) { entry in
            LearnedMerchantEditorSheet(existingEntry: entry)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "이 가맹점 학습 규칙을 삭제할까요?",
            isPresented: Binding(
                get: { entryToDelete != nil },
                set: { if !$0 { entryToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let target = entryToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                }
                entryToDelete = nil
            }
            Button("취소", role: .cancel) {
                entryToDelete = nil
            }
        }
    }

    private func learnedMerchantRow(_ entry: MerchantCategoryCache) -> some View {
        let category = categoriesById[entry.categoryId]
        let color = Color(hex: category?.colorHex ?? "#9CA3AF")
        let symbol = category?.sfSymbol ?? "questionmark.circle.fill"
        let categoryName = category?.name ?? DefaultDataSeeder.uncategorizedName

        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(Circle().fill(color.opacity(0.16)))

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.normalizedMerchant)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(categoryName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(color.opacity(0.15)))

                    Text(entry.updatedAt.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }

            Spacer()

            Menu {
                Button("카테고리 변경") {
                    editingEntry = entry
                }
                Button("삭제", role: .destructive) {
                    entryToDelete = entry
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture {
            editingEntry = entry
        }
    }
}

private struct LearnedMerchantEditorSheet: View {
    let existingEntry: MerchantCategoryCache?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.sortOrder) private var categories: [Category]

    @State private var merchantName: String = ""
    @State private var selectedCategoryId: UUID?
    @State private var didInit = false

    private var selectableCategories: [Category] {
        categories.filter { $0.name != DefaultDataSeeder.uncategorizedName }
    }

    private var canSave: Bool {
        !MerchantCategoryCache.normalize(merchantName).isEmpty && selectedCategoryId != nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("가맹점 이름")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        TextField("예: 샘플카페, 샘플마트", text: $merchantName)
                            .disabled(existingEntry != nil)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(AppTheme.surfaceElevated)
                            )
                            .foregroundStyle(existingEntry == nil ? AppTheme.primaryText : AppTheme.secondaryText)

                        if existingEntry == nil {
                            Text("앞으로 이 가맹점으로 결제/알림이 들어오면 AI 호출 없이 지정한 카테고리로 자동 분류됩니다.")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("자동 배정 카테고리")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)

                        HStack {
                            Text("카테고리")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.primaryText)
                            Spacer()
                            Picker("카테고리", selection: $selectedCategoryId) {
                                ForEach(selectableCategories) { cat in
                                    Text(cat.name).tag(UUID?.some(cat.id))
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

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(existingEntry == nil ? "가맹점 규칙 추가" : "가맹점 카테고리 수정")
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
                if let existingEntry {
                    merchantName = existingEntry.normalizedMerchant
                    selectedCategoryId = existingEntry.categoryId
                } else {
                    selectedCategoryId = selectableCategories.first?.id
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        guard let targetCategoryId = selectedCategoryId else { return }
        if let existingEntry {
            existingEntry.categoryId = targetCategoryId
            existingEntry.updatedAt = .now
        } else {
            try? TransactionPipelineService.upsertCategoryCache(
                merchant: merchantName,
                categoryId: targetCategoryId,
                in: modelContext
            )
        }
        try? modelContext.save()
        dismiss()
    }
}
