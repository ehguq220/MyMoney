import AppIntents
import Foundation

struct AutoParseMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "메시지에서 AI 자동 입력"
    static let description = IntentDescription(
        "결제·입출금 알림(제목 / 부제 / 본문)이나 문자 메시지를 자동 분석해 MyMoney에 백그라운드 기록합니다."
    )
    static let supportedModes: IntentModes = .background

    @Parameter(
        title: "메시지",
        description: "알림의 제목 / 부제 / 본문 또는 문자 메시지 전체 텍스트"
    )
    var message: String?

    @Parameter(
        title: "계좌",
        description: "비워 두면 알림 내용의 카드·계좌 이름으로 자동 매칭합니다."
    )
    var account: AccountAppEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("메시지에서 AI 자동 입력: \(\.$message)") {
            \.$account
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let outcome = await TransactionPipelineService.handleMessageIntent(
            message: message ?? "",
            accountId: account?.id,
            accountName: account?.name
        )
        return .result(value: outcome.summaryMessage)
    }
}
