import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BackupPayload: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 3

    let schemaVersion: Int
    let exportedAt: Date
    let accounts: [AccountDTO]
    let categories: [CategoryDTO]
    let transactions: [TransactionDTO]
    let merchantCategoryCaches: [MerchantCategoryCacheDTO]
    let shortcutDebugLogs: [ShortcutDebugLogDTO]
    let budgets: [BudgetDTO]
    let goals: [GoalDTO]
    let recurringRules: [RecurringRuleDTO]

    struct AccountDTO: Codable, Sendable, Equatable {
        let id: UUID
        let name: String
        let type: AccountType
        let isDefaultApplePay: Bool
        let createdAt: Date
    }

    struct CategoryDTO: Codable, Sendable, Equatable {
        let id: UUID
        let name: String
        let sfSymbol: String
        let colorHex: String
        let isIncome: Bool
        let sortOrder: Int
    }

    struct TransactionDTO: Codable, Sendable, Equatable {
        let id: UUID
        let date: Date
        let amount: Int
        let type: TransactionType
        let merchant: String
        let memo: String?
        let source: TransactionSource
        let accountId: UUID?
        let categoryId: UUID?
        let isMerged: Bool
        let mergedRawSourcesJSON: String?
        let originalAmount: Int?
        let splitCount: Int?

        init(
            id: UUID,
            date: Date,
            amount: Int,
            type: TransactionType,
            merchant: String,
            memo: String?,
            source: TransactionSource,
            accountId: UUID?,
            categoryId: UUID?,
            isMerged: Bool,
            mergedRawSourcesJSON: String?,
            originalAmount: Int? = nil,
            splitCount: Int? = nil
        ) {
            self.id = id
            self.date = date
            self.amount = amount
            self.type = type
            self.merchant = merchant
            self.memo = memo
            self.source = source
            self.accountId = accountId
            self.categoryId = categoryId
            self.isMerged = isMerged
            self.mergedRawSourcesJSON = mergedRawSourcesJSON
            self.originalAmount = originalAmount
            self.splitCount = splitCount
        }

        enum CodingKeys: String, CodingKey {
            case id, date, amount, type, merchant, memo, source, accountId, categoryId
            case isMerged, mergedRawSourcesJSON, originalAmount, splitCount
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try c.decode(UUID.self, forKey: .id)
            self.date = try c.decode(Date.self, forKey: .date)
            self.amount = try c.decode(Int.self, forKey: .amount)
            self.type = try c.decode(TransactionType.self, forKey: .type)
            self.merchant = try c.decode(String.self, forKey: .merchant)
            self.memo = try c.decodeIfPresent(String.self, forKey: .memo)
            self.source = try c.decode(TransactionSource.self, forKey: .source)
            self.accountId = try c.decodeIfPresent(UUID.self, forKey: .accountId)
            self.categoryId = try c.decodeIfPresent(UUID.self, forKey: .categoryId)
            self.isMerged = try c.decode(Bool.self, forKey: .isMerged)
            self.mergedRawSourcesJSON = try c.decodeIfPresent(String.self, forKey: .mergedRawSourcesJSON)
            self.originalAmount = try c.decodeIfPresent(Int.self, forKey: .originalAmount)
            self.splitCount = try c.decodeIfPresent(Int.self, forKey: .splitCount)
        }
    }

    struct MerchantCategoryCacheDTO: Codable, Sendable, Equatable {
        let normalizedMerchant: String
        let categoryId: UUID
        let updatedAt: Date
    }

    struct ShortcutDebugLogDTO: Codable, Sendable, Equatable {
        let id: UUID
        let timestamp: Date
        let source: ShortcutLogSource
        let rawInput: String
        let status: ShortcutLogStatus
        let reason: String
    }

    struct BudgetDTO: Codable, Sendable, Equatable {
        let id: UUID
        let categoryId: UUID?
        let monthlyLimit: Int
        let createdAt: Date
    }

    struct GoalDTO: Codable, Sendable, Equatable {
        let id: UUID
        let title: String
        let sfSymbol: String
        let targetAmount: Int
        let currentAmount: Int
        let createdAt: Date
    }

    struct RecurringRuleDTO: Codable, Sendable, Equatable {
        let id: UUID
        let name: String
        let amount: Int
        let cycle: RecurringCycle
        let billingDay: Int
        let billingMonth: Int?
        let categoryId: UUID?
        let accountId: UUID?
        let isActive: Bool
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case exportedAt
        case accounts
        case categories
        case transactions
        case merchantCategoryCaches
        case shortcutDebugLogs
        case budgets
        case goals
        case recurringRules
    }

    init(
        schemaVersion: Int = BackupPayload.currentSchemaVersion,
        exportedAt: Date,
        accounts: [AccountDTO],
        categories: [CategoryDTO],
        transactions: [TransactionDTO],
        merchantCategoryCaches: [MerchantCategoryCacheDTO],
        shortcutDebugLogs: [ShortcutDebugLogDTO],
        budgets: [BudgetDTO] = [],
        goals: [GoalDTO] = [],
        recurringRules: [RecurringRuleDTO] = []
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.accounts = accounts
        self.categories = categories
        self.transactions = transactions
        self.merchantCategoryCaches = merchantCategoryCaches
        self.shortcutDebugLogs = shortcutDebugLogs
        self.budgets = budgets
        self.goals = goals
        self.recurringRules = recurringRules
    }

    /// Supports backward-compatible decoding of v1.0 backup JSON files where `budgets`, `goals`, and `recurringRules` are absent.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        self.exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        self.accounts = try container.decode([AccountDTO].self, forKey: .accounts)
        self.categories = try container.decode([CategoryDTO].self, forKey: .categories)
        self.transactions = try container.decode([TransactionDTO].self, forKey: .transactions)
        self.merchantCategoryCaches = try container.decode([MerchantCategoryCacheDTO].self, forKey: .merchantCategoryCaches)
        self.shortcutDebugLogs = try container.decode([ShortcutDebugLogDTO].self, forKey: .shortcutDebugLogs)
        self.budgets = try container.decodeIfPresent([BudgetDTO].self, forKey: .budgets) ?? []
        self.goals = try container.decodeIfPresent([GoalDTO].self, forKey: .goals) ?? []
        self.recurringRules = try container.decodeIfPresent([RecurringRuleDTO].self, forKey: .recurringRules) ?? []
    }
}

