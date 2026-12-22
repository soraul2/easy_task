import Foundation
import PlanBaseCore
import Testing

@Suite("Watch widget snapshot")
struct WatchWidgetSnapshotTests {
    @MainActor
    @Test("today summary prefers an active task")
    func makesTodaySummary() throws {
        let referenceDate = try #require(DayKey.date(from: "2026-09-01"))
        let todo = Task(
            title: "준비 작업",
            plannedAt: referenceDate,
            order: 200
        )
        let doing = Task(
            title: "집중 작업",
            status: .doing,
            plannedAt: referenceDate,
            order: 100
        )
        let event = CalendarEvent(
            title: "오늘 일정",
            startAt: referenceDate,
            endAt: referenceDate
        )

        let snapshot = WatchWidgetSnapshot.make(
            tasks: [todo, doing],
            events: [event],
            referenceDate: referenceDate
        )

        #expect(snapshot.dayKey == "2026-09-01")
        #expect(snapshot.todoCount == 1)
        #expect(snapshot.doingCount == 1)
        #expect(snapshot.eventCount == 1)
        #expect(snapshot.focusTitle == "집중 작업")
        #expect(snapshot.focusKind == .doingTask)
    }

    @Test("snapshot store round trips and skips unchanged payloads")
    func roundTripsSnapshot() throws {
        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }

        let snapshot = WatchWidgetSnapshot(
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            dayKey: "2026-09-01",
            todoCount: 2,
            doingCount: 1,
            doneCount: 3,
            eventCount: 1,
            focusTitle: "집중 작업",
            focusKind: .doingTask
        )

        #expect(try WatchWidgetSnapshotStore.writeIfChanged(
            snapshot,
            directoryURL: directoryURL
        ))
        #expect(try !WatchWidgetSnapshotStore.writeIfChanged(
            WatchWidgetSnapshot(
                generatedAt: snapshot.generatedAt.addingTimeInterval(60),
                dayKey: snapshot.dayKey,
                todoCount: snapshot.todoCount,
                doingCount: snapshot.doingCount,
                doneCount: snapshot.doneCount,
                eventCount: snapshot.eventCount,
                focusTitle: snapshot.focusTitle,
                focusKind: snapshot.focusKind
            ),
            directoryURL: directoryURL
        ))
        #expect(try WatchWidgetSnapshotStore.read(
            directoryURL: directoryURL
        ) == snapshot)
    }

    @Test("pre-Focus Watch snapshot remains readable")
    func readsLegacySnapshotWithoutFocusTimerFields() throws {
        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-09-01T00:00:00Z",
          "dayKey": "2026-09-01",
          "todoCount": 2,
          "doingCount": 1,
          "doneCount": 3,
          "eventCount": 1,
          "focusTitle": "기존 진행 작업",
          "focusKind": "doingTask"
        }
        """
        try Data(legacyJSON.utf8).write(
            to: directoryURL.appendingPathComponent(WatchWidgetConstants.snapshotFileName)
        )

        let decoded = try WatchWidgetSnapshotStore.read(directoryURL: directoryURL)
        let snapshot = try #require(decoded)
        #expect(snapshot.focusTitle == "기존 진행 작업")
        #expect(snapshot.representativeTitle == "기존 진행 작업")
        #expect(snapshot.focusSessionID == nil)
    }

    @Test("a stale timer never overrides the next task or event", arguments: ["running", "paused", "break", "invalid"])
    func legacyTimerIsIgnoredAndReplaced(_ state: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(WatchWidgetConstants.snapshotFileName)
        let id = UUID()
        let legacy = """
        {
          "schemaVersion": 1, "generatedAt": "2026-09-01T00:00:00Z", "dayKey": "2026-09-01",
          "todoCount": 0, "doingCount": 0, "doneCount": 0, "eventCount": 0,
          "focusTitle": "이전 타이머", "focusKind": "doingTask", "focusSessionID": "\(id)",
          "focusPhaseRawValue": "\(state == "break" ? "break" : "focus")",
          "focusRunStateRawValue": "\(state)", "focusPlannedSeconds": 1500,
          "focusRemainingSecondsAtPause": 240, "focusDeadline": "2026-09-01T00:25:00Z"
        }
        """
        try Data(legacy.utf8).write(to: file)
        let old = try #require(try WatchWidgetSnapshotStore.read(directoryURL: directory))
        #expect(old.focusSessionID == id)
        #expect(!old.hasContent && old.representativeTitle == nil)
        let next = WatchWidgetSnapshot(generatedAt: old.generatedAt, dayKey: old.dayKey,
            todoCount: 0, doingCount: 1, doneCount: 0, eventCount: 0,
            focusTitle: "업무 준비", focusKind: .doingTask)
        #expect(try WatchWidgetSnapshotStore.writeIfChanged(next, directoryURL: directory))
        let restored = try #require(try WatchWidgetSnapshotStore.read(directoryURL: directory))
        #expect(restored.representativeTitle == "업무 준비" && restored.focusSessionID == nil)
        let updated = try String(contentsOf: file, encoding: .utf8)
        #expect(!updated.contains("focusDeadline") && !updated.contains("focusSessionID"))
        #expect(try !WatchWidgetSnapshotStore.writeIfChanged(next, directoryURL: directory))
    }
}
