import SwiftData
import SwiftUI
import UIKit

struct ShortcutDebugLogsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ShortcutDebugLog.timestamp, order: .reverse) private var logs: [ShortcutDebugLog]

    @State private var selectedStatus: ShortcutLogStatus?
    @State private var expandedLogIds: Set<UUID> = []
    @State private var isConfirmingClear = false
    @State private var copiedLogId: UUID?

    private var filteredLogs: [ShortcutDebugLog] {
        let capped = Array(logs.prefix(ShortcutLogStore.maxLogCount))
        guard let selectedStatus else { return capped }
        return capped.filter { $0.status == selectedStatus }
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            VStack(spacing: 12) {
                statusFilterBar

                if filteredLogs.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "terminal")
                            .font(.title2)
                            .foregroundStyle(AppTheme.tertiaryText)
                        Text("기록된 단축어 로그가 없습니다")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text("최근 50건의 Apple Pay 및 알림 단축어 실행 내역이 여기에 표시됩니다.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.tertiaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    Spacer()
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredLogs) { log in
                                logCard(log)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 108)
                    }
                }
            }
            .padding(.top, 8)
        }
        .navigationTitle("단축어 디버그 로그")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !logs.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("전체 삭제") {
                        isConfirmingClear = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.dangerAccent)
                }
            }
        }
        .confirmationDialog(
            "저장된 단축어 디버그 로그를 모두 삭제할까요?",
            isPresented: $isConfirmingClear,
            titleVisibility: .visible
        ) {
            Button("전체 삭제", role: .destructive) {
                for log in logs {
                    modelContext.delete(log)
                }
                try? modelContext.save()
            }
            Button("취소", role: .cancel) {}
        }
    }

    private var statusFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "전체", isSelected: selectedStatus == nil) {
                    selectedStatus = nil
                }
                ForEach(ShortcutLogStatus.allCases) { status in
                    filterChip(title: status.displayName, isSelected: selectedStatus == status) {
                        selectedStatus = status
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? Color.black : AppTheme.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.white : AppTheme.surface)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isSelected ? Color.clear : AppTheme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func logCard(_ log: ShortcutDebugLog) -> some View {
        let isExpanded = expandedLogIds.contains(log.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(log.source.displayName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(AppTheme.surfaceElevated))

                Text(log.status.displayName)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(statusColor(for: log.status))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(statusColor(for: log.status).opacity(0.16)))

                Spacer()

                Text(timestampString(log.timestamp))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AppTheme.tertiaryText)
            }

            Text(log.reason)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.primaryText)

            VStack(alignment: .leading, spacing: 6) {
                Text(log.rawInput)
                    .font(.caption2.monospaced())
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(isExpanded ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.45))
                    )

                HStack {
                    Button(isExpanded ? "접기" : "원문 펼치기") {
                        withAnimation(.snappy(duration: 0.18)) {
                            if isExpanded {
                                expandedLogIds.remove(log.id)
                            } else {
                                expandedLogIds.insert(log.id)
                            }
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.secondaryText)
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        UIPasteboard.general.string = log.rawInput
                        copiedLogId = log.id
                    } label: {
                        Label(
                            copiedLogId == log.id ? "복사됨" : "원문 복사",
                            systemImage: copiedLogId == log.id ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(copiedLogId == log.id ? AppTheme.incomeAccent : AppTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .darkCardStyle(cornerRadius: 16)
    }

    private func statusColor(for status: ShortcutLogStatus) -> Color {
        switch status {
        case .saved: return AppTheme.incomeAccent
        case .merged: return AppTheme.warningAccent
        case .filtered: return AppTheme.transferAccent
        case .failed: return AppTheme.dangerAccent
        }
    }

    private func timestampString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "MM/dd HH:mm:ss"
        return formatter.string(from: date)
    }
}
