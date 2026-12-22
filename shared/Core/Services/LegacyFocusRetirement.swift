import Foundation
import SwiftData
import UserNotifications

/// The previous app can leave pending notifications on each device separately.
public enum LegacyFocusNotifications {
    public static let routeKindKey = "routeKind"
    public static let routeKindValue = "focus"
    static let tokenFilename = "focus-notification-action-v1.json"

    public static func owns(_ id: String) -> Bool {
        id.hasPrefix("planbase.focus.") || id == WatchCompanionProtocol.focusNotificationID
    }

    @MainActor
    public static func clear() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter(owns)
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter(owns)
        if !pending.isEmpty { center.removePendingNotificationRequests(withIdentifiers: pending) }
        if !delivered.isEmpty { center.removeDeliveredNotifications(withIdentifiers: delivered) }
        let categories = await center.notificationCategories()
        let remaining = categories.filter { !owns($0.identifier) }
        if remaining.count != categories.count { center.setNotificationCategories(remaining) }
    }
}

@available(watchOS 11, *)
extension FocusSessionService {
    /// Only the session, its physical ID and revision can authorize clearing the
    /// device-local file. Never change a task's lifecycle to retire a timer.
    @MainActor
    public static func retireLegacy(in context: ModelContext, now: Date = Date(),
                                    directoryURL: URL? = nil) throws {
        try retireLegacy(in: context, now: now, directoryURL: directoryURL, afterCommit: {})
    }

    @MainActor
    static func retireLegacy(in context: ModelContext, now: Date, directoryURL: URL?,
                             afterCommit: () throws -> Void) throws {
        let directory = try FocusActiveSessionStore.resolvedDirectoryURL(directoryURL, fileManager: .default)
        // Do not decode or execute a legacy notification action. Even an
        // expired or damaged token can be retired without touching a task.
        let actionToken = directory.appendingPathComponent(LegacyFocusNotifications.tokenFilename)
        if FileManager.default.fileExists(atPath: actionToken.path) {
            try FileManager.default.removeItem(at: actionToken)
        }
        guard let snapshot = try FocusActiveSessionStore.read(directoryURL: directory) else { return }
        let marker = directory.appendingPathComponent(
            "retirement-\(snapshot.sessionID)-\(snapshot.instanceID)-\(snapshot.revision).json")
        if snapshot.phase == .focus {
            let physicalID = snapshot.instanceID
            let rows = try context.fetch(FetchDescriptor<FocusSession>(
                predicate: #Predicate { $0.instanceID == physicalID }))
            let draft: FocusSessionTerminalDraft
            if FileManager.default.fileExists(atPath: marker.path) {
                draft = try JSONDecoder().decode(FocusSessionTerminalDraft.self, from: Data(contentsOf: marker))
            } else if let existing = rows.first, let outcome = FocusSessionOutcome(rawValue: existing.outcomeRawValue) {
                draft = try FocusTimerRules.terminalDraft(for: snapshot, requestedOutcome: outcome, now: existing.endedAt)
            } else {
                let task = try canonicalTask(id: snapshot.taskID, in: context)
                let done = task?.status == TaskStatus.done.rawValue && task?.archivedAt == nil
                draft = try FocusTimerRules.terminalDraft(for: snapshot, requestedOutcome: done ? .taskCompleted : .interrupted,
                                                         now: max(now, snapshot.updatedAt))
                try JSONEncoder().encode(draft).write(to: marker, options: FocusActiveSessionStore.snapshotWritingOptions)
            }
            guard draft == (try FocusTimerRules.terminalDraft(for: snapshot, requestedOutcome: draft.outcome,
                                                            now: draft.endedAt)),
                  rows.allSatisfy({ matches($0, draft: draft) }) else {
                throw FocusSessionServiceError.terminalRecordConflict
            }
            if draft.focusedDurationSeconds > 0 && rows.isEmpty {
                try PersistenceCommandService.perform(in: context) {
                    guard try FocusActiveSessionStore.read(directoryURL: directory) == snapshot else {
                        throw FocusSessionServiceError.staleCommand
                    }
                    _ = try persist(draft, at: draft.endedAt, in: context)
                }
            }
        }
        try afterCommit()
        guard try FocusActiveSessionStore.read(directoryURL: directory) == snapshot else {
            throw FocusSessionServiceError.staleCommand
        }
        try FocusActiveSessionStore.clear(directoryURL: directory)
        try? FileManager.default.removeItem(at: marker)
    }
}
