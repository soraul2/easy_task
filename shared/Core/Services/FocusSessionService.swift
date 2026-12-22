import Foundation
import SwiftData

@available(watchOS 11, *)
public enum FocusSessionServiceError: LocalizedError, Equatable {
    case staleCommand
    case terminalRecordConflict
    case backupImportBlockedByActiveSession

    public var errorDescription: String? {
        switch self {
        case .staleCommand:
            "타이머 상태가 이미 변경되었습니다. 현재 상태를 다시 확인해 주세요."
        case .terminalRecordConflict:
            "이미 저장된 집중 기록과 충돌해 타이머를 종료하지 못했습니다."
        case .backupImportBlockedByActiveSession:
            "이전 집중 기록을 정리한 후 백업을 다시 가져와 주세요."
        }
    }
}

@available(watchOS 11, *)
public enum FocusSessionService {
    // Only upgrade recovery, history and backup authorization remain.
    public static func activeSnapshot(
        directoryURL: URL? = nil
    ) throws -> FocusActiveSessionSnapshot? {
        try FocusActiveSessionStore.read(directoryURL: directoryURL)
    }

    public static func requireNoActiveSessionForBackupImport(
        directoryURL: URL? = nil
    ) throws {
        guard try FocusActiveSessionStore.read(directoryURL: directoryURL) == nil else {
            throw FocusSessionServiceError.backupImportBlockedByActiveSession
        }
    }

    /// The caller owns the transaction and its context's executor. No local
    /// timer is cleared and no save is performed while the backup is staged.
    static func stageInterruption(_ snapshot: FocusActiveSessionSnapshot, in context: ModelContext) throws {
        let now = Date()
        let draft = try FocusTimerRules.terminalDraft(for: snapshot, requestedOutcome: .interrupted, now: now)
        if draft.focusedDurationSeconds > 0 {
            _ = try persist(draft, at: now, in: context)
        }
    }

    @MainActor
    static func canonicalTask(id: UUID, in context: ModelContext) throws -> Task? {
        try BoundedQueryService.representativeTask(
            from: context.fetch(BoundedQueryService.taskCandidatesDescriptor(id: id))
        )
    }

    static func persist(
        _ draft: FocusSessionTerminalDraft,
        at timestamp: Date,
        in context: ModelContext
    ) throws -> FocusSession {
        let id = draft.id
        let candidates = try context.fetch(FetchDescriptor<FocusSession>(
            predicate: #Predicate<FocusSession> { session in
                session.id == id && session.supersededAt == nil
            }
        ))
        if let identical = candidates.first(where: { matches($0, draft: draft) }) {
            return identical
        }
        if candidates.contains(where: { $0.instanceID == draft.instanceID }) {
            throw FocusSessionServiceError.terminalRecordConflict
        }

        let session = FocusSession(
            id: draft.id,
            instanceID: draft.instanceID,
            taskId: draft.taskID,
            startedAt: draft.startedAt,
            endedAt: draft.endedAt,
            plannedDurationSeconds: draft.plannedDurationSeconds,
            focusedDurationSeconds: draft.focusedDurationSeconds,
            outcome: draft.outcome,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        context.insert(session)
        return session
    }

    static func matches(
        _ session: FocusSession,
        draft: FocusSessionTerminalDraft
    ) -> Bool {
        session.id == draft.id &&
            session.instanceID == draft.instanceID &&
            session.taskId == draft.taskID &&
            session.startedAt == draft.startedAt &&
            session.endedAt == draft.endedAt &&
            session.plannedDurationSeconds == draft.plannedDurationSeconds &&
            session.focusedDurationSeconds == draft.focusedDurationSeconds &&
            session.outcomeRawValue == draft.outcome.rawValue
    }
}
