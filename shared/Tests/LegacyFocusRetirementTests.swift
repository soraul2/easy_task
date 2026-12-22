import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Suite @MainActor
struct LegacyFocusRetirementTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("FocusRetirement-\(UUID())", isDirectory: true)
    }

    @Test(arguments: ["running", "paused", "zero", "expired", "break", "done"])
    func preservesOnlyElapsedTimeAndDoesNotTouchTaskProgress(_ mode: String) throws {
        let folder = directory
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let card = Task(title: "집중", status: mode == "done" ? .done : .doing, plannedAt: start, order: 100)
        db.insert(card)
        try db.save()
        let original = card.updatedAt
        var active = FocusTimerRules.startFocus(taskID: card.id, taskTitle: card.title, focusSeconds: 300, now: start)
        if mode == "paused" { active = try FocusTimerRules.pause(active, now: start.addingTimeInterval(14)) }
        if mode == "break" { active = FocusTimerRules.startBreak(taskID: card.id, taskTitle: card.title, now: start) }
        try FocusActiveSessionStore.write(active, directoryURL: folder)
        try FocusSessionService.retireLegacy(in: db, now: start.addingTimeInterval(mode == "zero" ? 0 : mode == "expired" ? 500 : 60),
                                             directoryURL: folder)
        try FocusSessionService.retireLegacy(in: db, now: start.addingTimeInterval(900), directoryURL: folder)
        #expect(try FocusActiveSessionStore.read(directoryURL: folder) == nil)
        let history = try db.fetch(FetchDescriptor<FocusSession>())
        if mode == "break" || mode == "zero" {
            #expect(history.isEmpty)
        } else {
            #expect(history.count == 1)
            #expect(history.first?.focusedDurationSeconds == (mode == "paused" ? 14 : mode == "expired" ? 300 : 60))
            #expect(history.first?.outcomeRawValue == (mode == "done" ? "taskCompleted" : mode == "expired" ? "completed" : "interrupted"))
        }
        #expect(try db.fetchCount(FetchDescriptor<TaskProgressEvent>()) == 0)
        #expect(card.updatedAt == original && card.status == (mode == "done" ? "done" : "doing"))
    }

    @Test func interruptionAfterSaveRetriesWithSameEndEvenAfterDeadline() throws {
        let folder = directory
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let active = FocusTimerRules.startFocus(taskID: UUID(), taskTitle: "시간 보존", focusSeconds: 300, now: start)
        try FocusActiveSessionStore.write(active, directoryURL: folder)
        #expect(throws: CancellationError.self) {
            try FocusSessionService.retireLegacy(in: db, now: start.addingTimeInterval(33), directoryURL: folder) {
                throw CancellationError()
            }
        }
        #expect(try FocusActiveSessionStore.read(directoryURL: folder) == active)
        try FocusSessionService.retireLegacy(in: db, now: start.addingTimeInterval(900), directoryURL: folder)
        let sessions = try db.fetch(FetchDescriptor<FocusSession>())
        #expect(sessions.count == 1 && sessions.first?.focusedDurationSeconds == 33)
        #expect(try FocusActiveSessionStore.read(directoryURL: folder) == nil)
    }

    @Test func conflictingRecordAndChangedRevisionAreNotCleared() throws {
        let folder = directory
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let active = FocusTimerRules.startFocus(taskID: UUID(), taskTitle: "검증", focusSeconds: 300, now: start)
        try FocusActiveSessionStore.write(active, directoryURL: folder)
        let changed = try FocusTimerRules.pause(active, now: start.addingTimeInterval(10))
        #expect(throws: FocusSessionServiceError.staleCommand) {
            try FocusSessionService.retireLegacy(in: db, now: start.addingTimeInterval(8), directoryURL: folder) {
                try FocusActiveSessionStore.write(changed, directoryURL: folder)
            }
        }
        let session = try #require(db.fetch(FetchDescriptor<FocusSession>()).first)
        session.focusedDurationSeconds = 4
        try db.save()
        #expect(throws: FocusSessionServiceError.terminalRecordConflict) {
            try FocusSessionService.retireLegacy(in: db, now: start.addingTimeInterval(50), directoryURL: folder)
        }
        #expect(try FocusActiveSessionStore.read(directoryURL: folder) == changed)
        #expect(session.focusedDurationSeconds == 4)
    }

    @Test func notificationCleanupIsScoped() {
        for id in ["planbase.focus.mac.123", "planbase.focus.watch.123", "planbase.focus.1", "PlanBaseWatchCompanionFocus"] {
            #expect(LegacyFocusNotifications.owns(id))
        }
        for id in ["planbase.task.123", "other.planbase.focus.123", "PlanBaseWatchCompanionFocus-other"] {
            #expect(!LegacyFocusNotifications.owns(id))
        }
    }
}
