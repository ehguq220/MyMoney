import Foundation

enum NoiseFilterResult: Sendable, Equatable {
    case accepted
    case rejected(reason: String)

    var isAccepted: Bool {
        if case .accepted = self { return true }
        return false
    }
}

enum NotificationNoiseFilter {
    private static let authNoiseKeywords: [String] = [
        "인증번호",
        "otp",
        "보안코드",
        "본인확인",
        "2단계 인증",
    ]

    private static let generalNoiseKeywords: [String] = [
        "광고",
        "이벤트",
        "혜택",
        "로그인",
        "배송",
        "쿠폰",
        "프로모션",
        "당첨",
        "마케팅",
        "수신거부",
        "설문",
        "출고",
        "배달완료",
        "도착예정",
        "복권",
    ]

    private static let strongPaymentIndicators: [String] = [
        "결제",
        "승인",
        "출금",
        "입금",
        "취소",
        "환불",
        "이체",
        "송금",
        "자동이체",
        "일시불",
        "할부",
    ]

    private static let currencyAmountPatterns: [String] = [
        #"(?:\d{1,3}(?:,\d{3})+|\d+)\s*원"#,
        #"(?:KRW|USD|JPY|EUR|GBP)\s*\d[\d,]*(?:\.\d{1,2})?"#,
        #"\d[\d,]*(?:\.\d{1,2})?\s*(?:KRW|USD|JPY|EUR|GBP)"#,
        #"[₩$€£¥]\s*\d[\d,]*(?:\.\d{1,2})?"#,
    ]

    private static let verbAmountPatterns: [String] = [
        #"(?:결제|승인|출금|입금|취소|환불|이체|송금)[^\n]{0,20}?(?:\d{1,3}(?:,\d{3})+|\d{2,})"#,
        #"(?:\d{1,3}(?:,\d{3})+|\d{2,})[^\n]{0,12}?(?:결제|승인|출금|입금|취소|환불|이체|송금)"#,
    ]

    static func evaluate(title: String, subtitle: String?, body: String) -> NoiseFilterResult {
        let combined = [title, subtitle ?? "", body]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        guard !combined.isEmpty else {
            return .rejected(reason: "빈 알림 텍스트")
        }

        let lowered = combined.lowercased()
        let hasCurrencyAmount = matchesAny(patternList: currencyAmountPatterns, in: combined)
        let hasVerbAmount = matchesAny(patternList: verbAmountPatterns, in: combined)
        let hasStrongPaymentIndicator = strongPaymentIndicators.contains { lowered.contains($0) }

        // Always reject OTP / verification code alerts that lack an explicit currency amount.
        if let matchedAuth = authNoiseKeywords.first(where: { lowered.contains($0) }), !hasCurrencyAmount {
            return .rejected(reason: "인증/보안 노이즈 키워드(\(matchedAuth))")
        }

        // Reject marketing/delivery/login noise when there are no strong payment indicators.
        if let matchedNoise = generalNoiseKeywords.first(where: { lowered.contains($0) }),
           !hasStrongPaymentIndicator
        {
            return .rejected(reason: "노이즈 키워드(\(matchedNoise)) 및 결제 키워드 없음")
        }

        // Reject messages that lack any recognizable currency or payment-amount pattern.
        guard hasCurrencyAmount || hasVerbAmount else {
            return .rejected(reason: "금액/통화 패턴 없음")
        }

        return .accepted
    }

    private static func matchesAny(patternList: [String], in text: String) -> Bool {
        patternList.contains { pattern in
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}