struct BackupRestoreSummary: Sendable, Equatable {
    let accountCount: Int
    let categoryCount: Int
    let transactionCount: Int
    let cacheCount: Int
    let logCount: Int
    let budgetCount: Int
    let goalCount: Int
    let recurringRuleCount: Int
}

enum BackupCodecError: LocalizedError, Sendable {
    case unsupportedSchemaVersion(Int)
    case corruptedData(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "지원하지 않는 백업 버전입니다 (v\(version))."
        case .corruptedData(let message):
            return "백업 파일을 읽을 수 없습니다: \(message)"
        }
    }
}

struct BackupFileDocument: FileDocument, Sendable {
    static let readableContentTypes: [UTType] = [.json]

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let fileData = configuration.file.regularFileContents else {
            throw BackupCodecError.corruptedData("파일 내용이 비어 있습니다.")
        }
        self.data = fileData
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum BackupCodec {
    static func defaultFilename(for date: Date = .now, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let year = components.year ?? 2026
        let month = components.month ?? 1
        let day = components.day ?? 1
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(
            format: "AnyMoneyBackup_%04d%02d%02d_%02d%02d.json",
            year, month, day, hour, minute
        )
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func encode(_ payload: BackupPayload) throws -> Data {
        try makeEncoder().encode(payload)
    }

    static func decode(_ data: Data) throws -> BackupPayload {
        let payload: BackupPayload
        do {
            payload = try makeDecoder().decode(BackupPayload.self, from: data)
        } catch {
            throw BackupCodecError.corruptedData(error.localizedDescription)
        }

        guard payload.schemaVersion >= 1, payload.schemaVersion <= BackupPayload.currentSchemaVersion else {
            throw BackupCodecError.unsupportedSchemaVersion(payload.schemaVersion)
        }
        return payload
    }

    @MainActor
    static func exportBackup(from context: ModelContext, exportedAt: Date = .now) throws -> Data {
        let accounts = try context.fetch(
            FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        )
        let categories = try context.fetch(
            FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder, order: .forward)])
        )
        let transactions = try context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        )
        let caches = try context.fetch(
            FetchDescriptor<MerchantCategoryCache>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        )
        let logs = try context.fetch(
            FetchDescriptor<ShortcutDebugLog>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        )
        let budgets = try context.fetch(
            FetchDescriptor<Budget>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        )
        let goals = try context.fetch(
            FetchDescriptor<Goal>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        )
        let recurringRules = try context.fetch(
            FetchDescriptor<RecurringRule>(sortBy: [SortDescriptor(\.name, order: .forward)])
        )

        let payload = BackupPayload(
            schemaVersion: BackupPayload.currentSchemaVersion,
            exportedAt: exportedAt,
            accounts: accounts.map {
                BackupPayload.AccountDTO(
                    id: $0.id,
                    name: $0.name,
                    type: $0.type,
                    isDefaultApplePay: $0.isDefaultApplePay,
                    createdAt: $0.createdAt
                )
            },
            categories: categories.map {
                BackupPayload.CategoryDTO(
                    id: $0.id,
                    name: $0.name,
                    sfSymbol: $0.sfSymbol,
                    colorHex: $0.colorHex,
                    isIncome: $0.isIncome,
                    sortOrder: $0.sortOrder
                )
            },
            transactions: transactions.map {
                BackupPayload.TransactionDTO(
                    id: $0.id,
                    date: $0.date,
                    amount: $0.amount,
                    type: $0.type,
                    merchant: $0.merchant,
                    memo: $0.memo,
                    source: $0.source,
                    accountId: $0.account?.id,
                    categoryId: $0.category?.id,
                    isMerged: $0.isMerged,
                    mergedRawSourcesJSON: $0.mergedRawSourcesJSON,
                    originalAmount: $0.originalAmount,
                    splitCount: $0.splitCount
                )
            },
            merchantCategoryCaches: caches.map {
                BackupPayload.MerchantCategoryCacheDTO(
                    normalizedMerchant: $0.normalizedMerchant,
                    categoryId: $0.categoryId,
                    updatedAt: $0.updatedAt
                )
            },
            shortcutDebugLogs: logs.prefix(ShortcutLogStore.maxLogCount).map {
                BackupPayload.ShortcutDebugLogDTO(
                    id: $0.id,
                    timestamp: $0.timestamp,
                    source: $0.source,
                    rawInput: $0.rawInput,
                    status: $0.status,
                    reason: $0.reason
                )
            },
            budgets: budgets.map {
                BackupPayload.BudgetDTO(
                    id: $0.id,
                    categoryId: $0.categoryId,
                    monthlyLimit: $0.monthlyLimit,
                    createdAt: $0.createdAt
                )
            },
            goals: goals.map {
                BackupPayload.GoalDTO(
                    id: $0.id,
                    title: $0.title,
                    sfSymbol: $0.sfSymbol,
                    targetAmount: $0.targetAmount,
                    currentAmount: $0.currentAmount,
                    createdAt: $0.createdAt
                )
            },
            recurringRules: recurringRules.map {
                BackupPayload.RecurringRuleDTO(
                    id: $0.id,
                    name: $0.name,
                    amount: $0.amount,
                    cycle: $0.cycle,
                    billingDay: $0.billingDay,
                    billingMonth: $0.billingMonth,
                    categoryId: $0.category?.id,
                    accountId: $0.account?.id,
                    isActive: $0.isActive
                )
            }
        )

        return try encode(payload)
    }

    @MainActor
    static func restoreBackup(from data: Data, into context: ModelContext) throws -> BackupRestoreSummary {
        // Validate the full payload before modifying any existing SwiftData state.
        let payload = try decode(data)

        // Delete existing models cleanly (dependent records first so relationships release cleanly).
        for tx in try context.fetch(FetchDescriptor<Transaction>()) {
            context.delete(tx)
        }
        for rule in try context.fetch(FetchDescriptor<RecurringRule>()) {
            context.delete(rule)
        }
        for budget in try context.fetch(FetchDescriptor<Budget>()) {
            context.delete(budget)
        }
        for goal in try context.fetch(FetchDescriptor<Goal>()) {
            context.delete(goal)
        }
        for cache in try context.fetch(FetchDescriptor<MerchantCategoryCache>()) {
            context.delete(cache)
        }
        for log in try context.fetch(FetchDescriptor<ShortcutDebugLog>()) {
            context.delete(log)
        }
        for account in try context.fetch(FetchDescriptor<Account>()) {
            context.delete(account)
        }
        for category in try context.fetch(FetchDescriptor<Category>()) {
            context.delete(category)
        }

        var accountsById: [UUID: Account] = [:]
        var hasAssignedDefaultApplePay = false
        for dto in payload.accounts {
            let isDefault = dto.isDefaultApplePay && !hasAssignedDefaultApplePay
            if isDefault {
                hasAssignedDefaultApplePay = true
            }
            let account = Account(
                id: dto.id,
                name: dto.name,
                type: dto.type,
                isDefaultApplePay: isDefault,
                createdAt: dto.createdAt
            )
            context.insert(account)
            accountsById[dto.id] = account
        }

        var categoriesById: [UUID: Category] = [:]
        for dto in payload.categories {
            let category = Category(
                id: dto.id,
                name: dto.name,
                sfSymbol: dto.sfSymbol,
                colorHex: dto.colorHex,
                isIncome: dto.isIncome,
                sortOrder: dto.sortOrder
            )
            context.insert(category)
            categoriesById[dto.id] = category
        }

        for dto in payload.transactions {
            let transaction = Transaction(
                id: dto.id,
                date: dto.date,
                amount: dto.amount,
                type: dto.type,
                merchant: dto.merchant,
                memo: dto.memo,
                source: dto.source,
                account: dto.accountId.flatMap { accountsById[$0] },
                category: dto.categoryId.flatMap { categoriesById[$0] },
                isMerged: dto.isMerged,
                mergedRawSourcesJSON: dto.mergedRawSourcesJSON,
                originalAmount: dto.originalAmount,
                splitCount: dto.splitCount
            )
            context.insert(transaction)
        }

        // Deduplicate cache keys defensively in case an edited backup file repeats a key.
        var seenCacheKeys: Set<String> = []
        var restoredCacheCount = 0
        for dto in payload.merchantCategoryCaches {
            let key = MerchantCategoryCache.normalize(dto.normalizedMerchant)
            guard !key.isEmpty, seenCacheKeys.insert(key).inserted else { continue }
            let cache = MerchantCategoryCache(
                normalizedMerchant: key,
                categoryId: dto.categoryId,
                updatedAt: dto.updatedAt
            )
            context.insert(cache)
            restoredCacheCount += 1
        }

        let sortedLogs = payload.shortcutDebugLogs
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(ShortcutLogStore.maxLogCount)
        for dto in sortedLogs {
            let log = ShortcutDebugLog(
                id: dto.id,
                timestamp: dto.timestamp,
                source: dto.source,
                rawInput: dto.rawInput,
                status: dto.status,
                reason: dto.reason
            )
            context.insert(log)
        }

        for dto in payload.budgets {
            let budget = Budget(
                id: dto.id,
                categoryId: dto.categoryId,
                monthlyLimit: dto.monthlyLimit,
                createdAt: dto.createdAt
            )
            context.insert(budget)
        }

        for dto in payload.goals {
            let goal = Goal(
                id: dto.id,
                title: dto.title,
                sfSymbol: dto.sfSymbol,
                targetAmount: dto.targetAmount,
                currentAmount: dto.currentAmount,
                createdAt: dto.createdAt
            )
            context.insert(goal)
        }

        for dto in payload.recurringRules {
            let rule = RecurringRule(
                id: dto.id,
                name: dto.name,
                amount: dto.amount,
                cycle: dto.cycle,
                billingDay: dto.billingDay,
                billingMonth: dto.billingMonth,
                category: dto.categoryId.flatMap { categoriesById[$0] },
                account: dto.accountId.flatMap { accountsById[$0] },
                isActive: dto.isActive
            )
            context.insert(rule)
        }

        try context.save()

        return BackupRestoreSummary(
            accountCount: payload.accounts.count,
            categoryCount: payload.categories.count,
            transactionCount: payload.transactions.count,
            cacheCount: restoredCacheCount,
            logCount: sortedLogs.count,
            budgetCount: payload.budgets.count,
            goalCount: payload.goals.count,
            recurringRuleCount: payload.recurringRules.count
        )
    }
}
