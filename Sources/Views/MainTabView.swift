import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case more

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "홈"
        case .more: return "더보기"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .more: return "ellipsis.circle.fill"
        }
    }
}

struct MainTabView: View {
    @State private var selectedTab: AppTab = .home
    @State private var isShowingAddSheet = false

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.background.ignoresSafeArea()

            Group {
                switch selectedTab {
                case .home:
                    HomeView(onRequestAddTransaction: { isShowingAddSheet = true })
                case .more:
                    MoreView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            floatingBottomBar
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
        .sheet(isPresented: $isShowingAddSheet) {
            TransactionEditorSheet(mode: .create)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var floatingBottomBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(AppTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 15, weight: .semibold))
                            Text(tab.title)
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? Color.black : AppTheme.secondaryText)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.white)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)
            .background(
                Capsule()
                    .fill(AppTheme.surfaceElevated.opacity(0.95))
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.55), radius: 16, y: 8)

            Button {
                isShowingAddSheet = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.black)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Color.white))
                    .shadow(color: Color.black.opacity(0.55), radius: 14, y: 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("거래 직접 추가")
        }
    }
}
