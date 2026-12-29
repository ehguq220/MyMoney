import SwiftData
import SwiftUI

struct TransactionEditorSheet: View {
    enum Mode {
        case create
        case edit(Transaction)
    }

    private enum DutchPayCustomMode: String, CaseIterable, Identifiable {
        case divisor = "N명 나누기"
        case customAmount = "금액 직접 입력"
        var id: String { rawValue }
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

    // Collapsible Category Picker state (expanded on create, collapsed single row on edit)
    @State private var isCategoryExpanded: Bool = true

    // Dutch Pay state
    @State private var dutchOriginalAmount: Int?
    @State private var dutchSplitCount: Int?
    @State private var dutchAdjustedAmount: Int?
    @State private var isShowingCustomDutchInput: Bool = false
    @State private var customDutchMode: DutchPayCustomMode = .divisor
    @State private var customDivisorText: String = ""
    @State private var customShareText: String = ""

    @State private var isConfirmingDelete = false
    @State private var isConfirmingUnmerge = false
    @State private var errorMessage: String?
    @State private var didInitialize = false

    private var editingTransaction: Transaction? {
        if case .edit(let tx) = mode { return tx }
        return nil
    }

    private var parsedInputAmount: Int {
        let digitsOnly = amountText.filter(\.isNumber)
        return Int(digitsOnly) ?? 0
    }

    private var baseTotalForDutchPay: Int {
        dutchOriginalAmount ?? parsedInputAmount
    }

    private var effectiveFinalAmount: Int {
        if let adjusted = dutchAdjustedAmount, dutchOriginalAmount != nil {
            return adjusted
        }
        return parsedInputAmount
    }

    private var isDutchPayActive: Bool {
        dutchOriginalAmount != nil && dutchAdjustedAmount != nil
    }

    private var dutchExactDecimalText: String? {
        guard let original = dutchOriginalAmount else { return nil }
        if let count = dutchSplitCount, count >= 1 {
            return DutchPayCalculator.split(originalAmount: original, divisor: count).exactFormatted
        }
        if let adjusted = dutchAdjustedAmount {
            return DutchPaySplitResult.formatThreeDecimals(Double(adjusted))
        }
        return nil
    }

    private var filteredCategories: [Category] {
        let wantsIncome = (type == .income)
        let matching = categories.filter { $0.isIncome == wantsIncome }
        return matching.isEmpty ? categories : matching
    }

    private var selectedCategory: Category? {
        categories.first(where: { $0.id == selectedCategoryId })
    }

    private var canSave: Bool {
        effectiveFinalAmount > 0 && !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
                        dutchPaySection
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
            Text(isDutchPayActive ? "원래 금액 (KRW)" : "금액 (KRW)")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0", text: $amountText)
                    .keyboardType(.numberPad)
                    .font(.system(size: isDutchPayActive ? 22 : 32, weight: .bold).monospacedDigit())
                    .foregroundStyle(isDutchPayActive ? AppTheme.tertiaryText : AppTheme.primaryText)
                    .strikethrough(isDutchPayActive, color: AppTheme.tertiaryText)
                    .onChange(of: amountText) { _, _ in
                        recalculateDutchPayIfActive()
                    }
                Text("원")
                    .font((isDutchPayActive ? Font.subheadline : Font.title3).weight(.semibold))
                    .foregroundStyle(isDutchPayActive ? AppTheme.tertiaryText : AppTheme.secondaryText)
            }

