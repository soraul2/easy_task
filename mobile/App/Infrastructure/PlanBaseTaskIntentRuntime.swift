#if os(iOS)
import AppIntents
import Foundation
import PlanBaseCore
import SwiftData

@MainActor
enum PlanBaseTaskIntentRuntime {
    static func install(modelContainer: ModelContainer, context: ModelContext? = nil) {
        let readyContext = context ?? modelContainer.mainContext
        install(contextProvider: { readyContext })
    }

    /// Register synchronously during App.init. LiveActivityIntent can launch the
    /// app process without creating a scene, so its handler must await startup.
    static func install(
        startup: PlanBaseStartupSession,
        load: @escaping @MainActor () async -> Void
    ) {
        install(contextProvider: {
            await load()
            switch startup.state {
            case .ready(_, let context):
                return context
            case .failed(let details):
                throw PlanBaseTaskIntentRuntimeError.startupFailed(details)
            case .opening:
                throw PlanBaseTaskIntentRuntimeError.startupUnavailable
            }
        })
    }

    private static func install(
        contextProvider: @escaping @MainActor () async throws -> ModelContext
    ) {
        let executor = PlanBaseTaskIntentCommandExecutor(
            contextProvider: contextProvider
        )
        AppDependencyManager.shared.add(
            key: PlanBaseTaskIntentDependency.key,
            dependency: executor
        )
    }
}

@MainActor
final class PlanBaseTaskIntentCommandExecutor:
    PlanBaseTaskIntentCommandHandling,
    @unchecked Sendable {
    private let contextProvider: @MainActor () async throws -> ModelContext
    private let focusDirectoryURL: URL?
    private let focusNotificationScheduler: FocusNotificationScheduler
    private let nowProvider: @MainActor () -> Date
    private let reconcileFocusLiveActivity: @MainActor (ModelContext, Date, Bool) async -> Void

    init(
        contextProvider: @escaping @MainActor () async throws -> ModelContext,
        focusDirectoryURL: URL? = nil,
        focusNotificationScheduler: FocusNotificationScheduler? = nil,
        nowProvider: @escaping @MainActor () -> Date = { Date() },
        reconcileFocusLiveActivity: @escaping @MainActor (ModelContext, Date, Bool) async -> Void = {
            context, now, explicitStart in
            await TaskLiveActivityCoordinator.shared.reconcile(
                context: context, now: now, fromIntent: true, explicitStart: explicitStart
            )
        }
    ) {
        self.contextProvider = contextProvider
        self.focusDirectoryURL = focusDirectoryURL
        self.focusNotificationScheduler = focusNotificationScheduler ?? .shared
        self.nowProvider = nowProvider
        self.reconcileFocusLiveActivity = reconcileFocusLiveActivity
    }

    func perform(_ command: PlanBaseTaskIntentCommand) async throws {
        let context = try await contextProvider()
        try Swift.Task.checkCancellation()
        let now = nowProvider()

        switch command {
        case .pauseFocus(let sessionID, let revision):
            _ = try FocusSessionService.pause(
                expectedSessionID: sessionID,
                expectedRevision: revision,
                now: now,
                directoryURL: focusDirectoryURL
            )
            await reconcileFocusChange(context: context, now: now, explicitStart: false)
            return
        case .resumeFocus(let sessionID, let revision):
            _ = try FocusSessionService.resume(
                expectedSessionID: sessionID,
                expectedRevision: revision,
                now: now,
                directoryURL: focusDirectoryURL
            )
            await reconcileFocusChange(context: context, now: now, explicitStart: true)
            return
        case .stopFocus(let sessionID, let revision):
            if try FocusSessionService.activeSnapshot(directoryURL: focusDirectoryURL)?.phase == .breakTime {
                try FocusSessionService.endBreak(
                    expectedSessionID: sessionID,
                    expectedRevision: revision,
                    directoryURL: focusDirectoryURL
                )
            } else {
                _ = try FocusSessionService.endFocus(
                    outcome: .stopped,
                    expectedSessionID: sessionID,
                    expectedRevision: revision,
                    now: now,
                    in: context,
                    directoryURL: focusDirectoryURL
                )
            }
            await reconcileFocusChange(context: context, now: now, explicitStart: false)
            return
        case .start, .startSelected, .complete, .advance:
            break
        }

        let coordinator = TaskLiveActivityCoordinator.shared
        let store = coordinator.selectionStore
        var explicitStart = false
        do {
            guard try FocusSessionService.activeSnapshot(directoryURL: focusDirectoryURL) == nil else {
                throw PlanBaseTaskIntentRuntimeError.staleTask
            }
            switch command {
            case .start(let id):
                try TaskLiveActivityCommandService.start(taskID: id, token: nil, in: context, selectionStore: store, now: now)
                explicitStart = true
            case .startSelected(let id, let token):
                try TaskLiveActivityCommandService.start(taskID: id, token: token, in: context, selectionStore: store, now: now)
                explicitStart = true
            case .complete(let id, let token):
                try TaskLiveActivityCommandService.complete(taskID: id, token: token, in: context, selectionStore: store, now: now)
                TaskNotificationScheduler.shared.cancelNotifications(for: [id])
            case .advance(let id, let token):
                try TaskLiveActivityCommandService.browse(taskID: id, token: token, in: context, selectionStore: store, now: now)
            case .pauseFocus, .resumeFocus, .stopFocus:
                return
            }
        } catch {
            await coordinator.reconcile(context: context, now: now, fromIntent: true)
            switch error {
            case TaskLiveActivitySelectionError.completionNeedsConfirmation:
                throw PlanBaseTaskIntentRuntimeError.completionNeedsConfirmation
            case TaskLiveActivitySelectionError.noOtherTask:
                throw PlanBaseTaskIntentRuntimeError.noNextTask
            case is TaskLiveActivitySelectionError:
                throw PlanBaseTaskIntentRuntimeError.staleTask
            default:
                throw error
            }
        }

        // The model command has committed. Publishing is a separate, retryable cache update.
        do {
            _ = try await CalendarWidgetSnapshotPublicationService.publish(
                context: context,
                themeID: UserDefaults.standard.string(forKey: AppTheme.storageKey) ?? AppThemePreset.defaultID,
                forceTimelineReload: true,
                referenceDate: now
            )
        } catch {
            print("PlanBase widget refresh after intent failed: \(CloudKitErrorDescription.diagnosticCode(for: error))")
        }
        await coordinator.reconcile(context: context, now: now, fromIntent: true, explicitStart: explicitStart)
    }

    private func reconcileFocusChange(context: ModelContext, now: Date, explicitStart: Bool) async {
        // LiveActivityIntent may run without a scene. Do not rely on a SwiftUI
        // NotificationCenter subscription to cancel or move the ending alert.
        await focusNotificationScheduler.reconcile(now: now)
        await reconcileFocusLiveActivity(context, now, explicitStart)
    }
}

private enum PlanBaseTaskIntentRuntimeError: LocalizedError {
    case startupFailed(String)
    case startupUnavailable
    case staleTask
    case noNextTask
    case completionNeedsConfirmation

    var errorDescription: String? {
        switch self {
        case .startupFailed(let details):
            details
        case .startupUnavailable:
            "PlanBase 준비를 완료하지 못했습니다. 다시 시도해 주세요."
        case .staleTask:
            "작업이 이미 변경되었습니다."
        case .noNextTask:
            "진행할 다음 작업이 없습니다."
        case .completionNeedsConfirmation:
            "예정된 알림을 확인한 뒤 앱에서 완료해 주세요."
        }
    }
}
#endif
