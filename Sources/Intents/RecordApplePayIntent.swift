import AppIntents
import Foundation

struct RecordApplePayIntent: AppIntent {
    static let title: LocalizedStringResource = "Apple Pay 결제 기록"
    static let description = IntentDescription(
        "Apple Pay 거래 내역을 기본 결제수단으로 MyMoney에 백그라운드 기록합니다."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "가맹점")
    var merchant: String

    @Parameter(title: "금액")
    var amount: Double

    @Parameter(title: "통화 코드")
    var currencyCode: String?

    @Parameter(title: "결제 일시")
    var date: Date?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let outcome = await TransactionPipelineService.handleApplePayIntent(
            merchant: merchant,
            amount: amount,
            currencyCode: currencyCode,
            date: date
        )
        return .result(value: outcome.summaryMessage)
    }
}
