import Foundation

enum TossFastPathPattern: String, Sendable, Equatable {
    case patternA = "패턴A"
    case patternB = "패턴B"
}

struct TossFastPathResult: Sendable, Equatable {
    let pattern: TossFastPathPattern
    let amount: Int
    let type: TransactionType
    let merchant: String
    let accountHint: String?
    let cashbackNote: String?
    let cashbackAmount: Int?

    init(
        pattern: TossFastPathPattern,
        amount: Int,
        type: TransactionType,
        merchant: String,
        accountHint: String?,
        cashbackNote: String?,
        cashbackAmount: Int? = nil
    ) {
        self.pattern = pattern
        self.amount = amount
        self.type = type
        self.merchant = merchant
        self.accountHint = accountHint
        self.cashbackNote = cashbackNote
        self.cashbackAmount = cashbackAmount
    }
}

enum TossNotificationFastPathParser {
    /// Deterministic fast-path for pipe-delimited Toss card notifications (Pattern A & Pattern B).
    /// Strictly extracts amounts immediately preceding `원\s*결제` or `원\s*취소` and never confuses
    /// cashback (`<N>캐시백`) or remaining balance (`잔액 <N>원`) numbers with the payment amount.
    static func parse(title: String, subtitle: String?, body: String) -> TossFastPathResult? {
        let trimmedTitle = collapseWhitespace(title)
        let trimmedBody = collapseWhitespace(body)
        _ = subtitle

        guard let pipeIndex = trimmedBody.firstIndex(of: "|") else {
            return nil
        }

        let leftPart = trimmedBody[..<pipeIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        let rightPart = trimmedBody[trimmedBody.index(after: pipeIndex)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !leftPart.isEmpty, !rightPart.isEmpty else {
            return nil
        }

        let cashbackNote: String? = trimmedTitle.contains("캐시백") ? trimmedTitle : nil
        let extractedCashback = extractCashbackAmount(from: trimmedTitle) ?? extractCashbackAmount(from: leftPart)

        // Pattern B: Body has `<amount>원\s*결제 | <MerchantName> 잔액 ... (<CardName>)`
        if let payment = extractStrictPaymentAmount(from: leftPart) {
            let (bodyWithoutTrailingParen, trailingParenContent) = extractTrailingParentheses(from: rightPart)

            let accountHint: String?
            if let paren = trailingParenContent, !isInstallmentKeyword(paren) {
                accountHint = paren
            } else {
                accountHint = nil
            }

            let rawMerchant: String
            if let balanceRange = bodyWithoutTrailingParen.range(of: "잔액") {
                rawMerchant = String(bodyWithoutTrailingParen[..<balanceRange.lowerBound])
            } else {
                rawMerchant = bodyWithoutTrailingParen
            }

            let merchant = cleanMerchantName(rawMerchant)
            guard !merchant.isEmpty else { return nil }

            return TossFastPathResult(
                pattern: .patternB,
                amount: payment.amount,
                type: payment.type,
                merchant: merchant,
                accountHint: accountHint,
                cashbackNote: cashbackNote,
                cashbackAmount: payment.type == .expense ? extractedCashback : nil
            )
        }

        // Pattern A: Title has `<amount>원 결제`, Body has `<CardName> | <MerchantName>(<InstallmentInfo>)`
        if let payment = extractStrictPaymentAmount(from: trimmedTitle) {
            let accountHint = isInstallmentKeyword(leftPart) ? nil : leftPart
            let merchant = cleanMerchantName(rightPart)
            guard !merchant.isEmpty else { return nil }

            return TossFastPathResult(
                pattern: .patternA,
                amount: payment.amount,
                type: payment.type,
                merchant: merchant,
                accountHint: accountHint,
                cashbackNote: cashbackNote,
                cashbackAmount: payment.type == .expense ? extractedCashback : nil
            )
        }

        return nil
    }

    /// Extracts the integer amount strictly preceding `원\s*결제` or `원\s*취소` (or `원\s*결제\s*취소`).
    private static func extractStrictPaymentAmount(from text: String) -> (amount: Int, type: TransactionType)? {
        let pattern = #"(\d{1,3}(?:,\d{3})+|\d+)\s*원\s*(결제\s*취소|취소|결제)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, options: [], range: fullRange),
              match.numberOfRanges >= 3
        else {
            return nil
        }

        let numberString = nsText.substring(with: match.range(at: 1))
            .replacingOccurrences(of: ",", with: "")
        let keywordString = nsText.substring(with: match.range(at: 2))

        guard let amount = Int(numberString), amount > 0 else {
            return nil
        }

        let type: TransactionType = keywordString.contains("취소") ? .refund : .expense
        return (amount, type)
    }

    /// Extracts integer cashback amount strictly preceding `원?\s*캐시백` (e.g., `123캐시백`, `123원 캐시백`, `+123원 캐시백`).
    private static func extractCashbackAmount(from text: String) -> Int? {
        let pattern = #"(\d{1,3}(?:,\d{3})+|\d+)\s*원?\s*캐시백"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, options: [], range: fullRange),
              match.numberOfRanges >= 2
        else {
            return nil
        }

        let numberString = nsText.substring(with: match.range(at: 1))
            .replacingOccurrences(of: ",", with: "")
        guard let amount = Int(numberString), amount > 0 else {
            return nil
        }
        return amount
    }

    private static func extractTrailingParentheses(from text: String) -> (remaining: String, content: String?) {
        let pattern = #"\s*\(([^()]+)\)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return (text, nil)
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, options: [], range: fullRange),
              match.numberOfRanges >= 2
        else {
            return (text, nil)
        }

        let content = nsText.substring(with: match.range(at: 1))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let remaining = nsText.substring(to: match.range.location)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (remaining, content.isEmpty ? nil : content)
    }

    private static func isInstallmentKeyword(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("일시불") {
            return true
        }
        return trimmed.range(of: #"\d+\s*개월"#, options: .regularExpression) != nil || trimmed.contains("개월")
    }

    private static func cleanMerchantName(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let installmentSuffixPattern = #"\s*\((?:일시불|\d+\s*개월)\)\s*$"#
        while let range = cleaned.range(of: installmentSuffixPattern, options: .regularExpression) {
            cleaned.removeSubrange(range)
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "·- ").union(.whitespacesAndNewlines))
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
