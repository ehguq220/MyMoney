import Foundation
import FoundationModels

@Generable
struct ParsedNotification: Sendable, Equatable {
    @Guide(description: "True only if the notification describes a completed financial transaction (expense, income, transfer, or refund). False for ads, OTPs, login alerts, delivery updates, or non-transactional messages.")
    var isValidTransaction: Bool

    @Guide(description: "Transaction type: expense for payments or withdrawals, income for deposits or salary, transfer for account transfers, refund for cancelled or refunded payments (결제취소, 승인취소, 취소, 환불).")
    var type: TransactionType

    @Guide(description: "Positive integer amount in KRW without commas or currency symbols. Set to 0 if not a valid transaction.")
    var amount: Int

    @Guide(description: "Concise merchant name or transaction counterparty extracted from the notification.")
    var merchant: String

    @Guide(description: "Exact category name selected from the user's provided category list. Use '미분류' when uncertain.")
    var categoryName: String

    @Guide(description: "Optional card, bank, or account name hint mentioned in the notification, or nil if none.")
    var accountHint: String?
}

@Generable
struct CategoryClassification: Sendable, Equatable {
    @Guide(description: "Exact category name selected from the user's provided category list. Use '미분류' if uncertain.")
    var categoryName: String
}

enum AIParserError: LocalizedError, Sendable {
    case modelUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let detail):
            return "온디바이스 Apple Intelligence 모델을 사용할 수 없습니다 (\(detail))."
        }
    }
}

protocol AIParserProtocol: Sendable {
    func parseNotification(
        title: String,
        subtitle: String?,
        body: String,
        categoryNames: [String],
        accountNames: [String]
    ) async throws -> ParsedNotification

    func classifyCategory(
        merchant: String,
        categoryNames: [String]
    ) async throws -> String
}

struct AppleFoundationModelParser: AIParserProtocol, Sendable {
    init() {}

    private func ensureModelAvailable() throws {
        switch SystemLanguageModel.default.availability {
        case .available:
            return
        case .unavailable(let reason):
            throw AIParserError.modelUnavailable(String(describing: reason))
        @unknown default:
            throw AIParserError.modelUnavailable("unknown")
        }
    }

    func parseNotification(
        title: String,
        subtitle: String?,
        body: String,
        categoryNames: [String],
        accountNames: [String]
    ) async throws -> ParsedNotification {
        try ensureModelAvailable()

        let instructions = """
        You parse Korean and English financial push/SMS notifications into structured personal finance records.
        Rules:
        1. Set isValidTransaction = false for advertisements, promotions, OTP/verification codes, login alerts, delivery updates, or balance-only messages.
        2. Distinguish refunds explicitly: if the text mentions 결제취소, 승인취소, 취소, or 환불, set type = refund (NOT expense).
        3. Return amount as a positive integer in KRW (strip commas and symbols).
        4. Extract a clean merchant or counterparty name.
        5. Pick categoryName strictly from the provided category list. If uncertain, return '미분류'.
        6. Extract accountHint only if a card/bank/account label appears in the text; otherwise return nil.
        """

        let categoriesList = categoryNames.isEmpty ? "미분류" : categoryNames.joined(separator: ", ")
        let accountsList = accountNames.isEmpty ? "(없음)" : accountNames.joined(separator: ", ")
        let subtitleLine = subtitle.flatMap { $0.isEmpty ? nil : $0 } ?? "(없음)"

        let prompt = """
        [사용자 카테고리 목록]
        \(categoriesList)

        [사용자 계좌/카드 목록]
        \(accountsList)

        [알림 정보]
        제목: \(title)
        부제목: \(subtitleLine)
        내용: \(body)
        """

        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: prompt, generating: ParsedNotification.self)
        return response.content
    }

    func classifyCategory(
        merchant: String,
        categoryNames: [String]
    ) async throws -> String {
        try ensureModelAvailable()

        let instructions = """
        You classify a merchant name into one of the user's expense categories.
        Choose strictly one exact category name from the provided list. If uncertain, return '미분류'.
        """

        let categoriesList = categoryNames.isEmpty ? "미분류" : categoryNames.joined(separator: ", ")
        let prompt = """
        카테고리 목록: \(categoriesList)
        가맹점명: \(merchant)
        """

        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: prompt, generating: CategoryClassification.self)
        return response.content.categoryName
    }
}
