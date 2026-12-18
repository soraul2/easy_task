import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@MainActor
struct CalendarEventEditingTests {
    private let day = DayKey.startOfDay(for: Date())
    private var later: Date { Calendar.current.date(byAdding: .day, value: 2, to: day)! }

    private func setup() throws -> (ModelContainer, CalendarEvent) {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        context.autosaveEnabled = false
        let event = CalendarEvent(title: "원본", startAt: day, endAt: day, note: "초기")
        context.insert(event)
        try context.save()
        return (container, event)
    }

    @Test(arguments: [false, true])
    func titlePreservesNewerDatesAndNote(otherContext: Bool) throws {
        let (container, event) = try setup()
        let context = container.mainContext
        let original = CalendarEventEditSnapshot(event)
        var draft = original.draft
        let other = otherContext ? ModelContext(container) : context
        let existing = try #require(other.fetch(FetchDescriptor<CalendarEvent>()).first)
        try PersistenceCommandService.perform(in: other) {
            CalendarEventRules.update(existing, title: "원본", startAt: later, endAt: later, note: "변경")
        }
        draft.title = "내 변경"
        try CalendarEventEditing.save(draft, original: original, in: context)
        #expect(event.note == "변경")
        #expect(event.startAt == later)
        let check = try #require(ModelContext(container).fetch(FetchDescriptor<CalendarEvent>()).first)
        #expect(check.title == "내 변경")
        #expect(check.note == "변경")
        #expect(check.startAt == later)
        #expect(check.endAt == later)
    }

    @Test func cannotReportSavingAnInactiveEvent() throws {
        let (container, event) = try setup()
        let context = container.mainContext
        let winner = CalendarEvent(id: event.id, title: "새 대표", startAt: day, endAt: day, updatedAt: Date().addingTimeInterval(10))
        context.insert(winner)
        try DataIntegrityService.reconcile(context: context)
        try context.save()
        try #require(event.supersededAt != nil)
        let saved = try PersistenceCommandService.perform(in: context) {
            CalendarEventRules.update(event, title: "내 변경", startAt: day, endAt: day)
        }
        #expect(!saved)
        #expect(event.title == "원본")
        #expect(winner.title == "새 대표")
    }

