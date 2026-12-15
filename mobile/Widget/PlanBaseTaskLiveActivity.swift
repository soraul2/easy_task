#if os(iOS)
import ActivityKit
import Foundation
import PlanBaseCore
import SwiftUI
import WidgetKit
#if DEBUG
import OSLog
#endif

private extension PlanBaseTaskActivityAttributes.ContentState {
    var isBreakTime: Bool {
        focusPhaseRawValue == FocusTimerPhase.breakTime.rawValue
    }

    var focusPhaseTitle: String {
        isBreakTime ? "휴식" : "집중"
    }

    var timerAccessibilityLabel: String {
        switch timerPresentation {
        case .countdown: return "\(focusPhaseTitle) 남은 시간"
        case .paused: return "일시정지된 \(focusPhaseTitle) 남은 시간"
        case .elapsed: return "진행 시간"
        case .invalid: return "시간 확인 필요"
        case .todo: return "할 일"
        }
    }

    var activitySymbol: String {
        switch timerPresentation {
        case .todo: return "circle"
        case .elapsed: return "play.fill"
        case .paused: return "pause.fill"
        case .countdown: return isBreakTime ? "cup.and.saucer.fill" : "timer"
        case .invalid: return "exclamationmark"
        }
    }
}

struct PlanBaseTaskLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlanBaseTaskActivityAttributes.self) { context in
            TaskLiveActivityContent(context: context)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        if !context.state.isTodo {
                            TaskLiveActivityMinimalIndicator(state: context.state)
                                .accessibilityHidden(true)
                        }
                        TaskLiveActivityTimeText(
                            state: context.state,
                            style: .islandExpanded
                        )
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TaskLiveActivityActions(context: context)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TaskLiveActivityExpandedTitle(title: context.state.title, isTodo: context.state.isTodo)
                }
            } compactLeading: {
                TaskLiveActivityAdaptiveCompact(
                    regular: TaskLiveActivityCompactTitle(
                        title: context.state.title,
                        isTodo: context.state.isTodo,
                        themeID: context.state.themeID
                    ),
                    limited: TaskLiveActivityMinimalIndicator(state: context.state)
                )
            } compactTrailing: {
                TaskLiveActivityAdaptiveCompact(
                    regular: TaskLiveActivityTimeText(state: context.state, style: .compact),
                    limited: EmptyView()
                )
            } minimal: {
                TaskLiveActivityMinimalIndicator(state: context.state)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

private struct TaskLiveActivityContent: View {
    @Environment(\.activityFamily) private var activityFamily
    @Environment(\.colorScheme) private var colorScheme

    let context: ActivityViewContext<PlanBaseTaskActivityAttributes>

    var body: some View {
        switch activityFamily {
        case .small:
            // CarPlay and the Watch Smart Stack share this family. Daily progress
            // is supplementary; a long title always gets the available space.
            TaskLiveActivitySmallCard(
                title: context.state.title,
                themeID: context.state.themeID,
                progressValue: context.state.isFocusSession || context.state.totalCount <= 0
                    ? nil : context.state.progressValue,
                progressText: context.state.isFocusSession || context.state.totalCount <= 0
                    ? nil : context.state.progressText
            )
                .activityBackgroundTint(TaskLiveActivityTheme(
                    themeID: context.state.themeID,
                    colorScheme: colorScheme
                ).surface)
                .widgetURL(
                    context.state.focusSessionID.flatMap(PlanBaseDeepLink.focusURL(sessionID:))
                        ?? PlanBaseDeepLink.boardTodayURL()
                )
        case .medium:
            TaskLiveActivityLockScreen(context: context)
        @unknown default:
            TaskLiveActivityLockScreen(context: context)
        }
    }
}

private struct TaskLiveActivitySmallCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.redactionReasons) private var redactionReasons
    @ScaledMetric(relativeTo: .headline) private var titleSize = 17.0
    @ScaledMetric(relativeTo: .caption) private var detailSize = 11.0

    let title: String
    let themeID: String?
    var progressValue: Double?
    var progressText: String?

    private var theme: TaskLiveActivityTheme {
        TaskLiveActivityTheme(themeID: themeID, colorScheme: colorScheme)
    }

    private var isPrivate: Bool {
        redactionReasons.contains(.privacy)
    }

    private var visibleTitle: String {
        isPrivate ? "작업" : title
    }

    private var showsProgress: Bool {
        !isPrivate && progressValue != nil && progressText != nil
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 7) {
                heading
                titleText.fixedSize(horizontal: false, vertical: true)
                if showsProgress {
                    progressTrack
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                heading
                titleText.fixedSize(horizontal: false, vertical: true)
            }

            titleText
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .background {
            theme.surface
                .overlay {
                    LinearGradient(
                        colors: [theme.accent.opacity(0.12), theme.accent.opacity(0.02)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
        }
        .overlay(alignment: .leading) {
            Capsule()
                .fill(theme.accent)
                .frame(width: 3)
                .padding(.vertical, 12)
                .accessibilityHidden(true)
        }
        .privacySensitive()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(visibleTitle)
        .accessibilityValue(showsProgress ? "오늘 \(progressText ?? "") 완료" : "")
    }

    private var titleText: some View {
        Text(visibleTitle)
            .font(.system(size: titleSize, weight: .semibold))
            .foregroundStyle(.primary)
            .lineLimit(4)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heading: some View {
        HStack(spacing: 5) {
            Image(systemName: "square.stack.3d.up.fill")
                .foregroundStyle(theme.accent)
            Text(showsProgress ? "오늘" : "PlanBase")
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            if showsProgress, let progressText {
                ViewThatFits(in: .horizontal) {
                    Text("\(progressText) 완료").fixedSize()
                    Text(progressText).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: detailSize, weight: .semibold))
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
    }

    private var progressTrack: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(theme.accent.opacity(0.15))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(theme.accent)
                        .frame(width: geometry.size.width * (progressValue ?? 0))
                }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

private struct TaskLiveActivityExpandedTitle: View {
    @Environment(\.redactionReasons) private var redactionReasons
    @ScaledMetric(relativeTo: .headline) private var titleSize = 17.0

    let title: String
    var isTodo = false

    var body: some View {
        Text(redactedTitle)
            .font(.system(size: min(titleSize, 22), weight: .semibold))
            .lineLimit(2)
            .truncationMode(.tail)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .privacySensitive()
            .accessibilityLabel(accessibilityTitle)
    }

    private var redactedTitle: String {
        redactionReasons.contains(.privacy) ? (isTodo ? "할 일" : "진행 중인 작업") : title
    }

    private var accessibilityTitle: String {
        redactionReasons.contains(.privacy)
            ? (isTodo ? "할 일" : "진행 중인 작업")
            : "\(isTodo ? "할 일" : "진행 중인 작업") \(title)"
    }
}

private struct TaskLiveActivityCompactTitle: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.redactionReasons) private var redactionReasons
    @ScaledMetric(relativeTo: .caption) private var titleSize = 12.0

    let title: String
    var isTodo = false
    let themeID: String?

    private var theme: TaskLiveActivityTheme {
        TaskLiveActivityTheme(themeID: themeID, colorScheme: colorScheme)
    }

    var body: some View {
        Text(redactionReasons.contains(.privacy) ? (isTodo ? "할 일" : "진행") : title)
            .font(.system(size: min(titleSize, 16), weight: .semibold))
            .lineLimit(1)
            .truncationMode(.tail)
            .minimumScaleFactor(0.9)
            .foregroundStyle(theme.accent)
            .frame(maxWidth: 50, alignment: .leading)
            .privacySensitive()
            .accessibilityLabel(redactionReasons.contains(.privacy) ? (isTodo ? "할 일" : "진행 중인 작업") : "\(isTodo ? "할 일" : "진행 중인 작업") \(title)")
    }
}

private struct TaskLiveActivityAdaptiveCompact<Regular: View, Limited: View>: View {
    let regular: Regular
    let limited: Limited

    var body: some View {
        if #available(iOS 27.0, *) {
            TaskLiveActivityWidthContent(regular: regular, limited: limited)
        } else {
            regular
        }
    }
}

@available(iOS 27.0, *)
private struct TaskLiveActivityWidthContent<Regular: View, Limited: View>: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedInWidth

    let regular: Regular
    let limited: Limited

    var body: some View {
        if isLimitedInWidth {
            limited
        } else {
            regular
        }
    }
}

