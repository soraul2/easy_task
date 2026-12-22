import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Test
func focusTimerPauseResumeAndTerminalDurationUseWallClockDeadlines() throws {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let snapshot = FocusTimerRules.startFocus(
        taskID: UUID(),
        taskTitle: "집중 테스트",
        focusSeconds: 25 * 60,
        breakSeconds: 5 * 60,
        now: start
    )
    let paused = try FocusTimerRules.pause(snapshot, now: start.addingTimeInterval(90))
    #expect(paused.runState == .paused)
    #expect(paused.accumulatedFocusedSeconds == 90)
    #expect(paused.remainingSecondsAtPause == 1_410)

    let resumedAt = start.addingTimeInterval(300)
    let resumed = try FocusTimerRules.resume(paused, now: resumedAt)
    #expect(resumed.deadline == resumedAt.addingTimeInterval(1_410))

    let draft = try FocusTimerRules.terminalDraft(
        for: resumed,
        requestedOutcome: .stopped,
        now: resumedAt.addingTimeInterval(120)
    )
    #expect(draft.outcome == .stopped)
    #expect(draft.focusedDurationSeconds == 210)
}

@Test
func focusTimerDeadlineAlwaysWinsOverLateStopCommand() throws {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let snapshot = FocusTimerRules.startFocus(
        taskID: UUID(),
        taskTitle: "마감 우선순위",
        focusSeconds: 5 * 60,
        now: start
    )
    let draft = try FocusTimerRules.terminalDraft(
        for: snapshot,
        requestedOutcome: .stopped,
        now: start.addingTimeInterval(330)
    )

    #expect(draft.outcome == .completed)
    #expect(draft.endedAt == start.addingTimeInterval(300))
    #expect(draft.focusedDurationSeconds == 300)
}

@Test
func focusActiveStoreRoundTripsAndRejectsStaleRevision() throws {
    let directory = focusTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let snapshot = FocusTimerRules.startFocus(
        taskID: UUID(),
        taskTitle: "로컬 상태",
        now: Date(timeIntervalSince1970: 1_800_000_000)
    )

    try FocusActiveSessionStore.write(snapshot, directoryURL: directory)
    #expect(try FocusActiveSessionStore.read(directoryURL: directory) == snapshot)
    #expect(throws: FocusTimerRulesError.staleCommand) {
        try FocusTimerRules.pause(snapshot, expectedSessionID: snapshot.sessionID,
                                  expectedRevision: snapshot.revision + 1)
    }
    try FocusActiveSessionStore.clear(directoryURL: directory)
    #expect(try FocusActiveSessionStore.read(directoryURL: directory) == nil)
}

@Test
func activeFocusBlocksBackupImportUntilSnapshotIsCleared() throws {
    let directory = focusTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try FocusSessionService.requireNoActiveSessionForBackupImport(
        directoryURL: directory
    )

    let snapshot = FocusTimerRules.startFocus(
        taskID: UUID(),
        taskTitle: "백업 경계"
    )
    try FocusActiveSessionStore.write(snapshot, directoryURL: directory)
    #expect(throws: FocusSessionServiceError.backupImportBlockedByActiveSession) {
        try FocusSessionService.requireNoActiveSessionForBackupImport(
            directoryURL: directory
        )
    }
}

@Test
@MainActor
func focusIntegrityClampsDurationAndConvergesDuplicates() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let logicalID = UUID()
    let taskID = UUID()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let older = FocusSession(
        id: logicalID,
        instanceID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        taskId: taskID,
        startedAt: start,
        endedAt: start.addingTimeInterval(60),
        plannedDurationSeconds: 300,
        focusedDurationSeconds: 60,
        outcome: .stopped,
        createdAt: start,
        updatedAt: start.addingTimeInterval(60)
    )
    let newer = FocusSession(
        id: logicalID,
        instanceID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        taskId: taskID,
        startedAt: start,
        endedAt: start.addingTimeInterval(400),
        plannedDurationSeconds: 300,
        focusedDurationSeconds: 999,
        outcome: .completed,
        createdAt: start.addingTimeInterval(10),
        updatedAt: start.addingTimeInterval(400)
    )
    context.insert(older)
    context.insert(newer)
    try context.save()

    let report = try FocusSessionIntegrityService.reconcile(in: context)
    #expect(report.mergedRecords == 1)
    #expect(older.supersededAt == newer.updatedAt)
    #expect(newer.supersededAt == nil)
    #expect(newer.focusedDurationSeconds == 300)
    #expect(newer.createdAt == start)
}