    @Test func savedEditAndIndependentCopySurviveRepeatedRestores() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("edited.easytaskbackup")
        let id = UUID()
        do {
            let container = try PlanBaseContainerFactory.makePersistent(
                storeURL: root.appendingPathComponent("source.store"), mode: .local
            )
            let context = container.mainContext
            let event = CalendarEvent(id: id, title: "원본", startAt: day, endAt: day)
            context.insert(event)
            context.insert(EasyTaskCore.Task(title: "연결", plannedAt: day, order: 1, eventId: id))
            try context.save()
            let original = CalendarEventEditSnapshot(event)
            let writer = ModelContext(container)
            let remote = try #require(writer.fetch(FetchDescriptor<CalendarEvent>()).first)
            CalendarEventRules.update(remote, title: "원본", startAt: later, endAt: later, note: "외부", color: "teal")
            try writer.save()
            var draft = original.draft
            draft.title = "편집"
            try CalendarEventEditing.save(draft, original: original, in: context)
            draft.title = "복제"
            try CalendarEventEditing.saveCopy(draft, in: context)
            let contents = try BackupPackageCodec.makeContents(context: ModelContext(container))
            try BackupPackageCodec.write(contents, to: file)
        }
        let restored = try PlanBaseContainerFactory.makePersistent(
            storeURL: root.appendingPathComponent("restored.store"), mode: .local
        )
        for _ in 0..<2 {
            try BackupPackageCodec.restoreMerging(BackupPackageCodec.read(from: file), into: restored.mainContext)
            let reader = ModelContext(restored)
            let rows = try reader.fetch(FetchDescriptor<CalendarEvent>())
            #expect(rows.count == 2)
            let edited = try #require(rows.first { $0.id == id })
            #expect(edited.title == "편집" && edited.note == "외부" && edited.color == "teal")
            #expect(edited.startAt == later && edited.endAt == later)
            #expect(rows.contains { $0.id != id && $0.title == "복제" && $0.startAt == day })
            let tasks = try reader.fetch(FetchDescriptor<EasyTaskCore.Task>())
            #expect(tasks.count == 1 && tasks.first?.eventId == id)
        }
    }
    @Test func overlappingFieldsConflictTogetherWithoutAPartialSave() throws {
        let (container, event) = try setup()
        let context = container.mainContext
        let original = CalendarEventEditSnapshot(event)
        var draft = original.draft
        draft.title = "내 변경"
        draft.endAt = later
        draft.color = "purple"
        draft.note = "내 메모"
        let writer = ModelContext(container)
        let remote = try #require(writer.fetch(FetchDescriptor<CalendarEvent>()).first)
        CalendarEventRules.update(remote, title: "외부", startAt: later, endAt: later, note: "메모", color: "green")
        try writer.save()
        do {
            try CalendarEventEditing.save(draft, original: original, in: context)
            Issue.record("Expected a conflict")
        } catch let conflict as CalendarEventEditConflict {
            #expect(conflict.reason == .fields([.title, .interval, .note, .color]))
            #expect(conflict.latest == CalendarEventEditSnapshot(remote).draft)
        }
        #expect(draft.title == "내 변경")
        #expect(!context.hasChanges)
        try CalendarEventEditing.saveCopy(draft, in: context)
        let rows = try ModelContext(container).fetch(FetchDescriptor<CalendarEvent>())
        #expect(rows.count == 2)
        let preserved = try #require(rows.first { $0.id == original.id })
        #expect(preserved.title == "외부" && preserved.note == "메모" && preserved.color == "green")
        let copy = try #require(rows.first { $0.id != original.id })
        #expect(copy.instanceID != original.instanceID)
        #expect(CalendarEventEditSnapshot(copy).draft == draft)
    }

    enum Disposition: CaseIterable {
        case deleted, inactive, replaced, newerActive, sameInstanceNewRow, ambiguous
    }

    @Test(arguments: Disposition.allCases)
    func unavailableRowCannotSaveOrDelete(disposition: Disposition) throws {
        let (container, event) = try setup()
        let context = container.mainContext
        let original = CalendarEventEditSnapshot(event)
        let task = EasyTaskCore.Task(title: "관련", plannedAt: day, order: 1, eventId: original.id)
        context.insert(task)
        try context.save()
        let writer = ModelContext(container)
        let old = try #require(writer.fetch(FetchDescriptor<CalendarEvent>()).first)
        let expected: CalendarEventEditConflict.Reason
        switch disposition {
        case .deleted:
            writer.delete(old)
            expected = .deleted
        case .inactive:
            old.supersededAt = Date()
            expected = .inactive
        case .replaced, .newerActive, .sameInstanceNewRow, .ambiguous:
            let same = disposition == .sameInstanceNewRow || disposition == .ambiguous
            let winner = CalendarEvent(
                id: original.id, instanceID: same ? original.instanceID : UUID(),
                title: "다른 일정", startAt: later, endAt: later, updatedAt: Date().addingTimeInterval(15)
            )
            if disposition == .replaced { old.supersededAt = Date() }
            if disposition == .sameInstanceNewRow { writer.delete(old) }
            writer.insert(winner)
            expected = disposition == .ambiguous ? .ambiguous : .replaced
        }
        try writer.save()
        var draft = original.draft
        draft.title = "내 초안"
        for deleting in [false, true] {
            do {
                if deleting {
                    try CalendarEventEditing.delete(original, in: context)
                } else {
                    try CalendarEventEditing.save(draft, original: original, in: context)
                }
                Issue.record("Expected a conflict")
            } catch let conflict as CalendarEventEditConflict {
                #expect(conflict.reason == expected)
            }
        }
        let fresh = ModelContext(container)
        let rows = try fresh.fetch(FetchDescriptor<CalendarEvent>())
        #expect(!rows.contains { $0.title == "내 초안" })
        #expect(try fresh.fetch(FetchDescriptor<EasyTaskCore.Task>()).first?.eventId == original.id)
        try CalendarEventEditing.saveCopy(draft, in: context)
        let copies = try ModelContext(container).fetch(FetchDescriptor<CalendarEvent>()).filter { $0.title == "내 초안" }
        #expect(copies.count == 1)
        #expect(copies.first?.id != original.id)
    }

    @Test func sameEditsConvergeAndUnchangedDefaultsStayNil() throws {
        let (container, event) = try setup()
        let context = container.mainContext
        let original = CalendarEventEditSnapshot(event)
        var draft = original.draft
        draft.color = CalendarEventPalette.defaultColor
        draft.title = " 합의 "
        draft.note = ""
        let future = Date().addingTimeInterval(500)
        CalendarEventRules.update(event, title: "합의", startAt: day, endAt: day, note: "초기", now: future)
        try context.save()
        try CalendarEventEditing.save(draft, original: original, in: context)
        #expect(event.title == "합의")
        #expect(event.note == nil)
        #expect(event.color == nil)
        #expect(event.updatedAt > future)
        let updated = event.updatedAt
        try CalendarEventEditing.save(draft, original: original, in: context)
        #expect(event.updatedAt == updated)
    }

    @Test func replacementDuringSaveNotificationNeverReportsSuccess() throws {
        let (container, event) = try setup()
        let context = container.mainContext
        let original = CalendarEventEditSnapshot(event)
        var draft = original.draft
        draft.title = "내 변경"
        let listener = NotificationCenter.default.addObserver(
            forName: PersistenceCommandService.dataChangedNotification, object: context, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let writer = ModelContext(container)
                writer.insert(CalendarEvent(
                    id: original.id, title: "새 대표", startAt: original.draft.startAt,
                    endAt: original.draft.endAt, updatedAt: Date().addingTimeInterval(120)
                ))
                do { try writer.save() } catch { Issue.record(error) }
            }
        }
        defer { NotificationCenter.default.removeObserver(listener) }
        do {
            try CalendarEventEditing.save(draft, original: original, in: context)
            Issue.record("A different version won the race")
        } catch let conflict as CalendarEventEditConflict {
            #expect(conflict.reason == .replaced)
            #expect(conflict.latest?.title == "새 대표")
        }
    }

    @Test func deletionChecksTheConfirmedVersionBeforeDetachingTasks() throws {
        let (container, event) = try setup()
        let context = container.mainContext
        let original = CalendarEventEditSnapshot(event)
        let task = EasyTaskCore.Task(title: "관련", plannedAt: day, order: 1, eventId: original.id)
        context.insert(task)
        event.note = "다른 메모"
        try context.save()
        #expect(throws: CalendarEventEditConflict.self) {
            try CalendarEventEditing.delete(original, in: context)
        }
        #expect(task.eventId == original.id)
        let count = try CalendarEventEditing.delete(CalendarEventEditSnapshot(event), in: context)
        #expect(count == 1)
        #expect(task.eventId == nil)
        #expect(try context.fetchCount(FetchDescriptor<CalendarEvent>()) == 0)
    }
}