private struct TaskLiveActivityMinimalIndicator: View {
    @Environment(\.colorScheme) private var colorScheme

    let state: PlanBaseTaskActivityAttributes.ContentState

    private var theme: TaskLiveActivityTheme {
        TaskLiveActivityTheme(themeID: state.themeID, colorScheme: colorScheme)
    }

    var body: some View {
        Image(systemName: state.activitySymbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: 22, height: 22)
            .accessibilityLabel(state.timerAccessibilityLabel)
            .accessibilityValue(state.isTodo ? Text("") : state.timerPresentation.timerText)
    }
}

private extension TaskActivityTimerPresentation {
    var timerText: Text {
        switch self {
        case .elapsed(let startedAt):
            return Text(startedAt, style: .timer)
        case .countdown(let interval):
            return Text(timerInterval: interval, countsDown: true, showsHours: false)
        case .paused(let remainingSeconds):
            // A stored duration is static. A past date interval can clamp to zero in
            // WidgetKit even with pauseTime, so use Foundation's duration formatting.
            return Text(Duration.seconds(remainingSeconds.rounded(.up)),
                        format: .time(pattern: .minuteSecond))
        case .invalid:
            return Text("—")
        case .todo:
            return Text("할 일")
        }
    }
}

private struct TaskLiveActivityTimeText: View {
    enum Style {
        case compact
        case islandExpanded
        case expanded

