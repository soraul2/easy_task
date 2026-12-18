#if os(iOS)
import PlanBaseCore
import SwiftData
import SwiftUI
import UIKit

/// Shown after a task sheet closes, and for changes received without a sheet
/// (for example, a reminder restored on this device from another device).
struct ReminderStatusView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @State private var collapsed = false
    @State private var retrying = false
    @State private var retried: TaskNotificationReport?

    private var retryMessage: String? {
        guard let retried, retried == report else { return nil }
        return retried.isClear ? "알림 상태를 확인했습니다." : "아직 해결되지 않았습니다. 잠시 후 다시 시도해 주세요."
    }

    private var report: TaskNotificationReport { TaskNotificationScheduler.shared.report }

    var body: some View {
        Group {
            if TaskNotificationScheduler.shared.isCheckingSavedReminder {
                ProgressView("작업을 저장했습니다. 알림 예약 확인 중…")
                    .font(.footnote)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("reminder-verifying")
            } else if !report.isClear {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        collapsed.toggle()
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Label(collapsed ? "작업 알림 확인 필요" : report.notice, systemImage: "bell.badge")
                                .font(.subheadline.weight(.semibold))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                                .font(.caption)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reminder-notice")
                    .accessibilityHint(collapsed ? "안내 펼치기" : "안내 접기")

                    if !collapsed {
                        if let detail = report.detail {
                            Text(detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("reminder-notice-detail")
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack { actions }.fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading) { actions }
                        }
                        .font(.subheadline.weight(.semibold))
                        .controlSize(.regular)
                        if let retryMessage {
                            Text(retryMessage)
                                .font(.footnote)
                                .accessibilityIdentifier("reminder-retry-result")
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial)
            } else if let retryMessage {
                Label(retryMessage, systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.medium))
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
                    .accessibilityIdentifier("reminder-retry-result")
                    .task {
                        do { try await Swift.Task.sleep(for: .seconds(4)) } catch { return }
                        self.retried = nil
                    }
            }
        }
        .onChange(of: report) {
            collapsed = false
            if retried != report { retried = nil }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if report.issues.values.contains(.denied),
           let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            Button("알림 설정 열기") { openURL(url) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("reminder-settings")
        }
        Button(retrying ? "확인 중…" : report.retryTitle) {
            retrying = true
            retried = nil
            Swift.Task { @MainActor in
                let latest = await TaskNotificationScheduler.shared.retry(context: modelContext)
                retried = latest
                retrying = false
            }
        }
        .disabled(retrying)
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("reminder-retry")
    }
}

private extension TaskNotificationReport {
    var previousCount: Int {
        issues.values.count { if case .previousRemains = $0 { true } else { false } }
    }

    var notice: String {
        if readFailed { return "작업은 저장됐지만 알림 상태를 확인하지 못했습니다." }
        if issues.values.contains(.denied) { return "작업은 저장됐지만 이 기기의 알림 권한이 꺼져 있습니다." }
        if issues.values.contains(.permissionRequired) { return "저장된 작업의 알림을 받으려면 권한이 필요합니다." }
        if issues.count > 1 { return "작업은 저장됐지만 알림 \(issues.count)건을 적용하지 못했습니다." }
        if previousCount > 0 { return "작업은 저장됐지만 알림을 변경하지 못했습니다." }
        return "작업은 저장됐지만 알림을 예약하지 못했습니다."
    }

    var detail: String? {
        if issues.values.contains(.denied) { return "설정 > 앱 > PlanBase > 알림에서 허용한 뒤 다시 시도해 주세요." }
        if issues.count == 1, case let .previousRemains(date) = issues.values.first {
            if let date {
                return "이전 알림이 남아 있어 \(date.formatted(date: .abbreviated, time: .shortened))에 울릴 수 있습니다."
            }
            return "이전 알림이 남아 있어 원래 시각에 울릴 수 있습니다."
        }
        if previousCount > 0 { return "이 중 \(previousCount)건은 이전 알림이 남아 있습니다." }
        return nil
    }

    var retryTitle: String {
        issues.values.contains(.permissionRequired) ? "알림 권한 요청" : "다시 시도"
    }
}
#endif
