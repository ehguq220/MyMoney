import Foundation
import FoundationModels

@Generable
struct ParsedNotification: Sendable, Equatable {
    @Guide(description: "가맹점명 또는 거래 상대방 이름. 거래가 아니면 빈 문자열.")
    var merchant: String

    @Guide(description: "쉼표와 통화 기호를 제거한 원(KRW) 단위의 양의 정수 금액 (예: 12,500원 -> 12500). 비거래 알림이면 0.")
    var amount: Int

    @Guide(description: "거래 유형: 결제/승인/출금은 expense, 입금/급여는 income, 이체/송금은 transfer, 결제취소/승인취소/취소/환불은 refund.")
    var type: TransactionType

    @Guide(description: "제공된 사용자 카테고리 목록 중 가장 알맞은 이름 하나를 정확히 선택. 불확실하면 '미분류'.")
    var categoryName: String

    @Guide(description: "알림에 카드명·은행명·계좌명 힌트가 있으면 추출, 없으면 nil.")
    var accountHint: String?

    @Guide(description: "금액과 함께 승인/결제/일시불/할부/출금/입금/이체/송금/취소/환불이 포함된 금융 거래 알림이면 true. 광고·쿠폰·이벤트·인증번호·OTP·로그인·배송·단순 안내이면 false.")
    var isValidTransaction: Bool
}

@Generable
struct CategoryClassification: Sendable, Equatable {
    @Guide(description: "제공된 카테고리 목록 중 가장 알맞은 이름 하나를 정확히 선택. 불확실하면 '미분류'.")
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
        당신은 한국어/영어 금융 결제 및 입출금 알림을 가계부 데이터로 구조화하는 파서입니다.

        규칙:
        1. 금액과 함께 결제, 승인, 일시불, 할부, 사용, 출금, 입금, 이체, 송금, 결제취소, 승인취소, 취소, 환불 표현이 있으면 반드시 isValidTransaction = true로 판단합니다. (가맹점이나 카드명이 예시/테스트 이름이어도 형식이 결제 알림이면 true)
        2. 광고, 쿠폰, 이벤트, 인증번호, OTP, 로그인 알림, 배송 안내, 단순 잔액 안내만 isValidTransaction = false로 판단합니다.
        3. 결제취소, 승인취소, 취소, 환불은 반드시 type = refund로 분류합니다 (expense 아님).
        4. amount는 쉼표(,)와 '원'을 제거한 양의 정수입니다 (예: 12,500원 -> 12500).
        5. categoryName은 [사용자 카테고리 목록]에 있는 이름 중 하나를 정확히 고르고, 애매하면 '미분류'를 선택합니다.

        예시:
        - 입력: 제목=카드A, 내용=12,500원 일시불 승인 카페B
          결과: merchant="카페B", amount=12500, type=expense, categoryName="카페·간식", accountHint="카드A", isValidTransaction=true
        - 입력: 제목=카드A, 내용=12,500원 결제취소 온라인몰C
          결과: merchant="온라인몰C", amount=12500, type=refund, categoryName="쇼핑", accountHint="카드A", isValidTransaction=true
        - 입력: 제목=안내, 내용=[광고] 5,000원 할인 쿠폰 증정
          결과: merchant="", amount=0, type=expense, categoryName="미분류", accountHint=nil, isValidTransaction=false
        """

        let categoriesList = categoryNames.isEmpty ? "미분류" : categoryNames.joined(separator: ", ")
        let accountsList = accountNames.isEmpty ? "(없음)" : accountNames.joined(separator: ", ")
        let trimmedSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var notificationLines = ["제목: \(title)"]
        if !trimmedSubtitle.isEmpty {
            notificationLines.append("부제목: \(trimmedSubtitle)")
        }
        notificationLines.append("내용: \(body)")

        let prompt = """
        [사용자 카테고리 목록]
        \(categoriesList)

        [사용자 계좌/카드 목록]
        \(accountsList)

        [알림 정보]
        \(notificationLines.joined(separator: "\n"))
        """

        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: 0.0)
        let response = try await session.respond(
            to: prompt,
            generating: ParsedNotification.self,
            options: options
        )
        return response.content
    }

    func classifyCategory(
        merchant: String,
        categoryNames: [String]
    ) async throws -> String {
        try ensureModelAvailable()

        let instructions = """
        가맹점 이름을 보고 제공된 카테고리 목록 중 가장 알맞은 카테고리 이름 하나를 정확히 선택하세요.
        목록에 없거나 불확실하면 '미분류'를 반환하세요.
        """

        let categoriesList = categoryNames.isEmpty ? "미분류" : categoryNames.joined(separator: ", ")
        let prompt = """
        카테고리 목록: \(categoriesList)
        가맹점명: \(merchant)
        """

        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: 0.0)
        let response = try await session.respond(
            to: prompt,
            generating: CategoryClassification.self,
            options: options
        )
        return response.content.categoryName
    }
}
