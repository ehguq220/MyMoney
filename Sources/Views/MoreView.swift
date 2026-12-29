import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct MoreView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @Query(sort: \Budget.createdAt) private var budgets: [Budget]
    @Query(sort: \Goal.createdAt) private var goals: [Goal]
    @Query(sort: \RecurringRule.name) private var recurringRules: [RecurringRule]
    @Query(sort: \ShortcutDebugLog.timestamp, order: .reverse) private var debugLogs: [ShortcutDebugLog]

    @State private var isExportingBackup = false
    @State private var backupDocument: BackupFileDocument?
    @State private var exportFilename: String = BackupCodec.defaultFilename()

    @State private var isImportingBackup = false
    @State private var pendingRestoreData: Data?
    @State private var isConfirmingRestore = false

    @State private var alertTitle: String = ""
    @State private var alertMessage: String?

    private var appVersionLabel: String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "MyMoney v\(shortVersion) (\(buildNumber))"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        headerTitle
                        applePaySection
                        assetsSection
                        managementSection
                        dataAndDebugSection
                        footerSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .fileExporter(
                isPresented: $isExportingBackup,
                document: backupDocument,
                contentType: .json,
                defaultFilename: exportFilename
            ) { result in
                switch result {
                case .success(let url):
                    alertTitle = "백업 내보내기 완료"
                    alertMessage = "파일이 저장되었습니다.\n\(url.lastPathComponent)"
                case .failure(let error):
                    alertTitle = "백업 내보내기 실패"
                    alertMessage = error.localizedDescription
                }
            }
            .fileImporter(
                isPresented: $isImportingBackup,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handleImportSelection(result)
            }
            .confirmationDialog(
                "현재 저장된 모든 데이터(계좌·카테고리·거래·예산·목표·구독·캐시·로그)를 백업 파일 내용으로 교체할까요?",
                isPresented: $isConfirmingRestore,
                titleVisibility: .visible
            ) {
                Button("백업 복원하기", role: .destructive) {
                    performRestore()
                }
                Button("취소", role: .cancel) {
                    pendingRestoreData = nil
                }
            }
            .alert(alertTitle, isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private var headerTitle: some View {
        HStack {
            Text("더보기")
                .font(.title2.weight(.bold))
                .foregroundStyle(AppTheme.primaryText)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    private var applePaySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "apple.logo")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.primaryText)
                Text("기본 Apple Pay 결제수단")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
            }

            Text("Apple Pay 단축어 실행 시 자동으로 배정되는 단일 카드/계좌입니다.")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)

            if accounts.isEmpty {
                Text("등록된 결제수단이 없습니다. 아래 계좌 관리에서 추가해 주세요.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                Menu {
                    ForEach(accounts) { account in
                        Button {
                            setDefaultApplePayAccount(account)
                        } label: {
                            HStack {
                                Text("\(account.name) (\(account.type.displayName))")
                                if account.isDefaultApplePay {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        let current = accounts.first(where: { $0.isDefaultApplePay })
                        Image(systemName: current?.type.sfSymbol ?? "creditcard")
                            .foregroundStyle(AppTheme.primaryText)
                        Text(current?.name ?? "선택 안 함")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppTheme.surfaceElevated)
                    )
                }
            }
        }
        .padding(18)
        .darkCardStyle(cornerRadius: 20)
    }

    private var assetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("자산")

            VStack(spacing: 0) {
                NavigationLink {
                    BudgetManagementView()
                } label: {
                    menuRow(icon: "chart.pie.fill", title: "예산 관리", trailingText: "\(budgets.count)개")
                }
                .buttonStyle(.plain)

                Divider().overlay(AppTheme.border).padding(.leading, 52)

                NavigationLink {
                    GoalManagementView()
                } label: {
                    menuRow(icon: "target", title: "목표 관리", trailingText: "\(goals.count)개")
                }
                .buttonStyle(.plain)

                Divider().overlay(AppTheme.border).padding(.leading, 52)

                NavigationLink {
                    RecurringManagementView()
                } label: {
                    menuRow(
                        icon: "repeat",
                        title: "반복(구독) 관리",
                        trailingText: "\(recurringRules.filter(\.isActive).count)개 활성"
                    )
                }
                .buttonStyle(.plain)

                Divider().overlay(AppTheme.border).padding(.leading, 52)

                NavigationLink {
                    AccountManagementView()
                } label: {
                    menuRow(icon: "creditcard.fill", title: "계좌 관리", trailingText: "\(accounts.count)개")
                }
                .buttonStyle(.plain)
            }
            .darkCardStyle(cornerRadius: 20)
        }
    }

    private var managementSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("관리")

            VStack(spacing: 0) {
                NavigationLink {
                    CategoryManagementView()
                } label: {
                    menuRow(icon: "square.grid.2x2.fill", title: "카테고리 관리", trailingText: "\(categories.count)개")
                }
                .buttonStyle(.plain)

                Divider().overlay(AppTheme.border).padding(.leading, 52)

                NavigationLink {
                    AllTransactionsView()
                } label: {
                    menuRow(icon: "list.bullet.rectangle", title: "전체 거래", trailingText: "\(transactions.count)건")
                }
                .buttonStyle(.plain)
            }
            .darkCardStyle(cornerRadius: 20)
        }
    }

    private var dataAndDebugSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("데이터 및 디버그")

            VStack(alignment: .leading, spacing: 12) {
                Text("백업 내보내기 / 복원 (v3 스키마 · v1/v2 호환)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)

                Text("거래, 계좌, 카테고리, 예산, 목표, 구독, 가맹점 캐시를 JSON 파일로 Files 앱에 백업하거나 복원합니다.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)

                HStack(spacing: 10) {
                    Button {
                        prepareAndExportBackup()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text("백업 내보내기")
                                .fontWeight(.semibold)
                        }
                        .font(.subheadline)
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        isImportingBackup = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.down")
                            Text("백업 복원하기")
                                .fontWeight(.semibold)
                        }
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.primaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(AppTheme.surfaceElevated)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(AppTheme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .darkCardStyle(cornerRadius: 20)

            VStack(spacing: 0) {
                NavigationLink {
                    ShortcutDebugLogsView()
                } label: {
                    menuRow(
                        icon: "terminal.fill",
                        title: "단축어 디버그 로그",
                        trailingText: "최근 \(debugLogs.count)건"
                    )
                }
                .buttonStyle(.plain)
            }
            .darkCardStyle(cornerRadius: 20)
        }
    }

    private var footerSection: some View {
        Text(appVersionLabel)
            .font(.caption2.monospaced())
            .foregroundStyle(AppTheme.tertiaryText)
            .padding(.top, 8)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.secondaryText)
            .padding(.horizontal, 6)
    }

    private func menuRow(icon: String, title: String, trailingText: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: 28, height: 28)
                .background(Circle().fill(AppTheme.surfaceElevated))

            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.primaryText)

            Spacer()

            Text(trailingText)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)

            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .contentShape(Rectangle())
    }

    private func setDefaultApplePayAccount(_ target: Account) {
        for account in accounts {
            account.isDefaultApplePay = (account.id == target.id)
        }
        try? modelContext.save()
    }

    private func prepareAndExportBackup() {
        do {
            let data = try BackupCodec.exportBackup(from: modelContext)
            backupDocument = BackupFileDocument(data: data)
            exportFilename = BackupCodec.defaultFilename()
            isExportingBackup = true
        } catch {
            alertTitle = "백업 생성 실패"
            alertMessage = error.localizedDescription
        }
    }

    private func handleImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            alertTitle = "파일 선택 실패"
            alertMessage = error.localizedDescription

        case .success(let urls):
            guard let url = urls.first else { return }
            let didStartScope = url.startAccessingSecurityScopedResource()
            defer {
                if didStartScope {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                _ = try BackupCodec.decode(data)
                pendingRestoreData = data
                isConfirmingRestore = true
            } catch {
                alertTitle = "유효하지 않은 백업 파일"
                alertMessage = error.localizedDescription
            }
        }
    }

    private func performRestore() {
        guard let data = pendingRestoreData else { return }
        defer { pendingRestoreData = nil }

        do {
            let summary = try BackupCodec.restoreBackup(from: data, into: modelContext)
            alertTitle = "백업 복원 완료"
            alertMessage = "계좌 \(summary.accountCount)개, 카테고리 \(summary.categoryCount)개, 거래 \(summary.transactionCount)건, 예산 \(summary.budgetCount)개, 목표 \(summary.goalCount)개, 구독 \(summary.recurringRuleCount)개를 복원했습니다."
        } catch {
            alertTitle = "백업 복원 실패"
            alertMessage = error.localizedDescription
        }
    }
}