        var font: Font {
            switch self {
            case .compact:
                return .system(size: 12, weight: .semibold)
            case .islandExpanded:
                return .system(size: 18, weight: .semibold)
            case .expanded:
                return .headline
            }
        }

        var timeWidth: CGFloat {
            switch self {
            case .compact:
                return 52
            case .islandExpanded:
                return 88
            case .expanded:
                return 72
            }
        }

        var minimumScaleFactor: CGFloat {
            switch self {
            case .compact:
                return 0.8
            case .islandExpanded:
                return 0.9
            case .expanded:
                return 0.8
            }
        }
    }

    let state: PlanBaseTaskActivityAttributes.ContentState
    let style: Style

    var body: some View {
        timerContent
            .id(state.timerIdentity)
#if DEBUG
            .onAppear {
                if case .invalid(let reason) = state.timerPresentation {
                    Logger(subsystem: "com.soraul2.easytask", category: "LiveTimer")
                        .error("Invalid timer payload: \(reason.rawValue, privacy: .public), revision: \(state.focusRevision ?? -1)")
                }
            }
#endif
    }

    @ViewBuilder
    private var timerContent: some View {
        if case .todo = state.timerPresentation {
            Text("할 일").font(style.font).foregroundStyle(.secondary)
        } else {
            timerText
                .font(style.font.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(style.minimumScaleFactor)
                .multilineTextAlignment(.trailing)
                .frame(width: style.timeWidth, alignment: .trailing)
                .accessibilityLabel(state.timerAccessibilityLabel)
                .accessibilityValue(timerText)
        }
    }

    private var timerText: Text { state.timerPresentation.timerText }

}

private struct TaskLiveActivityActiveDot: View {
    @Environment(\.colorScheme) private var colorScheme

    let themeID: String?

    private var theme: TaskLiveActivityTheme {
        TaskLiveActivityTheme(themeID: themeID, colorScheme: colorScheme)
    }

    var body: some View {
        Circle()
            .fill(theme.accent)
            .frame(width: 6, height: 6)
            .accessibilityHidden(true)
    }
}

private struct TaskLiveActivityLockScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.redactionReasons) private var redactionReasons

    let context: ActivityViewContext<PlanBaseTaskActivityAttributes>

    private var theme: TaskLiveActivityTheme {
        TaskLiveActivityTheme(themeID: context.state.themeID, colorScheme: colorScheme)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text(redactedTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .privacySensitive()

                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        if !context.state.isTodo {
                            TaskLiveActivityActiveDot(themeID: context.state.themeID)
                        }
                        TaskLiveActivityTimeText(
                            state: context.state,
                            style: .expanded
                        )
                    }

                    if context.state.isFocusSession {
                        Text("\(context.state.focusPhaseTitle) \(context.state.isFocusPaused ? "일시정지" : "중")")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(context.state.progressText)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
#if DEBUG
                if context.attributes.activityID == PlanBaseTaskActivityAttributes.timerAuditActivityID {
                    HStack {
                        Text("Native control")
                        context.state.timerPresentation.timerText
                    }
                    .font(.caption.monospacedDigit())
                    .accessibilityIdentifier("live-timer-native-control")
                }
#endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            TaskLiveActivityActions(context: context)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 88)
        // A known opaque surface keeps accent controls readable over any wallpaper.
        .background(theme.surface)
        .activityBackgroundTint(theme.surface)
        .widgetURL(
            context.state.focusSessionID.flatMap(PlanBaseDeepLink.focusURL(sessionID:))
                ?? PlanBaseDeepLink.boardTodayURL()
        )
    }

    private var redactedTitle: String {
        redactionReasons.contains(.privacy) ? (context.state.isTodo ? "할 일" : "진행 중인 작업") : context.state.title
    }
}

