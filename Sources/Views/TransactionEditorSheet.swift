import SwiftData
import SwiftUI

struct TransactionEditorSheet: View {
    enum Mode {
        case create
        case edit(Transaction)
    }

    let mode: Mode

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var type: TransactionType = .expense
    @State private var amountText: String = ""
    @State private var merchant: String = ""
    @State private var date: Date = .now
    @State private var selectedCategoryId: UUID?
    @State private var selectedAccountId: UUID?
    @State private var memo: String = ""

    @State private var isConfirmingDelete = false
    @State private var isConfirmingUnmerge = false
    @State private var errorMessage: String?
    @State private var didInitialize = false

    private var editingTransaction: Transaction? {
        if case .edit(let tx) = mode { return tx }
        return nil
    }

    private var parsedAmount: Int {
        let digitsOnly = amountText.filter(\.isNumber)
        return Int(digitsOnly) ?? 0
    }

    private var filteredCategories: [Category] {
        let wantsIncome = (type == .income)
        let matching = categories.filter { $0.isIncome == wantsIncome }
        return matching.isEmpty ? categories : matching
    }

    private var canSave: Bool {
        parsedAmount > 0 && !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        if let tx = editingTransaction, tx.isMerged {
                            mergedBannerCard(for: tx)
                        }

                        typeSelectorSection
                        amountInputSection
                        detailsCardSection
                        categoryPickerSection

                        if editingTransaction != nil {
                            deleteButtonSection
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle(editingTransaction == nil ? "거래 추가" : "거래 상세")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                        .foregroundStyle(AppTheme.secondaryText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { saveTransaction() }
                        .fontWeight(.semibold)
                        .foregroundStyle(canSave ? Color.white : AppTheme.tertiaryText)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                initializeStateIfNeeded()
            }
            .alert("오류", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .confirmationDialog(
                "이 병합 거래를 Apple Pay와 알림 2건으로 다시 분리할까요?",
                isPresented: $isConfirmingUnmerge,
                titleVisibility: .visible
            ) {
                Button("병합 해제 (2건으로 분리)", role: .destructive) {
                    unmergeCurrentTransaction()
                }
                Button("취소", role: .cancel) {}
            }
            .confirmationDialog(
                "이 거래 내역을 삭제할까요?",
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("삭제", role: .destructive) {
                    deleteCurrentTransaction()
                }
                Button("취소", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
    }

    private func mergedBannerCard(for tx: Transaction) -> some View {
        let payload = tx.mergedRawSourcesJSON.flatMap { try? DeduplicationEngine.decodeMergedPayload($0) }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.merge")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.warningAccent)
                Text("교차 소스 병합 거래")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text("Apple Pay + 알림")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppTheme.warningAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(AppTheme.warningAccent.opacity(0.16)))
            }

            if let payload {
                VStack(alignment: .leading, spacing: 6) {
                    mergedSourceRow(
                        label: "Apple Pay",
                        merchant: payload.applePay.merchant,
                        date: payload.applePay.date
                    )
                    mergedSourceRow(
                        label: "알림",
                        merchant: payload.notification.merchant,
                        date: payload.notification.date
                    )
                }
            }

            Button {
                isConfirmingUnmerge = true
            } label: {
                HStack {
                    Image(systemName: "arrow.triangle.branch")
                    Text("병합 해제")
                        .fontWeight(.semibold)
                }
                .font(.subheadline)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.warningAccent)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 18)
    }

    private func mergedSourceRow(label: String, merchant: String, date: Date) -> some View {
        HStack {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 64, alignment: .leading)
            Text(merchant)
                .font(.caption)
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
            Spacer()
            Text(date.formatted(date: .omitted, time: .standard))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(AppTheme.tertiaryText)
        }
    }

