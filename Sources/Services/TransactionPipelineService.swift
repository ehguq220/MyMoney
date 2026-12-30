import Foundation
import SwiftData

enum PipelineExecutionResult: Sendable, Equatable {
    case saved(merchant: String, amount: Int, type: TransactionType)
    case merged(merchant: String, amount: Int, type: TransactionType)
    case filtered(reason: String)
    case failed(reason: String)

    var summaryMessage: String {
        switch self {
        case .saved(let merchant, let amount, let type):
            return "저장됨 (\(type.displayName)): \(merchant) \(amount.formatted())원"
        case .merged(let merchant, let amount, let type):
            return "교차 병합됨 (\(type.displayName)): \(merchant) \(amount.formatted())원"
        case .filtered(let reason):
            return "필터됨: \(reason)"
        case .failed(let reason):
            return "실패: \(reason)"
        }
    }
}

@MainActor
enum TransactionPipelineService {
    // MARK: - Track A (Apple Pay)

    static func handleApplePayIntent(
        merchant: String,
        amount: Double,
        currencyCode: String?,
        date: Date?
    ) async -> PipelineExecutionResult {
        let context = ModelContext(AppModelContainer.shared)
        return await processApplePay(
            merchant: merchant,
            amount: amount,
            currencyCode: currencyCode,
            date: date,
            in: context,
            aiParser: AppleFoundationModelParser()
        )
    }

    static func processApplePay(
        merchant: String,
        amount: Double,
        currencyCode: String?,
        date: Date?,
        in context: ModelContext,
        aiParser: any AIParserProtocol = AppleFoundationModelParser()
    ) async -> PipelineExecutionResult {
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedCurrency = currencyCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let rawInput = "merchant=\(trimmedMerchant) | amount=\(amount) | currency=\(normalizedCurrency ?? "KRW")"

        do {
            try DefaultDataSeeder.seedIfNeeded(in: context)
        } catch {
            return logAndReturnFailure(
                source: .applePay,
                rawInput: rawInput,
                reason: "초기 데이터 준비 실패: \(error.localizedDescription)",
                in: context
            )
        }

        let intAmount = Int(amount.rounded())
        guard intAmount > 0, !trimmedMerchant.isEmpty else {
            return logAndReturnFailure(
                source: .applePay,
                rawInput: rawInput,
                reason: "유효하지 않은 Apple Pay 입력(가맹점 또는 금액 누락)",
                in: context
            )
        }

        do {
            let defaultAccount = try fetchDefaultApplePayAccount(in: context)
            let resolvedCategory = try await resolveCategoryForApplePay(
                merchant: trimmedMerchant,
                in: context,
                aiParser: aiParser
            )

            let memo: String?
            if let code = normalizedCurrency, !code.isEmpty, code != "KRW" {
                memo = "통화: \(code)"
            } else {
                memo = nil
            }

            let candidate = IncomingTransactionCandidate(
                date: date ?? .now,
                amount: intAmount,
                type: .expense,
                merchant: trimmedMerchant,
                memo: memo,
                source: .applePay,
                account: defaultAccount,
                category: resolvedCategory,
                rawInput: rawInput
            )

            let outcome = try DeduplicationEngine.saveOrMerge(candidate: candidate, in: context)
            switch outcome {
            case .saved(let tx):
                try ShortcutLogStore.append(
                    source: .applePay,
                    rawInput: rawInput,
                    status: .saved,
                    reason: "Apple Pay 저장 완료 (카테고리: \(tx.category?.name ?? DefaultDataSeeder.uncategorizedName))",
                    in: context
                )
                return .saved(merchant: tx.merchant, amount: tx.amount, type: tx.type)

            case .merged(let tx):
                try ShortcutLogStore.append(
                    source: .applePay,
                    rawInput: rawInput,
                    status: .merged,
                    reason: "기존 알림 거래와 120초 이내 교차 병합 완료",
                    in: context
                )
                return .merged(merchant: tx.merchant, amount: tx.amount, type: tx.type)
            }
        } catch {
            return logAndReturnFailure(
                source: .applePay,
                rawInput: rawInput,
                reason: "Apple Pay 처리 오류: \(error.localizedDescription)",
                in: context
            )
        }
    }

    // MARK: - Track B (Notification & Unified Message)

