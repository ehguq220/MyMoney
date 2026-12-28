import SwiftData
import SwiftUI

struct AccountManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var isShowingAddSheet = false
    @State private var editingAccount: Account?
    @State private var accountToDelete: Account?

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if accounts.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "creditcard")
                                .font(.title2)
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text("등록된 결제수단이 없습니다")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .darkCardStyle(cornerRadius: 20)
                    } else {
                        ForEach(accounts) { account in
                            accountCard(account)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("결제수단 관리")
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
            AccountEditorSheet(account: nil)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingAccount) { account in
            AccountEditorSheet(account: account)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "이 결제수단을 삭제할까요? 기존 거래 내역은 유지됩니다.",
            isPresented: Binding(
                get: { accountToDelete != nil },
                set: { if !$0 { accountToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let target = accountToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                }
                accountToDelete = nil
            }
            Button("취소", role: .cancel) {
                accountToDelete = nil
            }
        }
    }

    private func accountCard(_ account: Account) -> some View {
        HStack(spacing: 12) {
            Image(systemName: account.type.sfSymbol)
                .font(.body)
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: 40, height: 40)
                .background(Circle().fill(AppTheme.surfaceElevated))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(account.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)

                    if account.isDefaultApplePay {
                        Text("Apple Pay 기본")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white))
                    }
                }

                Text(account.type.displayName)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            Menu {
                Button("편집") {
                    editingAccount = account
                }
                if !account.isDefaultApplePay {
                    Button("기본 Apple Pay로 설정") {
                        setDefaultApplePay(account)
                    }
                }
                Button("삭제", role: .destructive) {
                    accountToDelete = account
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(16)
        .darkCardStyle(cornerRadius: 18)
    }

    private func setDefaultApplePay(_ target: Account) {
        for item in accounts {
            item.isDefaultApplePay = (item.id == target.id)
        }
        try? modelContext.save()
    }
}

private struct AccountEditorSheet: View {
    let account: Account?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var existingAccounts: [Account]

    @State private var name: String = ""
    @State private var type: AccountType = .credit
    @State private var isDefaultApplePay: Bool = false
    @State private var didInit = false

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("결제수단 이름")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        TextField("예: 메인 신용카드, 생활비 계좌", text: $name)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(AppTheme.surfaceElevated)
                            )
                            .foregroundStyle(AppTheme.primaryText)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("유형")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        Picker("유형", selection: $type) {
                            ForEach(AccountType.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    Toggle("기본 Apple Pay 결제수단으로 사용", isOn: $isDefaultApplePay)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.primaryText)
                        .tint(AppTheme.toggleLavender)
                        .padding(.top, 4)

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(account == nil ? "결제수단 추가" : "결제수단 편집")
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
                if let account {
                    name = account.name
                    type = account.type
                    isDefaultApplePay = account.isDefaultApplePay
                } else {
                    isDefaultApplePay = existingAccounts.isEmpty
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if isDefaultApplePay {
            for existing in existingAccounts {
                existing.isDefaultApplePay = false
            }
        }

        if let account {
            account.name = trimmed
            account.type = type
            account.isDefaultApplePay = isDefaultApplePay
        } else {
            let created = Account(
                name: trimmed,
                type: type,
                isDefaultApplePay: isDefaultApplePay
            )
            modelContext.insert(created)
        }

        try? modelContext.save()
        dismiss()
    }
}