private struct TaskLiveActivityActions: View {
    let context: ActivityViewContext<PlanBaseTaskActivityAttributes>

    var body: some View {
        HStack(spacing: 7) {
            if let focusSessionID = context.state.focusSessionID,
               let focusRevision = context.state.focusRevision {
                if context.state.isFocusPaused {
                    Button(intent: ResumePlanBaseFocusIntent(
                        sessionID: focusSessionID,
                        revision: focusRevision
                    )) {
                        TaskLiveActivityActionLabel(
                            systemImage: "play.fill",
                            themeID: context.state.themeID
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(context.state.isBreakTime ? "휴식 계속" : "다시 집중")
                } else {
                    Button(intent: PausePlanBaseFocusIntent(
                        sessionID: focusSessionID,
                        revision: focusRevision
                    )) {
                        TaskLiveActivityActionLabel(
                            systemImage: "pause.fill",
                            themeID: context.state.themeID
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(context.state.focusPhaseTitle) 일시정지")
                }

                Button(intent: StopPlanBaseFocusIntent(
                    sessionID: focusSessionID,
                    revision: focusRevision
                )) {
                    TaskLiveActivityActionLabel(
                        systemImage: "stop.fill",
                        themeID: context.state.themeID
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(context.state.isBreakTime ? "휴식 건너뛰기" : "집중 마치기")
            } else if context.state.hasNextTask {
                Button(intent: AdvancePlanBaseTaskIntent(
                    taskID: context.state.taskID,
                    taskSessionID: context.state.taskSessionID
                )) {
                    TaskLiveActivityActionLabel(
                        systemImage: "arrow.right",
                        themeID: context.state.themeID
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("표시할 작업 변경")
            }

            if context.state.isTodo {
                Button(intent: StartPlanBaseTaskIntent(
                    taskID: context.state.taskID, selectionToken: context.state.taskSessionID
                )) {
                    TaskLiveActivityActionLabel(systemImage: "play.fill", themeID: context.state.themeID)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("이 작업 시작")
            } else if !context.state.isFocusSession {
                completionControl
            }
        }
    }

    @ViewBuilder
    private var completionControl: some View {
        if context.state.requiresCompletionConfirmation,
           let url = PlanBaseDeepLink.boardConfirmCompletionTodayURL(
               taskID: context.state.taskID
           ) {
            Link(destination: url) {
                TaskLiveActivityActionLabel(
                    systemImage: "checkmark",
                    themeID: context.state.themeID
                )
            }
            .accessibilityLabel("앱에서 완료 확인")
        } else {
            Button(intent: CompletePlanBaseTaskIntent(
                taskID: context.state.taskID,
                taskSessionID: context.state.taskSessionID
            )) {
                TaskLiveActivityActionLabel(
                    systemImage: "checkmark",
                    themeID: context.state.themeID
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("이 작업 완료")
        }
    }
}

private struct TaskLiveActivityActionLabel: View {
    @Environment(\.colorScheme) private var colorScheme

    let systemImage: String
    let themeID: String?

    private var theme: TaskLiveActivityTheme {
        TaskLiveActivityTheme(themeID: themeID, colorScheme: colorScheme)
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(theme.accent)
            .frame(width: 48, height: 48)
            .background(
                theme.buttonBackground,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct TaskLiveActivityTheme {
    let colors: AppThemeColorSet
    let appearance: AppThemeAppearance

    init(themeID: String?, colorScheme: ColorScheme) {
        appearance = AppThemeAppearance(colorScheme: colorScheme)
        colors = AppThemePreset
            .preset(for: themeID)
            .colorSet(for: AppThemeAppearance(colorScheme: colorScheme))
    }

    var accent: Color {
        colors.accent(forSystemAppearance: appearance).color
    }

    var buttonBackground: Color {
        accent.opacity(0.18)
    }

    var surface: Color {
        ThemeColorToken(hex: appearance == .dark ? "#1C1C1E" : "#FFFFFF").color
    }
}

#if DEBUG
#Preview("CarPlay Daily Progress") {
    TaskLiveActivitySmallCard(
        title: "계약서와 견적서 확인하기",
        themeID: "roseLilac",
        progressValue: 0.6,
        progressText: "3/5"
    )
    .frame(width: 240, height: 100)
}

#Preview("CarPlay Narrow Title") {
    TaskLiveActivitySmallCard(
        title: "거래처 미팅 전에 계약서와 견적서 확인하기",
        themeID: "roseLilac",
        progressValue: 0.6,
        progressText: "3/5"
    )
    .frame(width: 170, height: 78)
}

#Preview("Watch Small Card") {
    TaskLiveActivitySmallCard(
        title: "기획서 작성",
        themeID: "roseLilac",
        progressValue: 0.6,
        progressText: "3/5"
    )
    .frame(width: 152, height: 69.5)
}

#Preview("Small Card Privacy") {
    TaskLiveActivitySmallCard(
        title: "가려져야 하는 작업 제목",
        themeID: "roseLilac",
        progressValue: 0.6,
        progressText: "3/5"
    )
    .redacted(reason: .privacy)
    .frame(width: 240, height: 100)
}

#Preview("Live Activity", as: .content, using: PlanBaseTaskActivityAttributes(
    activityID: UUID(),
    dayKey: DayKey.today
)) {
    PlanBaseTaskLiveActivity()
} contentStates: {
    PlanBaseTaskActivityAttributes.ContentState(
        taskSessionID: "preview",
        taskID: UUID(),
        title: "기획서 작성",
        completedCount: 3,
        totalCount: 4,
        hasNextTask: true,
        requiresCompletionConfirmation: false,
        elapsedTimerStartedAt: Date().addingTimeInterval(-18_960),
        themeID: "roseLilac"
    )
}

#Preview("Dynamic Island Compact", as: .dynamicIsland(.compact), using: PlanBaseTaskActivityAttributes(
    activityID: UUID(),
    dayKey: DayKey.today
)) {
    PlanBaseTaskLiveActivity()
} contentStates: {
    PlanBaseTaskActivityAttributes.ContentState(
        taskSessionID: "preview",
        taskID: UUID(),
        title: "기획서 작성",
        completedCount: 3,
        totalCount: 4,
        hasNextTask: true,
        requiresCompletionConfirmation: false,
        elapsedTimerStartedAt: Date().addingTimeInterval(-26_494),
        themeID: "roseLilac"
    )
}

#Preview("Dynamic Island Minimal", as: .dynamicIsland(.minimal), using: PlanBaseTaskActivityAttributes(
    activityID: UUID(),
    dayKey: DayKey.today
)) {
    PlanBaseTaskLiveActivity()
} contentStates: {
    PlanBaseTaskActivityAttributes.ContentState(
        taskSessionID: "preview",
        taskID: UUID(),
        title: "기획서 작성",
        completedCount: 3,
        totalCount: 4,
        hasNextTask: true,
        requiresCompletionConfirmation: false,
        elapsedTimerStartedAt: Date().addingTimeInterval(-26_494),
        themeID: "roseLilac"
    )
}

#Preview("Dynamic Island Expanded", as: .dynamicIsland(.expanded), using: PlanBaseTaskActivityAttributes(
    activityID: UUID(),
    dayKey: DayKey.today
)) {
    PlanBaseTaskLiveActivity()
} contentStates: {
    PlanBaseTaskActivityAttributes.ContentState(
        taskSessionID: "preview",
        taskID: UUID(),
        title: "거래처 미팅 전에 계약서와 견적서 확인하기",
        completedCount: 3,
        totalCount: 4,
        hasNextTask: true,
        requiresCompletionConfirmation: false,
        elapsedTimerStartedAt: Date().addingTimeInterval(-36_000),
        themeID: "roseLilac"
    )
    PlanBaseTaskActivityAttributes.ContentState(
        taskSessionID: "preview-paused-focus",
        taskID: UUID(),
        title: "기획서 작성",
        completedCount: 0,
        totalCount: 0,
        hasNextTask: false,
        requiresCompletionConfirmation: false,
        elapsedTimerStartedAt: Date().addingTimeInterval(-600),
        themeID: "roseLilac",
        focusSessionID: UUID(),
        focusRevision: 1,
        focusPhaseRawValue: "focus",
        focusRunStateRawValue: "paused",
        focusRemainingSecondsAtPause: 300
    )
}
#endif
#endif