    static func handleMessageIntent(
        message: String,
        accountId: UUID? = nil,
        accountName: String? = nil
    ) async -> PipelineExecutionResult {
        let context = ModelContext(AppModelContainer.shared)
        return await processMessage(
            message: message,
            accountId: accountId,
            accountName: accountName,
            receivedAt: .now,
            in: context,
            aiParser: AppleFoundationModelParser()
        )
    }

    static func processMessage(
        message: String,
        accountId: UUID? = nil,
        accountName: String? = nil,
        receivedAt: Date = .now,
        in context: ModelContext,
        aiParser: any AIParserProtocol = AppleFoundationModelParser()
    ) async -> PipelineExecutionResult {
        let split = NotificationMessageSplitter.split(message)
        return await processNotification(
            title: split.title,
            subtitle: split.subtitle,
            body: split.body,
            accountId: accountId,
            accountName: accountName,
            receivedAt: receivedAt,
            in: context,
            aiParser: aiParser
        )
    }

    static func handleNotificationIntent(
        title: String,
        subtitle: String?,
        body: String,
        accountId: UUID? = nil,
        accountName: String?
    ) async -> PipelineExecutionResult {
        let context = ModelContext(AppModelContainer.shared)
        return await processNotification(
            title: title,
            subtitle: subtitle,
            body: body,
            accountId: accountId,
            accountName: accountName,
            receivedAt: .now,
            in: context,
            aiParser: AppleFoundationModelParser()
        )
    }

