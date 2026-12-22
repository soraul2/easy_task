#if os(iOS)
import ActivityKit
import Foundation

/// Derived presentation only: never encoded into the ActivityKit payload or persisted.
enum TaskActivityTimerPresentation: Hashable, Sendable {
    case todo
    case elapsed(startedAt: Date)
    case retired
    case invalid(Reason)

    enum Reason: String, Hashable, Sendable {
        case invalidStart
    }
}

struct TaskActivityTimerIdentity: Hashable {
    let taskSessionID: String
    let taskID: UUID
    let focusSessionID: UUID?
    let focusRevision: Int?
    let presentation: TaskActivityTimerPresentation
}

struct PlanBaseTaskActivityAttributes: ActivityAttributes {
#if DEBUG
    // A test-only attribute marker lets the extension show a native control
    // beside the real timer without adding fields to the production payload.
    static let timerAuditActivityID = UUID(uuidString: "27A00000-0000-4000-8000-000000000001")!
#endif
    struct ContentState: Codable, Hashable, Sendable {
        let taskSessionID: String
        let taskID: UUID
        let title: String
        let completedCount: Int
        let totalCount: Int
        let hasNextTask: Bool
        let requiresCompletionConfirmation: Bool
        let elapsedTimerStartedAt: Date
        let themeID: String?
        let taskStatusRawValue: String?
        let focusSessionID: UUID?
        let focusRevision: Int?
        let focusPhaseRawValue: String?
        let focusRunStateRawValue: String?
        let focusDeadline: Date?
        let focusRemainingSecondsAtPause: TimeInterval?

        private enum CodingKeys: String, CodingKey {
            case taskSessionID
            case taskID
            case title
            case completedCount
            case totalCount
            case hasNextTask
            case requiresCompletionConfirmation
            case themeID
            case taskStatusRawValue
            case focusSessionID
            case focusRevision
            case focusPhaseRawValue
            case focusRunStateRawValue
            case focusDeadline
            case focusRemainingSecondsAtPause

            // build 44 used this wire key for the current session start.
            // Keeping it allows an in-flight Live Activity to survive an app update.
            case elapsedTimerStartedAt = "updatedAt"
        }

        init(
            taskSessionID: String,
            taskID: UUID,
            title: String,
            completedCount: Int,
            totalCount: Int,
            hasNextTask: Bool,
            requiresCompletionConfirmation: Bool,
            elapsedTimerStartedAt: Date,
            themeID: String? = nil,
            taskStatusRawValue: String? = nil,
            focusSessionID: UUID? = nil,
            focusRevision: Int? = nil,
            focusPhaseRawValue: String? = nil,
            focusRunStateRawValue: String? = nil,
            focusDeadline: Date? = nil,
            focusRemainingSecondsAtPause: TimeInterval? = nil
        ) {
            self.taskSessionID = taskSessionID
            self.taskID = taskID
            self.title = title
            self.completedCount = completedCount
            self.totalCount = totalCount
            self.hasNextTask = hasNextTask
            self.requiresCompletionConfirmation = requiresCompletionConfirmation
            self.elapsedTimerStartedAt = elapsedTimerStartedAt
            self.themeID = themeID
            self.taskStatusRawValue = taskStatusRawValue
            self.focusSessionID = focusSessionID
            self.focusRevision = focusRevision
            self.focusPhaseRawValue = focusPhaseRawValue
            self.focusRunStateRawValue = focusRunStateRawValue
            self.focusDeadline = focusDeadline
            self.focusRemainingSecondsAtPause = focusRemainingSecondsAtPause
        }

        var isTodo: Bool { !isFocusSession && taskStatusRawValue == "todo" }

        // Retain the old wire keys so a partially decoded timer cannot become
        // an actionable task. The app ends these activities on reconciliation.
        var isFocusSession: Bool {
            taskSessionID.hasPrefix("focus:") || focusSessionID != nil || focusRevision != nil
                || focusPhaseRawValue != nil || focusRunStateRawValue != nil
                || focusDeadline != nil || focusRemainingSecondsAtPause != nil
        }

        var timerPresentation: TaskActivityTimerPresentation {
            if isFocusSession { return .retired }
            if isTodo { return .todo }
            guard elapsedTimerStartedAt.timeIntervalSinceReferenceDate.isFinite else { return .invalid(.invalidStart) }
            return .elapsed(startedAt: elapsedTimerStartedAt)
        }

        var timerIdentity: TaskActivityTimerIdentity {
            TaskActivityTimerIdentity(taskSessionID: taskSessionID, taskID: taskID,
                                      focusSessionID: focusSessionID, focusRevision: focusRevision,
                                      presentation: timerPresentation)
        }

        var progressValue: Double {
            guard totalCount > 0 else { return 0 }
            return min(1, max(0, Double(completedCount) / Double(totalCount)))
        }

        var progressText: String {
            "\(completedCount)/\(totalCount)"
        }
    }

    let activityID: UUID
    let dayKey: String
    let createdAt: Date?

    init(activityID: UUID, dayKey: String, createdAt: Date? = nil) {
        self.activityID = activityID
        self.dayKey = dayKey
        self.createdAt = createdAt
    }
}
#endif
