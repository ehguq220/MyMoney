import AppIntents
import Foundation

struct AutoParseNotificationIntent: AppIntent {
    static let title: LocalizedStringResource = "알림 자동 분석 기록"
    static let description = IntentDescription(
        "결제 및 입출금 알림의 제목·부제목·내용을 온디바이스 AI로 분석해 MyMoney에 백그라운드 기록합니다."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "제목")
    var title: String?

    @Parameter(title: "부제목")
    var subtitle: String?

    @Parameter(title: "내용")
    var body: String?

    @Parameter(title: "계좌")
    var account: AccountAppEntity?

    @Parameter(title: "계좌/카드 이름")
    var accountName: String?

    static var parameterSummary: some ParameterSummary {
        Summary("알림 자동 분석: \(\.$title) / \(\.$subtitle) / \(\.$body)") {
            \.$account
            \.$accountName
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let outcome = await TransactionPipelineService.handleNotificationIntent(
            title: title ?? "",
            subtitle: subtitle,
            body: body ?? "",
            accountId: account?.id,
            accountName: account?.name ?? accountName
        )
        return .result(value: outcome.summaryMessage)
    }
}