    static func processNotification(
        title: String,
        subtitle: String?,
        body: String,
        accountId: UUID? = nil,
        accountName: String?,
        receivedAt: Date = .now,
        in context: ModelContext,
        aiParser: any AIParserProtocol = AppleFoundationModelParser()
    ) async -> PipelineExecutionResult {
        let rawInput = formatNotificationRawInput(
            title: title,
            subtitle: subtitle,
            body: body,
            accountName: accountName
        )

        do {
            try DefaultDataSeeder.seedIfNeeded(in: context)
        } catch {
            return logAndReturnFailure(
                source: .notification,
                rawInput: rawInput,
                reason: "초기 데이터 준비 실패: \(error.localizedDescription)",
                in: context
            )
        }

        // Stage 1: Deterministic local Swift Regex noise filter
        let filterResult = NotificationNoiseFilter.evaluate(
            title: title,
            subtitle: subtitle,
            body: body
        )
        if case .rejected(let reason) = filterResult {
            _ = try? ShortcutLogStore.append(
                source: .notification,
                rawInput: rawInput,
                status: .filtered,
                reason: "1단계 필터 제외: \(reason)",
                in: context
            )
            return .filtered(reason: reason)
        }

        // Stage 2: Load categories & accounts for fast-path or AI fallback
        let categories: [Category]
        let accounts: [Account]
        do {
            categories = try context.fetch(
                FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder, order: .forward)])
            )
            accounts = try context.fetch(
                FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt, order: .forward)])
            )
        } catch {
            return logAndReturnFailure(
                source: .notification,
                rawInput: rawInput,
                reason: "카테고리/계좌 조회 실패: \(error.localizedDescription)",
                in: context
            )
        }

        // Stage 2A: Deterministic Toss Regex Fast-Path (skips LLM amount/merchant parsing)
        if let fastMatch = TossNotificationFastPathParser.parse(
            title: title,
            subtitle: subtitle,
            body: body
        ) {
            do {
                let resolvedCategory = try await resolveCategoryUsingCacheThenAI(
                    merchant: fastMatch.merchant,
                    transactionType: fastMatch.type,
                    categories: categories,
                    in: context,
                    aiParser: aiParser
                )

                let matchedAccount = matchAccount(
                    explicitAccountId: accountId,
                    explicitName: accountName,
                    accountHint: fastMatch.accountHint,
                    accounts: accounts
                )

                let memo = buildFastPathMemo(body: body, cashbackNote: fastMatch.cashbackNote)

                let candidate = IncomingTransactionCandidate(
                    date: receivedAt,
                    amount: fastMatch.amount,
                    type: fastMatch.type,
                    merchant: fastMatch.merchant,
                    memo: memo,
                    source: .notification,
                    account: matchedAccount,
                    category: resolvedCategory,
                    rawInput: rawInput
                )

                let outcome = try DeduplicationEngine.saveOrMerge(candidate: candidate, in: context)

                // If an expense notification also includes cashback (e.g., "123캐시백"), record a separate income entry.
                var cashbackLogSuffix = ""
                if fastMatch.type == .expense, let cashbackAmount = fastMatch.cashbackAmount, cashbackAmount > 0 {
                    let cashbackCategory = try ensureCashbackCategory(in: categories, context: context)
                    let cashbackTx = Transaction(
                        date: receivedAt,
                        amount: cashbackAmount,
                        type: .income,
                        merchant: "\(fastMatch.merchant) 캐시백",
                        memo: fastMatch.cashbackNote,
                        source: .notification,
                        account: matchedAccount,
                        category: cashbackCategory
                    )
                    context.insert(cashbackTx)
                    try context.save()
                    cashbackLogSuffix = " + 캐시백 +\(cashbackAmount.formatted())원"
                }

                switch outcome {
                case .saved(let tx):
                    try ShortcutLogStore.append(
                        source: .notification,
                        rawInput: rawInput,
                        status: .saved,
                        reason: "토스 정규식(\(fastMatch.pattern.rawValue)) 저장 완료 (\(tx.type.displayName), 카테고리: \(tx.category?.name ?? DefaultDataSeeder.uncategorizedName))\(cashbackLogSuffix)",
                        in: context
                    )
                    return .saved(merchant: tx.merchant, amount: tx.amount, type: tx.type)

                case .merged(let tx):
                    try ShortcutLogStore.append(
                        source: .notification,
                        rawInput: rawInput,
                        status: .merged,
                        reason: "기존 Apple Pay 거래와 120초 이내 교차 병합 완료 (토스 \(fastMatch.pattern.rawValue))\(cashbackLogSuffix)",
                        in: context
                    )
                    return .merged(merchant: tx.merchant, amount: tx.amount, type: tx.type)
                }
            } catch {
                return logAndReturnFailure(
                    source: .notification,
                    rawInput: rawInput,
                    reason: "토스 정규식 거래 저장 오류: \(error.localizedDescription)",
                    in: context
                )
            }
        }

        // Stage 2B: Fallback to Apple Foundation Models @Generable structured parsing
        let parsed: ParsedNotification
        do {
            parsed = try await aiParser.parseNotification(
                title: title,
                subtitle: subtitle,
                body: body,
                categoryNames: categories.map(\.name),
                accountNames: accounts.map(\.name)
            )
        } catch {
            return logAndReturnFailure(
                source: .notification,
                rawInput: rawInput,
                reason: "2단계 AI 분석 실패: \(error.localizedDescription)",
                in: context
            )
        }

        guard parsed.isValidTransaction, parsed.amount > 0 else {
            let reason = "2단계 AI 판별 결과 비거래 알림 (isValid=\(parsed.isValidTransaction), type=\(parsed.type.rawValue), amount=\(parsed.amount), merchant=\(parsed.merchant))"
            _ = try? ShortcutLogStore.append(
                source: .notification,
                rawInput: rawInput,
                status: .filtered,
                reason: reason,
                in: context
            )
            return .filtered(reason: reason)
        }

        do {
            let trimmedMerchant = parsed.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let merchantName = trimmedMerchant.isEmpty
                ? title.trimmingCharacters(in: .whitespacesAndNewlines)
                : trimmedMerchant

            let resolvedCategory = try resolveCategoryForNotification(
                suggestedName: parsed.categoryName,
                merchant: merchantName,
                transactionType: parsed.type,
                categories: categories,
                in: context
            )

            let matchedAccount = matchAccount(
                explicitAccountId: accountId,
                explicitName: accountName,
                accountHint: parsed.accountHint,
                accounts: accounts
            )

            let bodySnippet = body.trimmingCharacters(in: .whitespacesAndNewlines)
            let memo: String? = bodySnippet.isEmpty ? nil : String(bodySnippet.prefix(120))

            let candidate = IncomingTransactionCandidate(
                date: receivedAt,
                amount: parsed.amount,
                type: parsed.type,
                merchant: merchantName.isEmpty ? "알 수 없는 거래처" : merchantName,
                memo: memo,
                source: .notification,
                account: matchedAccount,
                category: resolvedCategory,
                rawInput: rawInput
            )

            let outcome = try DeduplicationEngine.saveOrMerge(candidate: candidate, in: context)
            switch outcome {
            case .saved(let tx):
                try ShortcutLogStore.append(
                    source: .notification,
                    rawInput: rawInput,
                    status: .saved,
                    reason: "알림 저장 완료 (\(tx.type.displayName), 카테고리: \(tx.category?.name ?? DefaultDataSeeder.uncategorizedName))",
                    in: context
                )
                return .saved(merchant: tx.merchant, amount: tx.amount, type: tx.type)

            case .merged(let tx):
                try ShortcutLogStore.append(
                    source: .notification,
                    rawInput: rawInput,
                    status: .merged,
                    reason: "기존 Apple Pay 거래와 120초 이내 교차 병합 완료",
                    in: context
                )
                return .merged(merchant: tx.merchant, amount: tx.amount, type: tx.type)
            }
        } catch {
            return logAndReturnFailure(
                source: .notification,
                rawInput: rawInput,
                reason: "알림 거래 저장 오류: \(error.localizedDescription)",
                in: context
            )
        }
    }

    // MARK: - Helpers

    private static func fetchDefaultApplePayAccount(in context: ModelContext) throws -> Account? {
        let descriptor = FetchDescriptor<Account>(
            predicate: #Predicate { $0.isDefaultApplePay == true }
        )
        return try context.fetch(descriptor).first
    }

    private static func resolveCategoryForApplePay(
        merchant: String,
        in context: ModelContext,
        aiParser: any AIParserProtocol
    ) async throws -> Category {
        // 1. Check MerchantCategoryCache first (zero AI latency).
        if let cached = try lookupCachedCategory(for: merchant, in: context) {
            return cached
        }

        // 2. Unseen merchant: lightweight Apple AI classification with graceful fallback to "미분류".
        let expenseCategories = try context.fetch(
            FetchDescriptor<Category>(
                predicate: #Predicate { $0.isIncome == false },
                sortBy: [SortDescriptor(\.sortOrder, order: .forward)]
            )
        )
        let candidateNames = expenseCategories.map(\.name)

        if let predictedName = try? await aiParser.classifyCategory(
            merchant: merchant,
            categoryNames: candidateNames
        ),
           let matched = matchCategory(named: predictedName, in: expenseCategories)
        {
            if matched.name != DefaultDataSeeder.uncategorizedName {
                try upsertCategoryCache(merchant: merchant, categoryId: matched.id, in: context)
            }
            return matched
        }

        return try DefaultDataSeeder.ensureUncategorizedCategory(in: context)
    }

    private static func resolveCategoryUsingCacheThenAI(
        merchant: String,
        transactionType: TransactionType,
        categories: [Category],
        in context: ModelContext,
        aiParser: any AIParserProtocol
    ) async throws -> Category {
        // 1. Check MerchantCategoryCache first (zero AI latency).
        if let cached = try lookupCachedCategory(for: merchant, in: context) {
            return cached
        }

        // 2. Unseen merchant: lightweight Foundation Models classification with graceful fallback to "미분류".
        let wantsIncome = (transactionType == .income)
        let candidateCategories = categories.filter { $0.isIncome == wantsIncome }
        let searchPool = candidateCategories.isEmpty ? categories : candidateCategories
        let candidateNames = searchPool.map(\.name)

        if let predictedName = try? await aiParser.classifyCategory(
            merchant: merchant,
            categoryNames: candidateNames
        ),
           let matched = matchCategory(named: predictedName, in: searchPool)
        {
            if matched.name != DefaultDataSeeder.uncategorizedName, transactionType == .expense {
                try upsertCategoryCache(merchant: merchant, categoryId: matched.id, in: context)
            }
            return matched
        }

        return try DefaultDataSeeder.ensureUncategorizedCategory(in: context)
    }

    private static func buildFastPathMemo(body: String, cashbackNote: String?) -> String? {
        let bodySnippet = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCashback = cashbackNote?.trimmingCharacters(in: .whitespacesAndNewlines)

        var parts: [String] = []
        if let trimmedCashback, !trimmedCashback.isEmpty {
            parts.append(trimmedCashback)
        }
        if !bodySnippet.isEmpty {
            parts.append(String(bodySnippet.prefix(120)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func resolveCategoryForNotification(
        suggestedName: String,
        merchant: String,
        transactionType: TransactionType,
        categories: [Category],
        in context: ModelContext
    ) throws -> Category {
        // 1. Honor user's learned MerchantCategoryCache rule first before AI category suggestion.
        if let cached = try lookupCachedCategory(for: merchant, in: context) {
            return cached
        }

        // 2. Otherwise adopt AI's category suggestion and learn it for future transactions.
        if let matched = matchCategory(named: suggestedName, in: categories),
           matched.name != DefaultDataSeeder.uncategorizedName
        {
            try upsertCategoryCache(merchant: merchant, categoryId: matched.id, in: context)
            return matched
        }

        return try DefaultDataSeeder.ensureUncategorizedCategory(in: context)
    }

    private static func ensureCashbackCategory(in categories: [Category], context: ModelContext) throws -> Category {
        if let existing = categories.first(where: { $0.name == "환급·캐시백" }) {
            return existing
        }
        let created = Category(
            name: "환급·캐시백",
            sfSymbol: "arrow.uturn.backward.circle.fill",
            colorHex: "#14B8A6",
            isIncome: true,
            sortOrder: 102
        )
        context.insert(created)
        try context.save()
        return created
    }

    private static func lookupCachedCategory(for merchant: String, in context: ModelContext) throws -> Category? {
        let key = MerchantCategoryCache.normalize(merchant)
        guard !key.isEmpty else { return nil }

        let cacheDescriptor = FetchDescriptor<MerchantCategoryCache>(
            predicate: #Predicate { $0.normalizedMerchant == key }
        )
        guard let cacheEntry = try context.fetch(cacheDescriptor).first else {
            return nil
        }

        let categoryId = cacheEntry.categoryId
        let categoryDescriptor = FetchDescriptor<Category>(
            predicate: #Predicate { $0.id == categoryId }
        )
        return try context.fetch(categoryDescriptor).first
    }

    static func upsertCategoryCache(
        merchant: String,
        categoryId: UUID,
        in context: ModelContext
    ) throws {
        let key = MerchantCategoryCache.normalize(merchant)
        guard !key.isEmpty else { return }

        let descriptor = FetchDescriptor<MerchantCategoryCache>(
            predicate: #Predicate { $0.normalizedMerchant == key }
        )
        if let existing = try context.fetch(descriptor).first {
            existing.categoryId = categoryId
            existing.updatedAt = .now
        } else {
            context.insert(
                MerchantCategoryCache(
                    normalizedMerchant: key,
                    categoryId: categoryId,
                    updatedAt: .now
                )
            )
        }
    }

    private static func matchCategory(named rawName: String, in categories: [Category]) -> Category? {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let exact = categories.first(where: { $0.name == trimmed }) {
            return exact
        }
        return categories.first(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame })
    }

    private static func matchAccount(
        explicitAccountId: UUID? = nil,
        explicitName: String?,
        accountHint: String?,
        accounts: [Account]
    ) -> Account? {
        if let explicitAccountId,
           let matchedById = accounts.first(where: { $0.id == explicitAccountId })
        {
            return matchedById
        }

        let candidates = [explicitName, accountHint]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for candidate in candidates {
            if let exact = accounts.first(where: { $0.name.localizedCaseInsensitiveCompare(candidate) == .orderedSame }) {
                return exact
            }
            let normalizedCandidate = stripWhitespace(candidate)
            if !normalizedCandidate.isEmpty,
               let normalizedExact = accounts.first(where: {
                   stripWhitespace($0.name).localizedCaseInsensitiveCompare(normalizedCandidate) == .orderedSame
               })
            {
                return normalizedExact
            }
            if let partial = accounts.first(where: {
                $0.name.localizedCaseInsensitiveContains(candidate) ||
                candidate.localizedCaseInsensitiveContains($0.name)
            }) {
                return partial
            }
            if !normalizedCandidate.isEmpty,
               let normalizedPartial = accounts.first(where: {
                   let normalizedAccount = stripWhitespace($0.name)
                   return !normalizedAccount.isEmpty && (
                       normalizedAccount.localizedCaseInsensitiveContains(normalizedCandidate) ||
                       normalizedCandidate.localizedCaseInsensitiveContains(normalizedAccount)
                   )
               })
            {
                return normalizedPartial
            }
        }
        return nil
    }

    private static func stripWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
    }

    private static func formatNotificationRawInput(
        title: String,
        subtitle: String?,
        body: String,
        accountName: String?
    ) -> String {
        var parts = [
            "title=\(title)",
            "subtitle=\(subtitle ?? "")",
            "body=\(body)",
        ]
        if let accountName, !accountName.isEmpty {
            parts.append("account=\(accountName)")
        }
        return parts.joined(separator: " | ")
    }

    private static func logAndReturnFailure(
        source: ShortcutLogSource,
        rawInput: String,
        reason: String,
        in context: ModelContext
    ) -> PipelineExecutionResult {
        _ = try? ShortcutLogStore.append(
            source: source,
            rawInput: rawInput,
            status: .failed,
            reason: reason,
            in: context
        )
        return .failed(reason: reason)
    }
}
