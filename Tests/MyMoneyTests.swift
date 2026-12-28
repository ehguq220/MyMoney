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
                cashbackNote: "200원 캐시백"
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

        let refundPatternB = TossNotificationFastPathParser.parse(
            title: "",
            subtitle: nil,
            body: "6,000원 취소 | 샘플베이커리 잔액 91,000원 (테스트체크카드)"
        )
        XCTAssertEqual(refundPatternB?.type, .refund)
        XCTAssertEqual(refundPatternB?.amount, 6_000)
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
