import Foundation
import SwiftData
import XCTest
@testable import MyMoney

private final class MockAIParser: AIParserProtocol, @unchecked Sendable {
    var parseResult: Result<ParsedNotification, Error> = .failure(AIParserError.modelUnavailable("mock"))
    var classifyResult: Result<String, Error> = .success("식비")
    private(set) var parseCallCount = 0
    private(set) var classifyCallCount = 0

    func parseNotification(
        title: String,
        subtitle: String?,
        body: String,
        categoryNames: [String],
        accountNames: [String]
    ) async throws -> ParsedNotification {
        parseCallCount += 1
        return try parseResult.get()
    }

    func classifyCategory(
        merchant: String,
        categoryNames: [String]
    ) async throws -> String {
        classifyCallCount += 1
        return try classifyResult.get()
    }
}

final class NotificationNoiseFilterTests: XCTestCase {
    func testRejectsAdvertisingAndNoiseKeywordsWithoutPaymentIndicators() {
        let samples: [(String, String?, String)] = [
            ("프로모션", nil, "[광고] 주말 특가 이벤트 50% 혜택 받기"),
            ("보안 알림", nil, "본인확인 인증번호 [482910]을 입력하세요"),
            ("계정 알림", nil, "새 기기에서 로그인 되었습니다"),
            ("배송 안내", nil, "주문하신 상품이 배송 완료되었습니다"),
            ("쿠폰함", nil, "3,000원 할인 쿠폰이 도착했습니다"),
            ("보안", nil, "OTP 918273 로그인 승인 요청"),
            ("일반 알림", nil, "결제가 완료되었습니다"), // no currency or amount
            ("", nil, "   "),
        ]

        for (title, subtitle, body) in samples {
            let result = NotificationNoiseFilter.evaluate(title: title, subtitle: subtitle, body: body)
            XCTAssertFalse(result.isAccepted, "Expected rejection for: \(title) / \(body)")
        }
    }

    func testAcceptsValidPaymentRefundAndTransferNotifications() {
        let samples: [(String, String?, String)] = [
            ("결제 알림", "샘플카드", "일시불 12,500원 승인 테스트카페"),
            ("취소 알림", nil, "12,500원 결제취소 테스트카페"),
            ("해외 결제", nil, "USD 15.50 승인 Sample Store"),
            ("계좌 알림", nil, "50,000원 입금 테스트송금"),
            ("출금 알림", nil, "₩8,900 출금 테스트마트"),
        ]

        for (title, subtitle, body) in samples {
            let result = NotificationNoiseFilter.evaluate(title: title, subtitle: subtitle, body: body)
            XCTAssertTrue(result.isAccepted, "Expected acceptance for: \(title) / \(body)")
        }
    }
}

final class DeduplicationEngineTests: XCTestCase {
    @MainActor
    private func makeSeededContext() throws -> (ModelContainer, ModelContext) {
        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try DefaultDataSeeder.seedIfNeeded(in: context)
        return (container, context)
    }

    @MainActor
    func testCrossSourceMergesApplePayAndNotificationWithin120SecondsAndUnmergesCleanly() throws {
        let (container, context) = try makeSeededContext()
        _ = container
        let applePayAccount = try XCTUnwrap(context.fetch(FetchDescriptor<Account>()).first)
        let foodCategory = try XCTUnwrap(
            context.fetch(FetchDescriptor<MyMoney.Category>()).first(where: { $0.name == "식비" })
        )
        let cafeCategory = try XCTUnwrap(
            context.fetch(FetchDescriptor<MyMoney.Category>()).first(where: { $0.name == "카페·간식" })
        )

        let baseDate = Date(timeIntervalSince1970: 1_798_000_000)

        let firstOutcome = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate,
                amount: 6_500,
                type: .expense,
                merchant: "샘플카페",
                memo: nil,
                source: .applePay,
                account: applePayAccount,
                category: cafeCategory,
                rawInput: "ap-raw"
            ),
            in: context
        )
        guard case .saved = firstOutcome else {
            return XCTFail("First entry should be saved")
        }

        let secondOutcome = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate.addingTimeInterval(45),
                amount: 6_500,
                type: .expense,
                merchant: "샘플카페 본점",
                memo: "일시불 6,500원 승인",
                source: .notification,
                account: nil,
                category: foodCategory,
                rawInput: "notif-raw"
            ),
            in: context
        )

        guard case .merged(let mergedTx) = secondOutcome else {
            return XCTFail("Cross-source entry within 120s should merge")
        }

        XCTAssertTrue(mergedTx.isMerged)
        XCTAssertEqual(mergedTx.date, baseDate, "Should preserve Apple Pay exact timestamp")
        XCTAssertEqual(mergedTx.account?.id, applePayAccount.id, "Should preserve default Apple Pay account")
        XCTAssertEqual(mergedTx.merchant, "샘플카페 본점", "Should use notification's detailed merchant")
        XCTAssertEqual(mergedTx.memo, "일시불 6,500원 승인")
        XCTAssertNotNil(mergedTx.mergedRawSourcesJSON)

        let allBeforeUnmerge = try context.fetch(FetchDescriptor<Transaction>())
        XCTAssertEqual(allBeforeUnmerge.count, 1)

        // Unmerge back into 2 separate transactions
        let (restoredApplePay, restoredNotification) = try DeduplicationEngine.unmerge(mergedTx, in: context)
        XCTAssertFalse(restoredApplePay.isMerged)
        XCTAssertFalse(restoredNotification.isMerged)
        XCTAssertEqual(restoredApplePay.source, TransactionSource.applePay)
        XCTAssertEqual(restoredNotification.source, TransactionSource.notification)
        XCTAssertEqual(restoredApplePay.merchant, "샘플카페")
        XCTAssertEqual(restoredNotification.merchant, "샘플카페 본점")
        XCTAssertEqual(restoredApplePay.account?.id, applePayAccount.id)

        let allAfterUnmerge = try context.fetch(FetchDescriptor<Transaction>())
        XCTAssertEqual(allAfterUnmerge.count, 2)
    }

    @MainActor
    func testNeverAutoMergesSameSourceTransactions() throws {
        let (container, context) = try makeSeededContext()
        _ = container
        let baseDate = Date(timeIntervalSince1970: 1_798_000_000)

        // Apple Pay <-> Apple Pay (1 second apart, same amount) must NOT merge
        _ = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate,
                amount: 4_500,
                type: .expense,
                merchant: "샘플매장",
                memo: nil,
                source: .applePay,
                account: nil,
                category: nil,
                rawInput: "ap-1"
            ),
            in: context
        )
        let secondApplePay = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate.addingTimeInterval(1),
                amount: 4_500,
                type: .expense,
                merchant: "샘플매장",
                memo: nil,
                source: .applePay,
                account: nil,
                category: nil,
                rawInput: "ap-2"
            ),
            in: context
        )
        guard case .saved = secondApplePay else {
            return XCTFail("Same-source Apple Pay transactions must NEVER auto-merge")
        }

        // Notification <-> Notification (10 seconds apart, same amount) must NOT merge
        _ = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate.addingTimeInterval(500),
                amount: 9_000,
                type: .expense,
                merchant: "샘플식당",
                memo: nil,
                source: .notification,
                account: nil,
                category: nil,
                rawInput: "n-1"
            ),
            in: context
        )
        let secondNotif = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate.addingTimeInterval(510),
                amount: 9_000,
                type: .expense,
                merchant: "샘플식당",
                memo: nil,
                source: .notification,
                account: nil,
                category: nil,
                rawInput: "n-2"
            ),
            in: context
        )
        guard case .saved = secondNotif else {
            return XCTFail("Same-source Notification transactions must NEVER auto-merge")
        }
    }

    @MainActor
    func testNeverMergesBeyond120SecondsOrAcrossExpenseAndRefund() throws {
        let (container, context) = try makeSeededContext()
        _ = container
        let baseDate = Date(timeIntervalSince1970: 1_798_000_000)

        _ = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate,
                amount: 15_000,
                type: .expense,
                merchant: "샘플스토어",
                memo: nil,
                source: .applePay,
                account: nil,
                category: nil,
                rawInput: "ap"
            ),
            in: context
        )

        // 121 seconds later -> must NOT merge
        let lateOutcome = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate.addingTimeInterval(121),
                amount: 15_000,
                type: .expense,
                merchant: "샘플스토어",
                memo: nil,
                source: .notification,
                account: nil,
                category: nil,
                rawInput: "late-notif"
            ),
            in: context
        )
        guard case .saved = lateOutcome else {
            return XCTFail("Entries > 120s apart must not merge")
        }

        // Refund of same amount 30s later -> must NOT merge with expense
        let refundOutcome = try DeduplicationEngine.saveOrMerge(
            candidate: IncomingTransactionCandidate(
                date: baseDate.addingTimeInterval(30),
                amount: 15_000,
                type: .refund,
                merchant: "샘플스토어",
                memo: nil,
                source: .notification,
                account: nil,
                category: nil,
                rawInput: "refund-notif"
            ),
            in: context
        )
        guard case .saved = refundOutcome else {
            return XCTFail("Refund must never merge with an expense")
        }
    }
}