    private var typeSelectorSection: some View {
        HStack(spacing: 6) {
            ForEach(TransactionType.allCases) { item in
                let isSelected = (type == item)
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        type = item
                        syncCategoryForCurrentType()
                    }
                } label: {
                    Text(item.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.black : AppTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? Color.white : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .darkCardStyle(cornerRadius: 16)
    }

    private var amountInputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("금액 (KRW)")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0", text: $amountText)
                    .keyboardType(.numberPad)
                    .font(.system(size: 32, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                Text("원")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(AppTheme.secondaryText)
            }

            if parsedAmount > 0 {
                Text(KRWFormatter.formatSigned(parsedAmount, type: type))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(amountPreviewColor)
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 18)
    }

    private var amountPreviewColor: Color {
        switch type {
        case .expense: return AppTheme.secondaryText
        case .income: return AppTheme.incomeAccent
        case .refund: return AppTheme.refundAccent
        case .transfer: return AppTheme.transferAccent
        }
    }

    private var detailsCardSection: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("가맹점 / 내용")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryText)
                TextField("예: 점심 식사, 마트 장보기", text: $merchant)
                    .font(.body)
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.surfaceElevated)
                    )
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

            Divider().overlay(AppTheme.border)

            DatePicker(
                "일시",
                selection: $date,
                displayedComponents: [.date, .hourAndMinute]
            )
            .font(.subheadline)
            .foregroundStyle(AppTheme.secondaryText)
            .tint(AppTheme.toggleLavender)

            Divider().overlay(AppTheme.border)

            VStack(alignment: .leading, spacing: 6) {
                Text("메모 (선택)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryText)
                TextField("메모 입력", text: $memo, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.surfaceElevated)
                    )
            }

            if let tx = editingTransaction {
                Divider().overlay(AppTheme.border)
                HStack {
                    Text("입력 출처")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Text(tx.isMerged ? "Apple Pay + 알림 병합" : tx.source.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 18)
    }

    private var categoryPickerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("카테고리")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                ForEach(filteredCategories) { category in
                    let isSelected = selectedCategoryId == category.id
                    Button {
                        selectedCategoryId = category.id
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: category.sfSymbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.black : Color(hex: category.colorHex))
                                .frame(width: 34, height: 34)
                                .background(
                                    Circle()
                                        .fill(isSelected ? Color.white : Color(hex: category.colorHex).opacity(0.16))
                                )

                            Text(category.name)
                                .font(.caption2.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? AppTheme.primaryText : AppTheme.secondaryText)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelected ? AppTheme.surfaceElevated : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(isSelected ? Color.white.opacity(0.35) : AppTheme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 18)
    }

    private var deleteButtonSection: some View {
        Button {
            isConfirmingDelete = true
        } label: {
            Text("거래 삭제")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.dangerAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .darkCardStyle(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }

    private func initializeStateIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        switch mode {
        case .create:
            type = .expense
            date = .now
            selectedAccountId = accounts.first(where: { $0.isDefaultApplePay })?.id ?? accounts.first?.id
            selectedCategoryId = filteredCategories.first(where: { $0.name == DefaultDataSeeder.uncategorizedName })?.id
                ?? filteredCategories.first?.id

        case .edit(let tx):
            type = tx.type
            amountText = "\(tx.amount)"
            merchant = tx.merchant
            date = tx.date
            selectedCategoryId = tx.category?.id
            selectedAccountId = tx.account?.id
            memo = tx.memo ?? ""
        }
    }

    private func syncCategoryForCurrentType() {
        if let selectedCategoryId,
           filteredCategories.contains(where: { $0.id == selectedCategoryId })
        {
            return
        }
        selectedCategoryId = filteredCategories.first?.id
    }

    private func saveTransaction() {
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMemo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard parsedAmount > 0, !trimmedMerchant.isEmpty else { return }

        let chosenCategory = categories.first(where: { $0.id == selectedCategoryId })
        let chosenAccount = accounts.first(where: { $0.id == selectedAccountId })

        switch mode {
        case .create:
            let created = Transaction(
                date: date,
                amount: parsedAmount,
                type: type,
                merchant: trimmedMerchant,
                memo: trimmedMemo.isEmpty ? nil : trimmedMemo,
                source: .manual,
                account: chosenAccount,
                category: chosenCategory
            )
            modelContext.insert(created)

        case .edit(let tx):
            tx.date = date
            tx.amount = parsedAmount
            tx.type = type
            tx.merchant = trimmedMerchant
            tx.memo = trimmedMemo.isEmpty ? nil : trimmedMemo
            tx.account = chosenAccount
            tx.category = chosenCategory
        }

        // Remember user's chosen expense category in MerchantCategoryCache for future Apple Pay taps.
        if type == .expense,
           let chosenCategory,
           chosenCategory.name != DefaultDataSeeder.uncategorizedName
        {
            try? TransactionPipelineService.upsertCategoryCache(
                merchant: trimmedMerchant,
                categoryId: chosenCategory.id,
                in: modelContext
            )
        }

        do {
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = "저장하지 못했습니다: \(error.localizedDescription)"
        }
    }

    private func unmergeCurrentTransaction() {
        guard let tx = editingTransaction else { return }
        do {
            _ = try DeduplicationEngine.unmerge(tx, in: modelContext)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteCurrentTransaction() {
        guard let tx = editingTransaction else { return }
        modelContext.delete(tx)
        do {
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = "삭제하지 못했습니다: \(error.localizedDescription)"
        }
    }
}
