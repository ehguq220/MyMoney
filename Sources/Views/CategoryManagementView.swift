import SwiftData
import SwiftUI

struct CategoryManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query(sort: \MerchantCategoryCache.updatedAt, order: .reverse) private var learnedMerchants: [MerchantCategoryCache]

    @State private var isShowingAddSheet = false
    @State private var editingCategory: Category?
    @State private var categoryToDelete: Category?

    private var expenseCategories: [Category] {
        categories.filter { !$0.isIncome }
    }

    private var incomeCategories: [Category] {
        categories.filter { $0.isIncome }
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    NavigationLink {
                        LearnedMerchantsView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "brain.head.profile")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.toggleLavender)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(AppTheme.toggleLavender.opacity(0.16)))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("기억한 가맹점")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                Text("결제된 가맹점의 자동 카테고리를 관리합니다")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.secondaryText)
                            }

                            Spacer()

                            Text("\(learnedMerchants.count)곳")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)

                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                        .padding(14)
                        .darkCardStyle(cornerRadius: 18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    categorySection(title: "지출 카테고리", items: expenseCategories)
                    categorySection(title: "수입 카테고리", items: incomeCategories)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("카테고리 관리")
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
            CategoryEditorSheet(category: nil, nextSortOrder: (categories.map(\.sortOrder).max() ?? 0) + 1)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingCategory) { category in
            CategoryEditorSheet(category: category, nextSortOrder: category.sortOrder)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "이 카테고리를 삭제할까요? 기존 거래는 미분류 상태로 유지됩니다.",
            isPresented: Binding(
                get: { categoryToDelete != nil },
                set: { if !$0 { categoryToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let target = categoryToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                }
                categoryToDelete = nil
            }
            Button("취소", role: .cancel) {
                categoryToDelete = nil
            }
        }
    }

    private func categorySection(title: String, items: [Category]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.secondaryText)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, category in
                    HStack(spacing: 12) {
                        Image(systemName: category.sfSymbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(hex: category.colorHex))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color(hex: category.colorHex).opacity(0.16)))

                        Text(category.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.primaryText)

                        Spacer()

                        if category.name == DefaultDataSeeder.uncategorizedName {
                            Text("기본")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.tertiaryText)
                        } else {
                            Menu {
                                Button("편집") {
                                    editingCategory = category
                                }
                                Button("삭제", role: .destructive) {
                                    categoryToDelete = category
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .frame(width: 32, height: 32)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if index < items.count - 1 {
                        Divider().overlay(AppTheme.border).padding(.leading, 62)
                    }
                }
            }
            .darkCardStyle(cornerRadius: 18)
        }
    }
}

private struct CategoryEditorSheet: View {
    let category: Category?
    let nextSortOrder: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var name: String = ""
    @State private var sfSymbol: String = "tag.fill"
    @State private var colorHex: String = "#F97316"
    @State private var customColor: Color = Color(hex: "#F97316")
    @State private var isIncome: Bool = false
    @State private var didInit = false

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Preview badge
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: sfSymbol)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(Color(hex: colorHex))
                                    .frame(width: 56, height: 56)
                                    .background(Circle().fill(Color(hex: colorHex).opacity(0.18)))
                                Text(name.isEmpty ? "카테고리 이름" : name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("이름")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            TextField("예: 구독, 반려동물, 경조사", text: $name)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .foregroundStyle(AppTheme.primaryText)
                        }

                        Picker("구분", selection: $isIncome) {
                            Text("지출").tag(false)
                            Text("수입").tag(true)
                        }
                        .pickerStyle(.segmented)

                        VStack(alignment: .leading, spacing: 12) {
                            Text("색상")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 10)], spacing: 10) {
                                ForEach(AppTheme.curatedCategoryColors, id: \.self) { hex in
                                    Button {
                                        colorHex = hex
                                        customColor = Color(hex: hex)
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 34, height: 34)
                                            .overlay {
                                                if colorHex.caseInsensitiveCompare(hex) == .orderedSame {
                                                    Circle()
                                                        .strokeBorder(Color.white, lineWidth: 2.5)
                                                        .padding(-3)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            ColorPicker("색상 직접 고르기", selection: $customColor, supportsOpacity: false)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.primaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .onChange(of: customColor) { _, newColor in
                                    if let hex = newColor.toHexString() {
                                        colorHex = hex
                                    }
                                }
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text("아이콘")
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 10)], spacing: 10) {
                                ForEach(AppTheme.curatedCategorySymbols, id: \.self) { symbol in
                                    let isSelected = (sfSymbol == symbol)
                                    Button {
                                        sfSymbol = symbol
                                    } label: {
                                        Image(systemName: symbol)
                                            .font(.body)
                                            .foregroundStyle(isSelected ? Color.black : AppTheme.primaryText)
                                            .frame(width: 44, height: 44)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(isSelected ? Color.white : AppTheme.surfaceElevated)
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
            .navigationTitle(category == nil ? "카테고리 추가" : "카테고리 편집")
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
                if let category {
                    name = category.name
                    sfSymbol = category.sfSymbol
                    colorHex = category.colorHex
                    customColor = Color(hex: category.colorHex)
                    isIncome = category.isIncome
                } else {
                    customColor = Color(hex: colorHex)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let category {
            category.name = trimmed
            category.sfSymbol = sfSymbol
            category.colorHex = colorHex
            category.isIncome = isIncome
        } else {
            let created = Category(
                name: trimmed,
                sfSymbol: sfSymbol,
                colorHex: colorHex,
                isIncome: isIncome,
                sortOrder: nextSortOrder
            )
            modelContext.insert(created)
        }

        try? modelContext.save()
        dismiss()
    }
}