final class TransactionAggregatorTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testMonthlySummarySubtractsRefundsAndComparesSameElapsedPeriod() {
        let txs: [AggregatableTransaction] = [
            // Previous month (Feb 2026, 28 days)
            AggregatableTransaction(date: makeDate(year: 2026, month: 2, day: 5), amount: 50_000, type: .expense),
            AggregatableTransaction(date: makeDate(year: 2026, month: 2, day: 10), amount: 10_000, type: .refund),
            AggregatableTransaction(date: makeDate(year: 2026, month: 2, day: 20), amount: 80_000, type: .expense), // after day 15

            // Target month (Mar 2026, as of Mar 15)
            AggregatableTransaction(date: makeDate(year: 2026, month: 3, day: 2), amount: 30_000, type: .expense),
            AggregatableTransaction(date: makeDate(year: 2026, month: 3, day: 8), amount: 25_000, type: .expense),
            AggregatableTransaction(date: makeDate(year: 2026, month: 3, day: 9), amount: 5_000, type: .refund),
            AggregatableTransaction(date: makeDate(year: 2026, month: 3, day: 10), amount: 3_000_000, type: .income),
            AggregatableTransaction(date: makeDate(year: 2026, month: 3, day: 11), amount: 200_000, type: .transfer),
        ]

        let targetMonth = makeDate(year: 2026, month: 3, day: 15)
        let summary = TransactionAggregator.monthlySummary(
            for: txs,
            targetMonth: targetMonth,
            asOf: targetMonth,
            calendar: calendar
        )

        XCTAssertEqual(summary.grossExpense, 55_000)
        XCTAssertEqual(summary.totalRefund, 5_000)
        XCTAssertEqual(summary.netExpense, 50_000)
        XCTAssertEqual(summary.totalIncome, 3_000_000)
        XCTAssertEqual(summary.totalTransfer, 200_000)
        XCTAssertEqual(summary.elapsedDayIndicator, "15/31일")
        // Feb 1..15 net expense = 50,000 - 10,000 = 40,000 (Feb 20 excluded)
        XCTAssertEqual(summary.previousMonthSamePeriodNetExpense, 40_000)
        XCTAssertEqual(summary.differenceFromPreviousMonth, 10_000)
    }

    func testWeeklySummaryComputesSundayToSaturdayBuckets() {
        // 2026-12-29 is Tuesday -> week is Sun 2026-12-27 .. Sat 2027-01-02
        let txs: [AggregatableTransaction] = [
            AggregatableTransaction(date: makeDate(year: 2026, month: 12, day: 27), amount: 12_000, type: .expense),
            AggregatableTransaction(date: makeDate(year: 2026, month: 12, day: 29), amount: 20_000, type: .expense),
            AggregatableTransaction(date: makeDate(year: 2026, month: 12, day: 29), amount: 4_000, type: .refund),
        ]

        let weekly = TransactionAggregator.weeklySummary(
            for: txs,
            containing: makeDate(year: 2026, month: 12, day: 29),
            calendar: calendar
        )

        XCTAssertEqual(weekly.days.count, 7)
        XCTAssertEqual(weekly.days[0].weekdayLabel, "일")
        XCTAssertEqual(weekly.days[0].netExpense, 12_000)
        XCTAssertEqual(weekly.days[2].weekdayLabel, "화")
        XCTAssertEqual(weekly.days[2].netExpense, 16_000)
        XCTAssertEqual(weekly.days[6].weekdayLabel, "토")
        XCTAssertEqual(weekly.totalNetExpense, 28_000)
    }
}

final class BackupCodecTests: XCTestCase {
    func testDefaultFilenameMatchesExpectedFormat() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9, minute: 5))!
        XCTAssertEqual(
            BackupCodec.defaultFilename(for: date, calendar: cal),
            "AnyMoneyBackup_20261229_0905.json"
        )
    }

    @MainActor
    func testExportAndRestoreRoundTripAndProtectsAgainstCorruptJSON() throws {
        let sourceContainer = try AppModelContainer.makeInMemoryContainer()
        let sourceContext = ModelContext(sourceContainer)
        try DefaultDataSeeder.seedIfNeeded(in: sourceContext)

        let account = try XCTUnwrap(sourceContext.fetch(FetchDescriptor<Account>()).first)
        let category = try XCTUnwrap(sourceContext.fetch(FetchDescriptor<MyMoney.Category>()).first)

        sourceContext.insert(
            Transaction(
                date: Date(timeIntervalSince1970: 1_798_000_000),
                amount: 19_800,
                type: .expense,
                merchant: "테스트서점",
                memo: "도서 구매",
                source: .manual,
                account: account,
                category: category
            )
        )
        sourceContext.insert(
            MerchantCategoryCache(normalizedMerchant: "테스트서점", categoryId: category.id)
        )
        try ShortcutLogStore.append(
            source: .applePay,
            rawInput: "sample-log",
            status: .saved,
            reason: "테스트",
            in: sourceContext
        )

        let exportedData = try BackupCodec.exportBackup(from: sourceContext)

        // Restore into a brand-new container
        let targetContainer = try AppModelContainer.makeInMemoryContainer()
        let targetContext = ModelContext(targetContainer)
        let summary = try BackupCodec.restoreBackup(from: exportedData, into: targetContext)

        XCTAssertEqual(summary.accountCount, 1)
        XCTAssertEqual(summary.transactionCount, 1)
        XCTAssertEqual(summary.cacheCount, 1)
        XCTAssertEqual(summary.logCount, 1)

        let restoredTx = try XCTUnwrap(targetContext.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(restoredTx.merchant, "테스트서점")
        XCTAssertEqual(restoredTx.account?.id, account.id)
        XCTAssertEqual(restoredTx.category?.id, category.id)

        // Corrupt JSON must fail without wiping existing restored data
        let corruptData = Data("not-valid-json".utf8)
        XCTAssertThrowsError(try BackupCodec.restoreBackup(from: corruptData, into: targetContext))
        XCTAssertEqual(try targetContext.fetchCount(FetchDescriptor<Transaction>()), 1)
    }
}