@Test
@MainActor
func startupRetainsFocusHistoryAndRejectsOnlyReversedDates() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let task = Task(title: "시작 시 집중 기록 검증", plannedAt: start, order: 100)
    container.mainContext.insert(task)
    let durations: [TimeInterval] = [-1, 0, 300]
    let records = durations.map { duration in
        FocusSession(
            taskId: task.id,
            startedAt: start,
            endedAt: start.addingTimeInterval(duration),
            plannedDurationSeconds: 300,
            focusedDurationSeconds: max(0, Int(duration)),
            outcome: .stopped,
            createdAt: start,
            updatedAt: start.addingTimeInterval(600)
        )
    }
    for record in records { container.mainContext.insert(record) }
    try container.mainContext.save()
    let expected = Dictionary(uniqueKeysWithValues: zip(records.map(\.id), durations))

    // Exercise the same detached integrity pass that crashed before the UI opened.
    _ = try await PlanBaseBootstrapService.prepare(container: container)
    let fresh = ModelContext(container)
    let restored = try fresh.fetch(FetchDescriptor<FocusSession>())
    #expect(restored.count == 3)
    for record in restored {
        let duration = try #require(expected[record.id])
        #expect(record.startedAt == start)
        #expect(record.endedAt == start.addingTimeInterval(duration))
        #expect((record.supersededAt != nil) == (duration < 0))
        #expect(record.focusedDurationSeconds == max(0, Int(duration)))
    }
    let repeated = try await PlanBaseBootstrapService.prepare(container: container)
    #expect(!repeated.hasChanges)
}

@Test
@MainActor
func focusHistoryRoundTripsThroughCurrentBackupFormats() throws {
    let source = try PlanBaseContainerFactory.makeInMemory()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    source.mainContext.insert(FocusSession(
        taskId: UUID(),
        startedAt: start,
        endedAt: start.addingTimeInterval(300),
        plannedDurationSeconds: 300,
        focusedDurationSeconds: 300,
        outcome: .completed,
        createdAt: start,
        updatedAt: start.addingTimeInterval(300)
    ))
    try source.mainContext.save()

    let payload = try BackupCodec.makePayload(context: source.mainContext)
    #expect(payload.backupVersion == 3)
    #expect(payload.focusSessions?.count == 1)

    let package = try BackupPackageCodec.makeContents(context: source.mainContext)
    #expect(package.manifest.formatVersion == 11)
    #expect(package.records.payload.focusSessions?.count == 1)

    let destination = try PlanBaseContainerFactory.makeInMemory()
    try BackupPackageCodec.restoreMerging(package, into: destination.mainContext)
    let restored = try #require(destination.mainContext.fetch(
        FetchDescriptor<FocusSession>()
    ).first)
    #expect(restored.focusedDurationSeconds == 300)
    #expect(restored.outcomeRawValue == FocusSessionOutcome.completed.rawValue)
}

@Test
@MainActor
func focusDaySummaryIsDateBoundedAndConvergesLogicalDuplicates() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let today = DayKey.startOfDay(for: Date())
    let logicalID = UUID()
    let taskID = UUID()

    context.insert(FocusSession(
        id: logicalID,
        instanceID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        taskId: taskID,
        startedAt: today.addingTimeInterval(100),
        endedAt: today.addingTimeInterval(400),
        plannedDurationSeconds: 300,
        focusedDurationSeconds: 120,
        outcome: .stopped,
        createdAt: today,
        updatedAt: today.addingTimeInterval(400)
    ))
    context.insert(FocusSession(
        id: logicalID,
        instanceID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        taskId: taskID,
        startedAt: today.addingTimeInterval(100),
        endedAt: today.addingTimeInterval(400),
        plannedDurationSeconds: 300,
        focusedDurationSeconds: 300,
        outcome: .completed,
        createdAt: today,
        updatedAt: today.addingTimeInterval(500)
    ))
    context.insert(FocusSession(
        taskId: taskID,
        startedAt: DayKey.addingDays(-1, to: today),
        endedAt: DayKey.addingDays(-1, to: today).addingTimeInterval(300),
        plannedDurationSeconds: 300,
        focusedDurationSeconds: 300,
        outcome: .completed,
        createdAt: today,
        updatedAt: today
    ))
    try context.save()

    let summary = try FocusSessionQueryService.summary(in: context)
    #expect(summary.sessionCount == 1)
    #expect(summary.completedCount == 1)
    #expect(summary.focusedDurationSeconds == 300)
}

@Test @MainActor
func retiringActionTokenNeverBeginsFocusOrBreakAndIsRepeatable() throws {
    let directory = focusTemporaryDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let token = directory.appendingPathComponent("focus-notification-action-v1.json")
    try Data("구형 알림".utf8).write(to: token)
    let container = try PlanBaseContainerFactory.makeInMemory()
    for _ in 0..<2 {
        try FocusSessionService.retireLegacy(in: container.mainContext, directoryURL: directory)
        #expect(!FileManager.default.fileExists(atPath: token.path))
        #expect(try FocusActiveSessionStore.read(directoryURL: directory) == nil)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<FocusSession>()) == 0)
    }
}

@Test @MainActor
func corruptFocusSnapshotIsPreservedForRecovery() throws {
    let directory = focusTemporaryDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let active = directory.appendingPathComponent(FocusModeConstants.activeSnapshotFileName)
    let data = Data("{".utf8)
    try data.write(to: active)
    let container = try PlanBaseContainerFactory.makeInMemory()
    #expect(throws: (any Error).self) {
        try FocusSessionService.retireLegacy(in: container.mainContext, directoryURL: directory)
    }
    #expect(try Data(contentsOf: active) == data)
    #expect(try container.mainContext.fetchCount(FetchDescriptor<FocusSession>()) == 0)
}

private func focusTemporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
        "PlanBaseFocusTests-\(UUID().uuidString)",
        isDirectory: true
    )
}