            if isDutchPayActive, let adjusted = dutchAdjustedAmount {
                VStack(alignment: .leading, spacing: 3) {
                    Text(KRWFormatter.won(adjusted))
                        .font(.system(size: 32, weight: .bold).monospacedDigit())
                        .foregroundStyle(AppTheme.toggleLavender)

                    if let exactText = dutchExactDecimalText {
                        let suffix = dutchSplitCount.map { " (\($0)명 분할)" } ?? " (직접 입력)"
                        Text("\(exactText)\(suffix)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
                .padding(.top, 2)
            } else if parsedInputAmount > 0 {
                Text(KRWFormatter.formatSigned(parsedInputAmount, type: type))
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

    // MARK: - Dutch Pay Section (Strictly between 가맹점/내용 and 카테고리)

    private var dutchPaySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "person.2.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.toggleLavender)
                    Text("더치페이")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                }

                Spacer()

                if isDutchPayActive {
                    Button("초기화") {
                        withAnimation(.snappy(duration: 0.2)) {
                            resetDutchPay()
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.dangerAccent)
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                ForEach([2, 3, 4], id: \.self) { count in
                    let isSelected = (dutchSplitCount == count && !isShowingCustomDutchInput && isDutchPayActive)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isShowingCustomDutchInput = false
                            applyDutchDivisor(count)
                        }
                    } label: {
                        Text("\(count)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(isSelected ? Color.white : AppTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? AppTheme.toggleLavender : AppTheme.surfaceElevated)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(baseTotalForDutchPay <= 0)
                }

                let isCustomSelected = isShowingCustomDutchInput || (isDutchPayActive && !(dutchSplitCount == 2 || dutchSplitCount == 3 || dutchSplitCount == 4))
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        isShowingCustomDutchInput.toggle()
                    }
                } label: {
                    Text("직접 입력")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isCustomSelected ? Color.white : AppTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isCustomSelected ? AppTheme.toggleLavender : AppTheme.surfaceElevated)
                        )
                }
                .buttonStyle(.plain)
                .disabled(baseTotalForDutchPay <= 0)
            }

            if isShowingCustomDutchInput {
                VStack(spacing: 10) {
                    Picker("방식", selection: $customDutchMode) {
                        ForEach(DutchPayCustomMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 8) {
                        if customDutchMode == .divisor {
                            TextField("인원 수 (예: 5)", text: $customDivisorText)
                                .keyboardType(.numberPad)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .onChange(of: customDivisorText) { _, newVal in
                                    if let n = Int(newVal.filter(\.isNumber)), n >= 2 {
                                        applyDutchDivisor(n)
                                    }
                                }
                            Text("명")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        } else {
                            TextField("내 부담 금액 (원)", text: $customShareText)
                                .keyboardType(.numberPad)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(AppTheme.surfaceElevated)
                                )
                                .onChange(of: customShareText) { _, newVal in
                                    if let share = Int(newVal.filter(\.isNumber)), share > 0 {
                                        applyDutchCustomAmount(share)
                                    }
                                }
                            Text("원")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isDutchPayActive, let original = dutchOriginalAmount, let adjusted = dutchAdjustedAmount {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("원래 금액")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.tertiaryText)
                        Text(KRWFormatter.won(original))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.tertiaryText)
                            .strikethrough(true, color: AppTheme.tertiaryText)
                    }

                    Text(KRWFormatter.won(adjusted))
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(AppTheme.toggleLavender)

                    if let exactText = dutchExactDecimalText {
                        Text(exactText)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.toggleLavender.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AppTheme.toggleLavender.opacity(0.35), lineWidth: 1)
                )
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 18)
    }

    // MARK: - Collapsible Category Picker Section