final class TransactionPipelineServiceTests: XCTestCase {
    @MainActor
    func testApplePayUsesCacheSkipsAIAndFallsBackToUncategorizedOnError() async throws {
        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try DefaultDataSeeder.seedIfNeeded(in: context)

        let mockAI = MockAIParser()
        mockAI.classifyResult = .success("카페·간식")

        // 1st call: unseen merchant -> calls AI once and caches
        let first = await TransactionPipelineService.processApplePay(
            merchant: "샘플커피",
            amount: 5_200,
            currencyCode: "KRW",
            date: Date(timeIntervalSince1970: 1_798_100_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(first, .saved(merchant: "샘플커피", amount: 5_200, type: .expense))
        XCTAssertEqual(mockAI.classifyCallCount, 1)

        // 2nd call: same merchant -> hits cache, does NOT invoke AI
        let second = await TransactionPipelineService.processApplePay(
            merchant: "샘플커피",
            amount: 4_800,
            currencyCode: "KRW",
            date: Date(timeIntervalSince1970: 1_798_101_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(second, .saved(merchant: "샘플커피", amount: 4_800, type: .expense))
        XCTAssertEqual(mockAI.classifyCallCount, 1)

        // 3rd call: unseen merchant + AI error -> gracefully falls back to "미분류"
        mockAI.classifyResult = .failure(AIParserError.modelUnavailable("offline"))
        let third = await TransactionPipelineService.processApplePay(
            merchant: "신규가맹점",
            amount: 7_700,
            currencyCode: "KRW",
            date: Date(timeIntervalSince1970: 1_798_102_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(third, .saved(merchant: "신규가맹점", amount: 7_700, type: .expense))

        let savedTx = try XCTUnwrap(
            context.fetch(FetchDescriptor<Transaction>()).first(where: { $0.merchant == "신규가맹점" })
        )
        XCTAssertEqual(savedTx.category?.name, DefaultDataSeeder.uncategorizedName)
        XCTAssertEqual(savedTx.account?.isDefaultApplePay, true)
    }

    @MainActor
    func testNotificationPipelineFiltersNoiseParsesRefundAndRetainsLatest50Logs() async throws {
        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try DefaultDataSeeder.seedIfNeeded(in: context)

        let mockAI = MockAIParser()

        // Stage 1 noise filter rejects without invoking AI
        let filtered = await TransactionPipelineService.processNotification(
            title: "이벤트 알림",
            subtitle: nil,
            body: "[광고] 포인트 혜택 받기",
            accountName: nil,
            in: context,
            aiParser: mockAI
        )
        guard case .filtered = filtered else {
            return XCTFail("Expected noise notification to be filtered")
        }
        XCTAssertEqual(mockAI.parseCallCount, 0)

        // Stage 2 refund notification
        mockAI.parseResult = .success(
            ParsedNotification(
                merchant: "샘플온라인몰",
                amount: 12_500,
                type: .refund,
                categoryName: "쇼핑",
                accountHint: nil,
                isValidTransaction: true
            )
        )
        let refundResult = await TransactionPipelineService.processNotification(
            title: "결제취소",
            subtitle: "샘플카드",
            body: "12,500원 결제취소 샘플온라인몰",
            accountName: nil,
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(refundResult, .saved(merchant: "샘플온라인몰", amount: 12_500, type: .refund))
        XCTAssertEqual(mockAI.parseCallCount, 1)

        // Enforce 50-record cap on ShortcutDebugLog
        for i in 0..<60 {
            try ShortcutLogStore.append(
                source: .notification,
                rawInput: "entry-\(i)",
                status: .filtered,
                reason: "cap test",
                timestamp: Date(timeIntervalSince1970: 1_798_200_000 + Double(i)),
                in: context
            )
        }
        let logCount = try context.fetchCount(FetchDescriptor<ShortcutDebugLog>())
        XCTAssertEqual(logCount, ShortcutLogStore.maxLogCount)
    }

    @MainActor
    func testTossPatternAFastPathSkipsFullAIAndUsesCacheThenClassifier() async throws {
        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try DefaultDataSeeder.seedIfNeeded(in: context)

        let linkedCard = Account(name: "테스트카드", type: .credit, isDefaultApplePay: false)
        context.insert(linkedCard)
        try context.save()

        let mockAI = MockAIParser()
        mockAI.classifyResult = .success("쇼핑")

        // First call: Pattern A matches, skips parseNotification, calls classifyCategory once and caches
        let first = await TransactionPipelineService.processNotification(
            title: "12,500원 결제",
            subtitle: nil,
            body: "테스트카드 | 샘플상점(일시불)",
            accountName: nil,
            receivedAt: Date(timeIntervalSince1970: 1_798_300_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(first, .saved(merchant: "샘플상점", amount: 12_500, type: .expense))
        XCTAssertEqual(mockAI.parseCallCount, 0)
        XCTAssertEqual(mockAI.classifyCallCount, 1)

        let savedFirst = try XCTUnwrap(
            context.fetch(FetchDescriptor<Transaction>()).first(where: { $0.merchant == "샘플상점" })
        )
        XCTAssertEqual(savedFirst.account?.id, linkedCard.id)
        XCTAssertEqual(savedFirst.category?.name, "쇼핑")

        // Second call: same merchant hits MerchantCategoryCache (zero AI calls)
        let second = await TransactionPipelineService.processNotification(
            title: "24,000원 결제",
            subtitle: nil,
            body: "테스트카드 | 샘플상점(3개월)",
            accountName: nil,
            receivedAt: Date(timeIntervalSince1970: 1_798_301_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(second, .saved(merchant: "샘플상점", amount: 24_000, type: .expense))
        XCTAssertEqual(mockAI.parseCallCount, 0)
        XCTAssertEqual(mockAI.classifyCallCount, 1)
    }

    @MainActor
    func testTossPatternBDisambiguatesCashbackAndBalanceAndLeavesUnmatchedAccountNil() async throws {
        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try DefaultDataSeeder.seedIfNeeded(in: context)

        let mockAI = MockAIParser()
        mockAI.classifyResult = .success("카페·간식")

        // Cashback (150) + actual payment (8,500) + remaining balance (142,000) + unmatched card name
        let result = await TransactionPipelineService.processNotification(
            title: "150캐시백 받았어요",
            subtitle: nil,
            body: "8,500원결제 | 샘플카페 잔액 142,000원 (미등록체크카드)",
            accountName: nil,
            receivedAt: Date(timeIntervalSince1970: 1_798_310_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(result, .saved(merchant: "샘플카페", amount: 8_500, type: .expense))
        XCTAssertEqual(mockAI.parseCallCount, 0)
        XCTAssertEqual(mockAI.classifyCallCount, 1)

        let saved = try XCTUnwrap(
            context.fetch(FetchDescriptor<Transaction>()).first(where: { $0.merchant == "샘플카페" })
        )
        XCTAssertEqual(saved.amount, 8_500, "Must strictly record payment amount, never cashback or balance")
        XCTAssertNil(saved.account, "Unmatched accountHint must remain nil, never default Apple Pay card")
        XCTAssertEqual(saved.category?.name, "카페·간식")
        XCTAssertTrue(saved.memo?.contains("150캐시백") == true, "Cashback text in title must be appended to memo")

        // Verify separate cashback income transaction (+150원 under 환급·캐시백)
        let cashbackTx = try XCTUnwrap(
            context.fetch(FetchDescriptor<Transaction>()).first(where: { $0.merchant == "샘플카페 캐시백" })
        )
        XCTAssertEqual(cashbackTx.type, .income)
        XCTAssertEqual(cashbackTx.amount, 150)
        XCTAssertEqual(cashbackTx.category?.name, "환급·캐시백")
        XCTAssertNil(cashbackTx.account)
    }
}

final class TossNotificationFastPathParserTests: XCTestCase {
    func testPatternAExtractsCardMerchantAndStripsInstallmentInfo() {
        let oneTime = TossNotificationFastPathParser.parse(
            title: "12,500원 결제",
            subtitle: nil,
            body: "테스트카드 | 샘플상점(일시불)"
        )
        XCTAssertEqual(
            oneTime,
            TossFastPathResult(
                pattern: .patternA,
                amount: 12_500,
                type: .expense,
                merchant: "샘플상점",
                accountHint: "테스트카드",
                cashbackNote: nil
            )
        )

        let installment = TossNotificationFastPathParser.parse(
            title: "90,000원결제",
            subtitle: nil,
            body: "테스트카드 | 샘플전자(3개월)"
        )
        XCTAssertEqual(installment?.amount, 90_000)
        XCTAssertEqual(installment?.merchant, "샘플전자")
        XCTAssertEqual(installment?.accountHint, "테스트카드")

        let refund = TossNotificationFastPathParser.parse(
            title: "12,500원 취소",
            subtitle: nil,
            body: "테스트카드 | 샘플상점(일시불)"
        )
        XCTAssertEqual(refund?.amount, 12_500)
        XCTAssertEqual(refund?.type, .refund)
        XCTAssertEqual(refund?.merchant, "샘플상점")
    }

    func testPatternBExtractsStrictPaymentAmountIgnoresCashbackBalanceAndInstallmentParens() {
        let withCardName = TossNotificationFastPathParser.parse(
            title: "200원 캐시백",
            subtitle: nil,
            body: "14,900원 결제 | 샘플마트 잔액 310,000원 (테스트체크카드)"
        )
        XCTAssertEqual(
            withCardName,
            TossFastPathResult(
                pattern: .patternB,
                amount: 14_900,
                type: .expense,
                merchant: "샘플마트",
                accountHint: "테스트체크카드",
                cashbackNote: "200원 캐시백",
                cashbackAmount: 200
            )
        )

        let withInstallmentParen = TossNotificationFastPathParser.parse(
            title: "50캐시백",
            subtitle: nil,
            body: "6,000원결제 | 샘플베이커리 잔액 85,000원 (일시불)"
        )
        XCTAssertEqual(withInstallmentParen?.amount, 6_000)
        XCTAssertEqual(withInstallmentParen?.merchant, "샘플베이커리")
        XCTAssertNil(withInstallmentParen?.accountHint, "Installment keywords in parentheses must be ignored")
        XCTAssertEqual(withInstallmentParen?.cashbackNote, "50캐시백")
        XCTAssertEqual(withInstallmentParen?.cashbackAmount, 50)

        let refundPatternB = TossNotificationFastPathParser.parse(
            title: "123캐시백",
            subtitle: nil,
            body: "6,000원 취소 | 샘플베이커리 잔액 91,000원 (테스트체크카드)"
        )
        XCTAssertEqual(refundPatternB?.type, .refund)
        XCTAssertEqual(refundPatternB?.amount, 6_000)
        XCTAssertNil(refundPatternB?.cashbackAmount, "Refund notifications must never emit cashback income")
    }

    func testNonPaymentNoiseReturnsNilFromFastPathAndIsRejectedByNoiseFilter() {
        let promoTitle = "[광고] 500캐시백 혜택 이벤트"
        let promoBody = "테스트이벤트 | 지금 참여하면 잔액 10,000원 적립 혜택"

        XCTAssertNil(
            TossNotificationFastPathParser.parse(title: promoTitle, subtitle: nil, body: promoBody),
            "Cashback/balance noise without `원 결제` or `원 취소` must not match fast-path"
        )
        XCTAssertFalse(
            NotificationNoiseFilter.evaluate(title: promoTitle, subtitle: nil, body: promoBody).isAccepted,
            "Ad/event cashback noise without payment verb must be filtered"
        )
    }
}

final class BackupV2MigrationTests: XCTestCase {
    @MainActor
    func testRestoresLegacyV1BackupJSONWithoutPhase4Arrays() throws {
        let accountId = UUID()
        let categoryId = UUID()
        let txId = UUID()

        let legacyV1JSON = """
        {
          "schemaVersion": 1,
          "exportedAt": "2026-12-28T00:00:00Z",
          "accounts": [
            {
              "id": "\(accountId.uuidString)",
              "name": "테스트카드",
              "type": "credit",
              "isDefaultApplePay": true,
              "createdAt": "2026-12-01T00:00:00Z"
            }
          ],
          "categories": [
            {
              "id": "\(categoryId.uuidString)",
              "name": "식비",
              "sfSymbol": "fork.knife",
              "colorHex": "#F97316",
              "isIncome": false,
              "sortOrder": 0
            }
          ],
          "transactions": [
            {
              "id": "\(txId.uuidString)",
              "date": "2026-12-15T12:00:00Z",
              "amount": 11000,
              "type": "expense",
              "merchant": "샘플식당",
              "memo": null,
              "source": "manual",
              "accountId": "\(accountId.uuidString)",
              "categoryId": "\(categoryId.uuidString)",
              "isMerged": false,
              "mergedRawSourcesJSON": null
            }
          ],
          "merchantCategoryCaches": [],
          "shortcutDebugLogs": []
        }
        """

        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        let summary = try BackupCodec.restoreBackup(from: Data(legacyV1JSON.utf8), into: context)

        XCTAssertEqual(summary.accountCount, 1)
        XCTAssertEqual(summary.categoryCount, 1)
        XCTAssertEqual(summary.transactionCount, 1)
        XCTAssertEqual(summary.budgetCount, 0)
        XCTAssertEqual(summary.goalCount, 0)
        XCTAssertEqual(summary.recurringRuleCount, 0)
    }

    @MainActor
    func testV2BackupExportAndRestorePreservesBudgetsGoalsAndRecurringRules() throws {
        let sourceContainer = try AppModelContainer.makeInMemoryContainer()
        let sourceContext = ModelContext(sourceContainer)
        try DefaultDataSeeder.seedIfNeeded(in: sourceContext)

        let account = try XCTUnwrap(sourceContext.fetch(FetchDescriptor<Account>()).first)
        let category = try XCTUnwrap(sourceContext.fetch(FetchDescriptor<MyMoney.Category>()).first)

        sourceContext.insert(Budget(categoryId: nil, monthlyLimit: 1_500_000))
        sourceContext.insert(Budget(categoryId: category.id, monthlyLimit: 300_000))
        sourceContext.insert(Goal(title: "비상금", sfSymbol: "shield.fill", targetAmount: 5_000_000, currentAmount: 1_250_000))
        sourceContext.insert(
            RecurringRule(
                name: "샘플구독",
                amount: 120_000,
                cycle: .yearly,
                billingDay: 15,
                billingMonth: 6,
                category: category,
                account: account,
                isActive: true
            )
        )
        try sourceContext.save()

        let exportedData = try BackupCodec.exportBackup(from: sourceContext)
        let decoded = try BackupCodec.decode(exportedData)
        XCTAssertEqual(decoded.schemaVersion, 3)
        XCTAssertEqual(decoded.budgets.count, 2)
        XCTAssertEqual(decoded.goals.count, 1)
        XCTAssertEqual(decoded.recurringRules.count, 1)

        let targetContainer = try AppModelContainer.makeInMemoryContainer()
        let targetContext = ModelContext(targetContainer)
        let summary = try BackupCodec.restoreBackup(from: exportedData, into: targetContext)

        XCTAssertEqual(summary.budgetCount, 2)
        XCTAssertEqual(summary.goalCount, 1)
        XCTAssertEqual(summary.recurringRuleCount, 1)

        let restoredRule = try XCTUnwrap(targetContext.fetch(FetchDescriptor<RecurringRule>()).first)
        XCTAssertEqual(restoredRule.name, "샘플구독")
        XCTAssertEqual(restoredRule.cycle, .yearly)
        XCTAssertEqual(restoredRule.monthlyNormalizedAmount, 10_000)
        XCTAssertEqual(restoredRule.account?.id, account.id)
        XCTAssertEqual(restoredRule.category?.id, category.id)
    }
}

final class InsightsAnalyticsTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testBudgetPaceCalculationAdjustsForRefundsAndClassifiesWarningVsSafe() {
        let foodId = UUID()
        let cafeId = UUID()

        let budgets = [
            // Overall budget: limit 300,000
            BudgetInput(id: UUID(), categoryId: nil, title: "전체 예산", sfSymbol: "chart.pie.fill", colorHex: "#8E82E8", monthlyLimit: 300_000),
            // Food budget: limit 300,000, net spent 120,000 by day 10 of 30 -> projected 360,000 (WARNING)
            BudgetInput(id: UUID(), categoryId: foodId, title: "식비", sfSymbol: "fork.knife", colorHex: "#F97316", monthlyLimit: 300_000),
            // Cafe budget: limit 300,000, net spent 60,000 by day 10 of 30 -> projected 180,000 (SAFE, daily 12,000)
            BudgetInput(id: UUID(), categoryId: cafeId, title: "카페·간식", sfSymbol: "cup.and.saucer.fill", colorHex: "#A16207", monthlyLimit: 300_000),
        ]

        // April 2026 has 30 days; asOf = April 10 (elapsed = 10, remaining = 20)
        let txs = [
            AnalyticsTransaction(date: makeDate(year: 2026, month: 4, day: 2), amount: 150_000, type: .expense, categoryId: foodId, categoryName: "식비"),
            AnalyticsTransaction(date: makeDate(year: 2026, month: 4, day: 4), amount: 30_000, type: .refund, categoryId: foodId, categoryName: "식비"),
            AnalyticsTransaction(date: makeDate(year: 2026, month: 4, day: 5), amount: 60_000, type: .expense, categoryId: cafeId, categoryName: "카페·간식"),
        ]

        let ref = makeDate(year: 2026, month: 4, day: 10)
        let overview = InsightsAnalytics.evaluateBudgets(
            budgets: budgets,
            transactions: txs,
            targetMonth: ref,
            asOf: ref,
            calendar: calendar
        )

        // Overall: net spent = 180,000 -> projected 540,000 (WARNING)
        // Food: net spent = 120,000 -> projected 360,000 (WARNING)
        // Cafe: net spent = 60,000 -> projected 180,000 (SAFE)
        XCTAssertEqual(overview.warningCount, 2)
        XCTAssertEqual(overview.safeCount, 1)
        XCTAssertEqual(overview.headerSummary, "예산 · 주의 2 · 여유 1")

        let foodEval = overview.evaluations.first(where: { $0.categoryId == foodId })
        XCTAssertEqual(foodEval?.spent, 120_000)
        XCTAssertEqual(foodEval?.projectedMonthEndSpend, 360_000)
        XCTAssertEqual(foodEval?.isWarning, true)

        let cafeEval = overview.evaluations.first(where: { $0.categoryId == cafeId })
        XCTAssertEqual(cafeEval?.spent, 60_000)
        XCTAssertEqual(cafeEval?.remaining, 240_000)
        XCTAssertEqual(cafeEval?.projectedMonthEndSpend, 180_000)
        XCTAssertEqual(cafeEval?.dailyRemainingAllowance, 12_000)
        XCTAssertEqual(cafeEval?.isWarning, false)
    }

    func testRefundAdjustedCategoryAccountTrendsAndRecapAggregations() {
        let foodId = UUID()
        let shopId = UUID()
        let cardId = UUID()

        let txs = [
            // Previous month (Nov 2026)
            AnalyticsTransaction(date: makeDate(year: 2026, month: 11, day: 10), amount: 40_000, type: .expense, categoryId: foodId, categoryName: "식비", accountId: cardId, accountName: "테스트카드"),
            // Current month (Dec 2026)
            AnalyticsTransaction(date: makeDate(year: 2026, month: 12, day: 1), amount: 1_000_000, type: .income, categoryName: "급여", accountId: cardId, accountName: "테스트카드"),
            AnalyticsTransaction(date: makeDate(year: 2026, month: 12, day: 5), amount: 100_000, type: .expense, categoryId: foodId, categoryName: "식비", accountId: cardId, accountName: "테스트카드"),
            AnalyticsTransaction(date: makeDate(year: 2026, month: 12, day: 6), amount: 20_000, type: .refund, categoryId: foodId, categoryName: "식비", accountId: cardId, accountName: "테스트카드"),
            AnalyticsTransaction(date: makeDate(year: 2026, month: 12, day: 8), amount: 120_000, type: .expense, categoryId: shopId, categoryName: "쇼핑", accountId: nil, accountName: nil),
        ]

        let dec = makeDate(year: 2026, month: 12, day: 20)

        // Category breakdown
        let categories = InsightsAnalytics.categoryBreakdown(transactions: txs, targetMonth: dec, calendar: calendar)
        XCTAssertEqual(categories.first?.name, "쇼핑")
        XCTAssertEqual(categories.first?.netExpense, 120_000)
        let food = categories.first(where: { $0.categoryId == foodId })
        XCTAssertEqual(food?.netExpense, 80_000)
        XCTAssertEqual(food?.deltaFromPreviousMonth, 40_000)

        // Account breakdown (includes "미지정")
        let accounts = InsightsAnalytics.accountBreakdown(transactions: txs, targetMonth: dec, calendar: calendar)
        let cardFlow = accounts.first(where: { $0.accountId == cardId })
        XCTAssertEqual(cardFlow?.income, 1_000_000)
        XCTAssertEqual(cardFlow?.netExpense, 80_000)
        XCTAssertEqual(cardFlow?.netFlow, 920_000)
        let unassigned = accounts.first(where: { $0.accountId == nil })
        XCTAssertEqual(unassigned?.accountName, "미지정")
        XCTAssertEqual(unassigned?.netExpense, 120_000)

        // Trends 3M & savings rate
        let trends = InsightsAnalytics.trendsSummary(transactions: txs, period: .threeMonths, endingIn: dec, calendar: calendar)
        XCTAssertEqual(trends.points.count, 3)
        XCTAssertEqual(trends.totalIncome, 1_000_000)
        XCTAssertEqual(trends.totalNetExpense, 240_000) // Nov 40k + Dec 200k
        XCTAssertEqual(trends.savingsRatePercentage, 76) // (1_000_000 - 240_000) / 1_000_000 = 0.76

        // Zero income savings rate must be 0
        let zeroIncomeTrends = InsightsAnalytics.trendsSummary(transactions: [], period: .threeMonths, endingIn: dec, calendar: calendar)
        XCTAssertEqual(zeroIncomeTrends.savingsRate, 0.0)

        // Monthly recap
        let recap = InsightsAnalytics.monthlyRecap(transactions: txs, targetMonth: dec, calendar: calendar)
        XCTAssertEqual(recap.totalIncome, 1_000_000)
        XCTAssertEqual(recap.netExpense, 200_000)
        XCTAssertEqual(recap.totalRefund, 20_000)
        XCTAssertEqual(recap.netSavings, 800_000)
        XCTAssertEqual(recap.topCategories.count, 2)
        XCTAssertEqual(recap.transactionCount, 4)
    }

    func testSubscriptionOverviewNormalizesYearlyRulesAndFiltersUpcoming7Days() {
        let rules = [
            RecurringRuleInput(id: UUID(), name: "샘플스트리밍", amount: 15_000, cycle: .monthly, billingDay: 28, billingMonth: nil, categoryName: "문화·여가", categorySymbol: "tv", categoryColorHex: "#8B5CF6", accountName: "테스트카드", isActive: true),
            RecurringRuleInput(id: UUID(), name: "샘플연간구독", amount: 120_000, cycle: .yearly, billingDay: 3, billingMonth: 3, categoryName: "쇼핑", categorySymbol: "bag", categoryColorHex: "#EC4899", accountName: nil, isActive: true),
            RecurringRuleInput(id: UUID(), name: "비활성구독", amount: 30_000, cycle: .monthly, billingDay: 27, billingMonth: nil, categoryName: nil, categorySymbol: "repeat", categoryColorHex: "#8E82E8", accountName: nil, isActive: false),
        ]

        // Reference date: Feb 25, 2026 (2026 is not leap year -> Feb has 28 days)
        // - 샘플스트리밍 (day 28): Feb 28 = 3 days away -> INCLUDED
        // - 샘플연간구독 (Mar 3): Mar 3 = 6 days away -> INCLUDED
        // - 비활성구독: inactive -> EXCLUDED
        let overview = InsightsAnalytics.subscriptionOverview(
            rules: rules,
            asOf: makeDate(year: 2026, month: 2, day: 25),
            horizonDays: 7,
            calendar: calendar
        )

        XCTAssertEqual(overview.activeRules.count, 2)
        XCTAssertEqual(overview.monthlyNormalizedTotal, 25_000) // 15,000 + (120,000 / 12)
        XCTAssertEqual(overview.upcomingWithin7Days.count, 2)
        XCTAssertEqual(overview.upcomingWithin7Days[0].name, "샘플스트리밍")
        XCTAssertEqual(overview.upcomingWithin7Days[0].daysUntilBilling, 3)
        XCTAssertEqual(overview.upcomingWithin7Days[1].name, "샘플연간구독")
        XCTAssertEqual(overview.upcomingWithin7Days[1].daysUntilBilling, 6)
    }

    func testSubscriptionOverviewMatchesActualMonthlyPaymentAndComputesSurchargeVariance() {
        let telecomId = UUID()
        let streamingId = UUID()
        let cloudId = UUID()

        let rules = [
            RecurringRuleInput(id: telecomId, name: "샘플통신", amount: 15_000, cycle: .monthly, billingDay: 10, billingMonth: nil, categoryName: "주거·통신", categorySymbol: "wifi", categoryColorHex: "#06B6D4", accountName: "테스트카드", isActive: true),
            RecurringRuleInput(id: streamingId, name: "샘플스트리밍", amount: 12_000, cycle: .monthly, billingDay: 15, billingMonth: nil, categoryName: "문화·여가", categorySymbol: "tv", categoryColorHex: "#8B5CF6", accountName: nil, isActive: true),
            RecurringRuleInput(id: cloudId, name: "샘플클라우드", amount: 5_000, cycle: .monthly, billingDay: 25, billingMonth: nil, categoryName: "쇼핑", categorySymbol: "icloud", categoryColorHex: "#3B82F6", accountName: nil, isActive: true),
        ]

        let txs = [
            // Telecom billed with 3,500 surcharge (18,500 vs 15,000)
            AnalyticsTransaction(date: makeDate(year: 2026, month: 12, day: 10), amount: 18_500, type: .expense, merchant: "샘플통신 자동이체"),
            // Streaming billed 15,000 then partially refunded 3,000 -> net 12,000 (variance 0)
            AnalyticsTransaction(date: makeDate(year: 2026, month: 12, day: 15), amount: 15_000, type: .expense, merchant: "샘플스트리밍"),
            AnalyticsTransaction(date: makeDate(year: 2026, month: 12, day: 16), amount: 3_000, type: .refund, merchant: "샘플스트리밍"),
        ]

        let dec = makeDate(year: 2026, month: 12, day: 20)
        let overview = InsightsAnalytics.subscriptionOverview(
            rules: rules,
            transactions: txs,
            targetMonth: dec,
            asOf: dec,
            calendar: calendar
        )

        let telecomStatus = overview.ruleStatuses.first(where: { $0.id == telecomId })
        XCTAssertEqual(telecomStatus?.hasActualPayment, true)
        XCTAssertEqual(telecomStatus?.actualSpentThisMonth, 18_500)
        XCTAssertEqual(telecomStatus?.variance, 3_500)
        XCTAssertEqual(telecomStatus?.hasSurcharge, true)

        let streamingStatus = overview.ruleStatuses.first(where: { $0.id == streamingId })
        XCTAssertEqual(streamingStatus?.hasActualPayment, true)
        XCTAssertEqual(streamingStatus?.actualSpentThisMonth, 12_000)
        XCTAssertEqual(streamingStatus?.variance, 0)
        XCTAssertEqual(streamingStatus?.hasSurcharge, false)

        let cloudStatus = overview.ruleStatuses.first(where: { $0.id == cloudId })
        XCTAssertEqual(cloudStatus?.hasActualPayment, false)
        XCTAssertNil(cloudStatus?.actualSpentThisMonth)
        XCTAssertNil(cloudStatus?.variance)
    }
}

final class MerchantCategoryCacheTests: XCTestCase {
    @MainActor
    func testUpsertOverrideLookupAndDeleteLearnedMerchant() async throws {
        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try DefaultDataSeeder.seedIfNeeded(in: context)

        let food = try XCTUnwrap(context.fetch(FetchDescriptor<MyMoney.Category>()).first(where: { $0.name == "식비" }))
        let cafe = try XCTUnwrap(context.fetch(FetchDescriptor<MyMoney.Category>()).first(where: { $0.name == "카페·간식" }))

        // Upsert with normalization
        try TransactionPipelineService.upsertCategoryCache(merchant: "(주) 샘플로스터리  ", categoryId: food.id, in: context)
        try context.save()

        let normalized = MerchantCategoryCache.normalize("(주) 샘플로스터리  ")
        XCTAssertEqual(normalized, "샘플로스터리")

        let fetchedInitial = try context.fetch(FetchDescriptor<MerchantCategoryCache>())
        XCTAssertEqual(fetchedInitial.count, 1)
        XCTAssertEqual(fetchedInitial.first?.categoryId, food.id)

        // Override existing learned merchant to cafe
        try TransactionPipelineService.upsertCategoryCache(merchant: "샘플로스터리", categoryId: cafe.id, in: context)
        try context.save()

        let fetchedUpdated = try context.fetch(FetchDescriptor<MerchantCategoryCache>())
        XCTAssertEqual(fetchedUpdated.count, 1)
        XCTAssertEqual(fetchedUpdated.first?.categoryId, cafe.id)

        // Incoming notification must inherit learned category (cafe) even if AI suggests something else
        let mockAI = MockAIParser()
        mockAI.parseResult = .success(
            ParsedNotification(
                merchant: "샘플로스터리",
                amount: 5_500,
                type: .expense,
                categoryName: "쇼핑",
                accountHint: nil,
                isValidTransaction: true
            )
        )
        _ = await TransactionPipelineService.processNotification(
            title: "승인 알림",
            subtitle: nil,
            body: "5,500원 일시불 승인 샘플로스터리",
            accountName: nil,
            in: context,
            aiParser: mockAI
        )
        let savedTx = try XCTUnwrap(context.fetch(FetchDescriptor<Transaction>()).first(where: { $0.merchant == "샘플로스터리" }))
        XCTAssertEqual(savedTx.category?.id, cafe.id)

        // Delete learned merchant
        if let entry = fetchedUpdated.first {
            context.delete(entry)
            try context.save()
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<MerchantCategoryCache>()), 0)
    }
}

final class DutchPayAndBackupV3Tests: XCTestCase {
    func testDutchPayCalculatorHalfUpRoundingAndThreeDecimalFormat() {
        let split3 = DutchPayCalculator.split(originalAmount: 10_000, divisor: 3)
        XCTAssertEqual(split3.roundedShare, 3_333)
        XCTAssertEqual(split3.exactFormatted, "3,333.333원")

        let split2Odd = DutchPayCalculator.split(originalAmount: 1_001, divisor: 2)
        XCTAssertEqual(split2Odd.roundedShare, 501)
        XCTAssertEqual(split2Odd.exactFormatted, "500.500원")

        let split2Even = DutchPayCalculator.split(originalAmount: 10_000, divisor: 2)
        XCTAssertEqual(split2Even.roundedShare, 5_000)
        XCTAssertEqual(split2Even.exactFormatted, "5,000.000원")
    }

    @MainActor
    func testTransactionDutchPayApplyRestoreAndV2ToV3BackupCompatibility() throws {
        let tx = Transaction(amount: 10_000, type: .expense, merchant: "샘플회식", source: .manual)
        XCTAssertFalse(tx.isDutchPayApplied)

        tx.applyDutchPay(divisor: 3)
        XCTAssertTrue(tx.isDutchPayApplied)
        XCTAssertEqual(tx.amount, 3_333)
        XCTAssertEqual(tx.originalAmount, 10_000)
        XCTAssertEqual(tx.splitCount, 3)

        tx.applyDutchPay(customShare: 4_200)
        XCTAssertTrue(tx.isDutchPayApplied)
        XCTAssertEqual(tx.amount, 4_200)
        XCTAssertEqual(tx.originalAmount, 10_000)
        XCTAssertNil(tx.splitCount)

        tx.clearDutchPay()
        XCTAssertFalse(tx.isDutchPayApplied)
        XCTAssertEqual(tx.amount, 10_000)
        XCTAssertNil(tx.originalAmount)
        XCTAssertNil(tx.splitCount)

        // V3 backup round-trip with Dutch Pay fields + MerchantCategoryCache
        let sourceContainer = try AppModelContainer.makeInMemoryContainer()
        let sourceContext = ModelContext(sourceContainer)
        try DefaultDataSeeder.seedIfNeeded(in: sourceContext)
        let cat = try XCTUnwrap(sourceContext.fetch(FetchDescriptor<MyMoney.Category>()).first)

        let splitTx = Transaction(
            amount: 3_333,
            type: .expense,
            merchant: "샘플모임",
            source: .manual,
            category: cat,
            originalAmount: 10_000,
            splitCount: 3
        )
        sourceContext.insert(splitTx)
        try TransactionPipelineService.upsertCategoryCache(merchant: "샘플모임", categoryId: cat.id, in: sourceContext)
        try sourceContext.save()

        let exportedV3 = try BackupCodec.exportBackup(from: sourceContext)
        let targetContainer = try AppModelContainer.makeInMemoryContainer()
        let targetContext = ModelContext(targetContainer)
        _ = try BackupCodec.restoreBackup(from: exportedV3, into: targetContext)

        let restoredTx = try XCTUnwrap(targetContext.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(restoredTx.amount, 3_333)
        XCTAssertEqual(restoredTx.originalAmount, 10_000)
        XCTAssertEqual(restoredTx.splitCount, 3)
        XCTAssertTrue(restoredTx.isDutchPayApplied)
        XCTAssertEqual(try targetContext.fetchCount(FetchDescriptor<MerchantCategoryCache>()), 1)

        // Legacy V2 JSON without originalAmount / splitCount must decode cleanly
        let legacyV2JSON = """
        {
          "schemaVersion": 2,
          "exportedAt": "2026-12-28T00:00:00Z",
          "accounts": [],
          "categories": [],
          "transactions": [
            {
              "id": "\(UUID().uuidString)",
              "date": "2026-12-20T12:00:00Z",
              "amount": 9500,
              "type": "expense",
              "merchant": "샘플V2",
              "memo": null,
              "source": "manual",
              "accountId": null,
              "categoryId": null,
              "isMerged": false,
              "mergedRawSourcesJSON": null
            }
          ],
          "merchantCategoryCaches": [],
          "shortcutDebugLogs": [],
          "budgets": [],
          "goals": [],
          "recurringRules": []
        }
        """
        let v2Decoded = try BackupCodec.decode(Data(legacyV2JSON.utf8))
        XCTAssertEqual(v2Decoded.transactions.first?.amount, 9_500)
        XCTAssertNil(v2Decoded.transactions.first?.originalAmount)
        XCTAssertNil(v2Decoded.transactions.first?.splitCount)
    }
}

final class UnifiedNotificationShortcutTests: XCTestCase {
    func testMessageSplitterHandlesTitleSubtitleBodySlashAndNewlineFormats() {
        // 1. Standard Shortcuts `[제목] / [부제] / [본문]` with empty subtitle (two spaces between slashes)
        let patternAEmptySubtitle = NotificationMessageSplitter.split(
            "1,100원 결제 /  / 테스트카드 | 샘플상점(일시불)"
        )
        XCTAssertEqual(patternAEmptySubtitle.title, "1,100원 결제")
        XCTAssertNil(patternAEmptySubtitle.subtitle)
        XCTAssertEqual(patternAEmptySubtitle.body, "테스트카드 | 샘플상점(일시불)")

        // 2. Single space between slashes + `" / "` inside merchant name in body
        let singleSpaceEmptySubtitle = NotificationMessageSplitter.split(
            "1,100원 결제 / / 테스트카드 | 샘플카페 / 본점(일시불)"
        )
        XCTAssertEqual(singleSpaceEmptySubtitle.title, "1,100원 결제")
        XCTAssertNil(singleSpaceEmptySubtitle.subtitle)
        XCTAssertEqual(singleSpaceEmptySubtitle.body, "테스트카드 | 샘플카페 / 본점(일시불)")

        // 3. Non-empty subtitle + `" / "` inside body
        let withSubtitle = NotificationMessageSplitter.split(
            "25원 캐시백 / 카드알림 / 8,500원 결제 | 샘플교통 / 터미널(모바일결제) 잔액 100,000원(테스트체크카드)"
        )
        XCTAssertEqual(withSubtitle.title, "25원 캐시백")
        XCTAssertEqual(withSubtitle.subtitle, "카드알림")
        XCTAssertEqual(
            withSubtitle.body,
            "8,500원 결제 | 샘플교통 / 터미널(모바일결제) 잔액 100,000원(테스트체크카드)"
        )

        // 4. Two-part `[제목] / [본문]`
        let twoPart = NotificationMessageSplitter.split(
            "1,100원 결제 / 테스트카드 | 샘플상점(일시불)"
        )
        XCTAssertEqual(twoPart.title, "1,100원 결제")
        XCTAssertNil(twoPart.subtitle)
        XCTAssertEqual(twoPart.body, "테스트카드 | 샘플상점(일시불)")

        // 5. Body-only message whose merchant contains `" / "` after `"|"` must not be split
        let bodyOnlyWithSlash = NotificationMessageSplitter.split(
            "8,500원 결제 | 샘플카페 / 강남점 잔액 100,000원(테스트체크카드)"
        )
        XCTAssertEqual(bodyOnlyWithSlash.title, "")
        XCTAssertNil(bodyOnlyWithSlash.subtitle)
        XCTAssertEqual(bodyOnlyWithSlash.body, "8,500원 결제 | 샘플카페 / 강남점 잔액 100,000원(테스트체크카드)")

        // 6. Newline-separated `[제목]\n[본문]`
        let newlineSplit = NotificationMessageSplitter.split(
            "1,100원 결제\n테스트카드 | 샘플상점(일시불)"
        )
        XCTAssertEqual(newlineSplit.title, "1,100원 결제")
        XCTAssertNil(newlineSplit.subtitle)
        XCTAssertEqual(newlineSplit.body, "테스트카드 | 샘플상점(일시불)")
    }

    func testNoiseFilterRejectsLotteryAlertsAndFastPathNormalizesMultilinePatternB() {
        XCTAssertFalse(
            NotificationNoiseFilter.evaluate(
                title: "소비 복권",
                subtitle: nil,
                body: "소비 복권 1장 받았어요. 바로 긁어보세요."
            ).isAccepted
        )
        XCTAssertFalse(
            NotificationNoiseFilter.evaluate(
                title: "소비 복권",
                subtitle: nil,
                body: "소비 복권 1,000원 받았어요"
            ).isAccepted
        )

        let multiline = TossNotificationFastPathParser.parse(
            title: "25원 캐시백",
            subtitle: nil,
            body: "8,500원 결제 | 샘플교통(모바일\n결제) 잔액 100,000원(테스트은행\n체크카드)"
        )
        XCTAssertEqual(multiline?.pattern, .patternB)
        XCTAssertEqual(multiline?.amount, 8_500)
        XCTAssertEqual(multiline?.type, .expense)
        XCTAssertEqual(multiline?.merchant, "샘플교통(모바일 결제)")
        XCTAssertEqual(multiline?.accountHint, "테스트은행 체크카드")
        XCTAssertEqual(multiline?.cashbackAmount, 25)
    }

    @MainActor
    func testProcessMessageHandlesPatternAPatternBCashbackNoiseAndAccountPickerOverride() async throws {
        let container = try AppModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try DefaultDataSeeder.seedIfNeeded(in: context)

        let checkCard = Account(name: "테스트은행체크카드", type: .debit, isDefaultApplePay: false)
        let pickedCard = Account(name: "지정카드", type: .credit, isDefaultApplePay: false)
        context.insert(checkCard)
        context.insert(pickedCard)
        try context.save()

        let mockAI = MockAIParser()
        mockAI.classifyResult = .success("교통")

        // 1. Unified message Type 2 (cashback + payment + balance + space-different card name)
        let cashbackResult = await TransactionPipelineService.processMessage(
            message: "25원 캐시백 /  / 8,500원 결제 | 샘플교통(모바일결제) 잔액 100,000원(테스트은행 체크카드)",
            receivedAt: Date(timeIntervalSince1970: 1_798_400_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(cashbackResult, .saved(merchant: "샘플교통(모바일결제)", amount: 8_500, type: .expense))
        XCTAssertEqual(mockAI.parseCallCount, 0)

        let allTxsAfterCashback = try context.fetch(FetchDescriptor<Transaction>())
        let expenseTx = try XCTUnwrap(allTxsAfterCashback.first(where: { $0.type == .expense }))
        let cashbackTx = try XCTUnwrap(allTxsAfterCashback.first(where: { $0.type == .income }))
        XCTAssertEqual(expenseTx.amount, 8_500)
        XCTAssertEqual(expenseTx.account?.id, checkCard.id, "Whitespace-insensitive card name should match account")
        XCTAssertEqual(cashbackTx.amount, 25)
        XCTAssertEqual(cashbackTx.account?.id, checkCard.id)
        XCTAssertEqual(cashbackTx.category?.name, "환급·캐시백")

        // 2. Unified message Type 1 with explicit Shortcuts `계좌` picker accountId override
        mockAI.classifyResult = .success("식비")
        let patternAResult = await TransactionPipelineService.processMessage(
            message: "1,100원 결제 /  / 테스트카드 | 샘플식당(일시불)",
            accountId: pickedCard.id,
            accountName: pickedCard.name,
            receivedAt: Date(timeIntervalSince1970: 1_798_401_000),
            in: context,
            aiParser: mockAI
        )
        XCTAssertEqual(patternAResult, .saved(merchant: "샘플식당", amount: 1_100, type: .expense))
        let patternATx = try XCTUnwrap(
            context.fetch(FetchDescriptor<Transaction>()).first(where: { $0.merchant == "샘플식당" })
        )
        XCTAssertEqual(patternATx.account?.id, pickedCard.id, "Explicit account picker selection must take priority")

        // 3. Unified noise message filtered at Stage 1 with zero AI calls
        let noiseResult = await TransactionPipelineService.processMessage(
            message: "소비 복권 /  / 소비 복권 1장 받았어요. 바로 긁어보세요.",
            receivedAt: Date(timeIntervalSince1970: 1_798_402_000),
            in: context,
            aiParser: mockAI
        )
        guard case .filtered = noiseResult else {
            return XCTFail("Expected lottery noise message to be filtered")
        }
        XCTAssertEqual(mockAI.parseCallCount, 0)
    }
}

