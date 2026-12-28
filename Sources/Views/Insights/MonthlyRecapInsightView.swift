import SwiftData
import SwiftUI
import UIKit

struct MonthlyRecapInsightView: View {
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]

    @State private var displayedMonth: Date = .now
    @State private var renderedShareImage: UIImage?

    private var recap: MonthlyRecapSummary {
        InsightsAnalytics.monthlyRecap(
            transactions: InsightsAnalytics.snapshot(transactions),
            targetMonth: displayedMonth
        )
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    MonthSwitcherBar(displayedMonth: $displayedMonth) { _ in
                        renderShareCardImage()
                    }

                    MonthlyRecapCardView(recap: recap)

                    if let renderedShareImage {
                        ShareLink(
                            item: Image(uiImage: renderedShareImage),
                            preview: SharePreview(
                                "MyMoney \(recap.year)년 \(recap.month)월 결산",
                                image: Image(uiImage: renderedShareImage)
                            )
                        ) {
                            HStack(spacing: 8) {
                                Image(systemName: "square.and.arrow.up")
                                Text("결산 이미지 공유하기")
                                    .fontWeight(.semibold)
                            }
                            .font(.subheadline)
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(AppTheme.toggleLavender)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 108)
            }
        }
        .navigationTitle("월 결산")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            renderShareCardImage()
        }
        .onChange(of: recap) { _, _ in
            renderShareCardImage()
        }
    }

    @MainActor
    private func renderShareCardImage() {
        let exportView = MonthlyRecapCardView(recap: recap)
            .padding(20)
            .frame(width: 380)
            .background(Color.black)
            .preferredColorScheme(.dark)

        let renderer = ImageRenderer(content: exportView)
        renderer.scale = 3.0
        renderedShareImage = renderer.uiImage
    }
}

private struct MonthlyRecapCardView: View {
    let recap: MonthlyRecapSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MYMONEY MONTHLY RECAP")
                        .font(.system(size: 10, weight: .bold).monospaced())
                        .foregroundStyle(AppTheme.toggleLavender)
                    Text("\(recap.year)년 \(recap.month)월 결산")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(AppTheme.primaryText)
                }

                Spacer()

                Text("총 \(recap.transactionCount)건")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(AppTheme.surfaceElevated))
            }

            VStack(spacing: 10) {
                recapMetricRow(label: "총 수입", value: "+\(KRWFormatter.won(recap.totalIncome))", color: AppTheme.incomeAccent)
                recapMetricRow(label: "총 순지출", value: "-\(KRWFormatter.won(recap.netExpense))", color: AppTheme.primaryText)
                if recap.totalRefund > 0 {
                    recapMetricRow(label: "환불/취소 차감", value: "-\(KRWFormatter.won(recap.totalRefund))", color: AppTheme.refundAccent)
                }
                Divider().overlay(AppTheme.border)
                recapMetricRow(
                    label: "순저축",
                    value: recap.netSavings >= 0 ? "+\(KRWFormatter.won(recap.netSavings))" : KRWFormatter.won(recap.netSavings),
                    color: recap.netSavings >= 0 ? AppTheme.toggleLavender : AppTheme.dangerAccent,
                    isLarge: true
                )
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AppTheme.surfaceElevated)
            )

            VStack(alignment: .leading, spacing: 10) {
                Text("지출 TOP 3 카테고리")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.secondaryText)

                if recap.topCategories.isEmpty {
                    Text("이 달 지출 내역이 없습니다")
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryText)
                        .padding(.vertical, 6)
                } else {
                    ForEach(Array(recap.topCategories.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(AppTheme.toggleLavender)
                                .frame(width: 16)

                            Image(systemName: item.sfSymbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color(hex: item.colorHex))
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color(hex: item.colorHex).opacity(0.16)))

                            Text(item.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AppTheme.primaryText)

                            Text("\(item.sharePercentage)%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)

                            Spacer()

                            Text(KRWFormatter.won(item.netExpense))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                        }
                    }
                }
            }
        }
        .padding(20)
        .darkCardStyle(cornerRadius: 24)
    }

    private func recapMetricRow(label: String, value: String, color: Color, isLarge: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(isLarge ? .subheadline.weight(.semibold) : .caption)
                .foregroundStyle(isLarge ? AppTheme.primaryText : AppTheme.secondaryText)
            Spacer()
            Text(value)
                .font((isLarge ? Font.title3 : Font.subheadline).weight(.bold).monospacedDigit())
                .foregroundStyle(color)
        }
    }
}