    private var categoryPickerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.snappy(duration: 0.24)) {
                    isCategoryExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Text("카테고리")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.secondaryText)

                    Spacer()

                    if !isCategoryExpanded, let cat = selectedCategory {
                        HStack(spacing: 6) {
                            Image(systemName: cat.sfSymbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color(hex: cat.colorHex))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color(hex: cat.colorHex).opacity(0.16)))
                            Text(cat.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.primaryText)
                        }
                    }

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .rotationEffect(.degrees(isCategoryExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isCategoryExpanded {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                    ForEach(filteredCategories) { category in
                        let isSelected = selectedCategoryId == category.id
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                selectedCategoryId = category.id
                                if editingTransaction != nil {
                                    isCategoryExpanded = false
                                }
                            }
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
                .transition(.opacity.combined(with: .move(edge: .top)))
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

    // MARK: - State & Actions

    private func initializeStateIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true

        switch mode {
        case .create:
            type = .expense
            date = .now
            isCategoryExpanded = true
            selectedAccountId = accounts.first(where: { $0.isDefaultApplePay })?.id ?? accounts.first?.id
            selectedCategoryId = filteredCategories.first(where: { $0.name == DefaultDataSeeder.uncategorizedName })?.id
                ?? filteredCategories.first?.id

        case .edit(let tx):
            type = tx.type
            isCategoryExpanded = false
            merchant = tx.merchant
            date = tx.date
            selectedCategoryId = tx.category?.id
            selectedAccountId = tx.account?.id
            memo = tx.memo ?? ""

            if let original = tx.originalAmount {
                amountText = "\(original)"
                dutchOriginalAmount = original
                dutchSplitCount = tx.splitCount
                dutchAdjustedAmount = tx.amount
                if let count = tx.splitCount {
                    if !(count == 2 || count == 3 || count == 4) {
                        isShowingCustomDutchInput = true
                        customDutchMode = .divisor
                        customDivisorText = "\(count)"
                    }
                } else {
                    isShowingCustomDutchInput = true
                    customDutchMode = .customAmount
                    customShareText = "\(tx.amount)"
                }
            } else {
                amountText = "\(tx.amount)"
            }
        }
    }

    private func applyDutchDivisor(_ divisor: Int) {
        let base = parsedInputAmount > 0 ? parsedInputAmount : (dutchOriginalAmount ?? 0)
        guard base > 0, divisor >= 1 else { return }
        let result = DutchPayCalculator.split(originalAmount: base, divisor: divisor)
        dutchOriginalAmount = base
        dutchSplitCount = divisor
        dutchAdjustedAmount = result.roundedShare
    }

    private func applyDutchCustomAmount(_ customShare: Int) {
        let base = parsedInputAmount > 0 ? parsedInputAmount : (dutchOriginalAmount ?? 0)
        guard base > 0, customShare > 0 else { return }
        dutchOriginalAmount = base
        dutchSplitCount = nil
        dutchAdjustedAmount = customShare
    }

    private func recalculateDutchPayIfActive() {
        guard isDutchPayActive else { return }
        let newBase = parsedInputAmount
        guard newBase > 0 else {
            resetDutchPay()
            return
        }
        dutchOriginalAmount = newBase
        if let count = dutchSplitCount {
            dutchAdjustedAmount = DutchPayCalculator.split(originalAmount: newBase, divisor: count).roundedShare
        }
    }

    private func resetDutchPay() {
        if let original = dutchOriginalAmount {
            amountText = "\(original)"
        }
        dutchOriginalAmount = nil
        dutchSplitCount = nil
        dutchAdjustedAmount = nil
        isShowingCustomDutchInput = false
        customDivisorText = ""
        customShareText = ""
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
        guard effectiveFinalAmount > 0, !trimmedMerchant.isEmpty else { return }

        let chosenCategory = categories.first(where: { $0.id == selectedCategoryId })
        let chosenAccount = accounts.first(where: { $0.id == selectedAccountId })

        let finalAmount = effectiveFinalAmount
        let finalOriginalAmount = isDutchPayActive ? dutchOriginalAmount : nil
        let finalSplitCount = isDutchPayActive ? dutchSplitCount : nil

        switch mode {
        case .create:
            let created = Transaction(
                date: date,
                amount: finalAmount,
                type: type,
                merchant: trimmedMerchant,
                memo: trimmedMemo.isEmpty ? nil : trimmedMemo,
                source: .manual,
                account: chosenAccount,
                category: chosenCategory,
                originalAmount: finalOriginalAmount,
                splitCount: finalSplitCount
            )
            modelContext.insert(created)

        case .edit(let tx):
            tx.date = date
            tx.amount = finalAmount
            tx.originalAmount = finalOriginalAmount
            tx.splitCount = finalSplitCount
            tx.type = type
            tx.merchant = trimmedMerchant
            tx.memo = trimmedMemo.isEmpty ? nil : trimmedMemo
            tx.account = chosenAccount
            tx.category = chosenCategory
        }

        // Remember user's chosen category in MerchantCategoryCache for future transactions.
        if let chosenCategory,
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
