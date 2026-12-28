import SwiftData
import SwiftUI

struct AllTransactionsView: View {
    @Query(sort: \Transaction.date, order: .reverse) private var allTransactions: [Transaction]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Category.sortOrder) private var categories: [Category]

    @State private var searchText: String = ""
    @State private var selectedType: TransactionType?
    @State private var selectedAccountId: UUID?
    @State private var selectedCategoryId: UUID?
    @State private var selectedMonthKey: String = "ALL"
    @State private var editingTransaction: Transaction?

    private let calendar = Calendar.current

    private var availableMonths: [(key: String, label: String)] {
        let keys = Set(allTransactions.map { monthKey(for: $0.date) })
        let sorted = keys.sorted(by: >)
        return sorted.map { key in
            let parts = key.split(separator: "-")
            let label = parts.count == 2 ? "\(parts[0])년 \(Int(parts[1]) ?? 1)월" : key
            return (key: key, label: label)
        }
    }

    private var filteredTransactions: [Transaction] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return allTransactions.filter { tx in
            if let selectedType, tx.type != selectedType {
                return false
            }
            if let selectedAccountId, tx.account?.id != selectedAccountId {
                return false
            }
            if let selectedCategoryId, tx.category?.id != selectedCategoryId {
                return false
            }
            if selectedMonthKey != "ALL", monthKey(for: tx.date) != selectedMonthKey {
                return false
            }
            if !query.isEmpty {
                let merchantMatch = tx.merchant.lowercased().contains(query)
                let memoMatch = tx.memo?.lowercased().contains(query) ?? false
                let categoryMatch = tx.category?.name.lowercased().contains(query) ?? false
                let accountMatch = tx.account?.name.lowercased().contains(query) ?? false
                if !merchantMatch && !memoMatch && !categoryMatch && !accountMatch {
                    return false
                }
            }
            return true
        }
    }

    private var hasActiveFilter: Bool {
        selectedType != nil || selectedAccountId != nil || selectedCategoryId != nil || selectedMonthKey != "ALL" || !searchText.isEmpty
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            VStack(spacing: 12) {
                filterBar

                if filteredTransactions.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.title2)
                            .foregroundStyle(AppTheme.tertiaryText)
                        Text("조건에 맞는 거래 내역이 없습니다")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Spacer()
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 8) {
                            ForEach(filteredTransactions) { tx in
                                Button {
                                    editingTransaction = tx
                                } label: {
                                    transactionRow(tx)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 108)
                    }
                }
            }
            .padding(.top, 8)
        }
        .navigationTitle("전체 거래 (\(filteredTransactions.count))")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "가맹점, 메모, 카테고리 검색")
        .sheet(item: $editingTransaction) { tx in
            TransactionEditorSheet(mode: .edit(tx))
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Button("전체 유형") { selectedType = nil }
                    ForEach(TransactionType.allCases) { item in
                        Button(item.displayName) { selectedType = item }
                    }
                } label: {
                    filterPill(
                        title: selectedType?.displayName ?? "유형: 전체",
                        isActive: selectedType != nil
                    )
                }

                Menu {
                    Button("전체 기간") { selectedMonthKey = "ALL" }
                    ForEach(availableMonths, id: \.key) { item in
                        Button(item.label) { selectedMonthKey = item.key }
                    }
                } label: {
                    let currentLabel = availableMonths.first(where: { $0.key == selectedMonthKey })?.label ?? "기간: 전체"
                    filterPill(title: currentLabel, isActive: selectedMonthKey != "ALL")
                }

                Menu {
                    Button("전체 계좌") { selectedAccountId = nil }
                    ForEach(accounts) { account in
                        Button(account.name) { selectedAccountId = account.id }
                    }
                } label: {
                    let label = accounts.first(where: { $0.id == selectedAccountId })?.name ?? "계좌: 전체"
                    filterPill(title: label, isActive: selectedAccountId != nil)
                }

                Menu {
                    Button("전체 카테고리") { selectedCategoryId = nil }
                    ForEach(categories) { category in
                        Button(category.name) { selectedCategoryId = category.id }
                    }
                } label: {
                    let label = categories.first(where: { $0.id == selectedCategoryId })?.name ?? "카테고리: 전체"
                    filterPill(title: label, isActive: selectedCategoryId != nil)
                }

                if hasActiveFilter {
                    Button("초기화") {
                        searchText = ""
                        selectedType = nil
                        selectedAccountId = nil
                        selectedCategoryId = nil
                        selectedMonthKey = "ALL"
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.dangerAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func filterPill(title: String, isActive: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(isActive ? Color.white : AppTheme.secondaryText)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(isActive ? AppTheme.toggleLavender : AppTheme.surface)
        )
        .overlay(
            Capsule()
                .strokeBorder(isActive ? Color.clear : AppTheme.border, lineWidth: 1)
        )
    }

    private func transactionRow(_ tx: Transaction) -> some View {
        let color = Color(hex: tx.category?.colorHex ?? "#9CA3AF")
        let symbol = tx.category?.sfSymbol ?? "questionmark.circle.fill"

        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(Circle().fill(color.opacity(0.16)))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tx.merchant)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                    if tx.isMerged {
                        Text("병합")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AppTheme.warningAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AppTheme.warningAccent.opacity(0.16)))
                    }
                }
                Text("\(dateString(tx.date)) · \(tx.category?.name ?? DefaultDataSeeder.uncategorizedName) · \(tx.account?.name ?? "미지정")")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(KRWFormatter.formatSigned(tx.amount, type: tx.type))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(tx.type == .income ? AppTheme.incomeAccent : (tx.type == .refund ? AppTheme.refundAccent : AppTheme.primaryText))
        }
        .padding(14)
        .darkCardStyle(cornerRadius: 16)
        .contentShape(Rectangle())
    }

    private func monthKey(for date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", comps.year ?? 2026, comps.month ?? 1)
    }

    private func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yy.MM.dd HH:mm"
        return formatter.string(from: date)
    }
}
