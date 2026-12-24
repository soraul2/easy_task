import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Suite @MainActor
struct SavedTaskCompletionTests {
    typealias Library = SavedTaskLibraryService
    typealias Summary = SavedTaskCompletionSummary

    private func summaries(in context: ModelContext) async throws -> [UUID: Summary] {
        let catalog = try Library.load(in: context, includeHidden: true)
        let items = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0.draft.id) })
        return try await SavedTaskCompletionService.summaries(itemIDsBySource: items, in: context.container)
    }

    @Test func countsOnlyCompletedCopiesIncludingQuickEntryAndArchivedCards() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let today = try #require(DayKey.date(from: "2026-12-24"))
        let yesterday = DayKey.addingDays(-1, to: today)
        let original = Task(title: "산책", plannedAt: yesterday, order: 100)
        let other = Task(title: original.title, plannedAt: yesterday, order: 200)
        db.insert(original)
        db.insert(other)
        _ = try TaskCompletionUndoService.complete(original, in: db, now: yesterday)
        let source = try Library.save(taskID: original.id, in: db)
        source.quickEntryAlias = "산책"
        try Library.link(taskID: other.id, to: source.id, in: db)
        _ = try TaskCompletionUndoService.complete(other, in: db, now: yesterday)
        let a = try Library.add(id: source.id, on: yesterday, in: db)
        let b = try Library.add(input: "/산책", on: today, in: db)
        _ = try Library.add(id: source.id, on: today, in: db)
        let unused = try await summaries(in: db)
        #expect(unused.isEmpty)

        try PersistenceCommandService.perform(in: db) {
            a.title = "저녁 산책"
            try TaskLifecycleService.completeOnPlannedDays([a], in: db, now: today)
            TaskRules.archiveIfNeeded([a], todayKey: DayKey.key(for: today), now: today)
        }
        #expect(a.archivedAt != nil && a.completedDayKey == "2026-12-23")
        let afterFirst = try await summaries(in: db)
        #expect(afterFirst == [source.id: Summary(count: 1, lastDayKey: "2026-12-24")])
        _ = try TaskCompletionUndoService.complete(b, in: db, now: today.addingTimeInterval(60))
        let afterBoth = try await summaries(in: db)
        #expect(afterBoth == [source.id: Summary(count: 2, lastDayKey: "2026-12-24")])
        #expect(!db.hasChanges)
    }

    @Test func undoAndRecompletionMoveTheLastDayWithoutDoubleCounting() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let firstDay = try #require(DayKey.date(from: "2026-06-02"))
        let secondDay = DayKey.addingDays(1, to: firstDay)
        let source = try Library.create(draft: .init(title: "회의", order: 100), isFavorite: false, in: db)
        let task = try Library.add(id: source.id, on: DayKey.addingDays(-1, to: firstDay), in: db)
        try PersistenceCommandService.perform(in: db) {
            try TaskLifecycleService.bringToToday(task, in: db, now: firstDay)
        }
        let first = try #require(try TaskCompletionUndoService.complete(task, in: db, now: firstDay))
        #expect(try TaskCompletionUndoService.undo(first, in: db, now: firstDay.addingTimeInterval(1)))
        let afterUndo = try await summaries(in: db)
        #expect(afterUndo.isEmpty)

        _ = try TaskCompletionUndoService.complete(task, in: db, now: firstDay.addingTimeInterval(10))
        try PersistenceCommandService.perform(in: db) {
            try TaskLifecycleService.applyStatus(.doing, to: task, in: db, now: firstDay.addingTimeInterval(20))
        }
        let resumed = try await summaries(in: db)
        #expect(resumed[source.id] == Summary(count: 1, lastDayKey: "2026-06-02"))
        let second = try #require(try TaskCompletionUndoService.complete(task, in: db, now: secondDay))
        let repeated = try await summaries(in: db)
        #expect(repeated[source.id] == Summary(count: 1, lastDayKey: "2026-06-03"))
        #expect(try TaskCompletionUndoService.undo(second, in: db, now: secondDay.addingTimeInterval(2)))
        let restored = try await summaries(in: db)
        #expect(restored == resumed)
    }

    @Test func usesSourceAndItemIdentityThroughEditsHidingAndBackup() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let date = try #require(DayKey.date(from: "2026-11-30"))
        let draft = TemplateTaskDraft(title: "같은 이름", order: 100)
        let source = try Library.create(draft: draft, isFavorite: false, in: db)
        let other = try Library.create(draft: draft, isFavorite: false, in: db)
        let copy = try Library.add(id: source.id, on: date, in: db)
        _ = try TaskCompletionUndoService.complete(copy, in: db, now: date)
        // A card copied from another template and bookmarked later retains
        // its own original item ID. A non-nil origin by itself is insufficient.
        let unrelated = Task(title: draft.title, plannedAt: date, order: 200)
        unrelated.sourceTemplateItemId = other.savedItemId
        db.insert(unrelated)
        _ = try Library.save(taskID: unrelated.id, in: db)
        _ = try TaskCompletionUndoService.complete(unrelated, in: db, now: date)
        try Library.update(id: source.id, draft: .init(title: "새 제목", order: 100), isFavorite: true, in: db)
        _ = try Library.setSaved(taskID: copy.id, desired: false, in: db)
        let hidden = try await summaries(in: db)
        #expect(hidden == [source.id: Summary(count: 1, lastDayKey: "2026-11-30")])
        _ = try Library.setSaved(taskID: copy.id, desired: true, in: db)
        let payload = try BackupCodec.decode(BackupCodec.encode(BackupCodec.makePayload(context: db)))
        let restored = try PlanBaseContainerFactory.makeInMemory()
        try BackupCodec.replaceAll(with: payload, in: restored.mainContext)
        let restoredCounts = try await summaries(in: restored.mainContext)
        #expect(restoredCounts == hidden)
        try Library.delete(id: source.id, in: db)
        _ = try Library.setSaved(taskID: copy.id, desired: true, replacingDeleted: true, in: db)
        let replaced = try await summaries(in: db)
        #expect(replaced.isEmpty)
    }

    @Test func sharedTemplateOnlyCountsItsPinnedItemEvenAfterPlacementRemoval() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let day = try #require(DayKey.date(from: "2026-12-02"))
        let source = TaskTemplate(name: "출근")
        let item = TaskTemplateItem(templateId: source.id, title: "메일 확인", order: 100)
        db.insert(source)
        db.insert(item)
        try db.save()
        let snapshot = try TemplateEditingService.snapshot(id: source.id, in: db)
        try TemplateEditingService.save(original: snapshot, name: source.name,
            drafts: snapshot.drafts + [.init(title: "일정 확인", order: 200)], isFavorite: false, in: db)
        let drafts = try TemplateEditingService.snapshot(id: source.id, in: db).drafts
        let applied = TemplateService.applyTemplateWithPlacements(source, drafts: drafts,
            selectedDates: [day], existingTasks: [], in: db)
        try db.save()
        #expect(applied.createdTaskCount == 2)
        let cards = try db.fetch(FetchDescriptor<Task>())
        try PersistenceCommandService.perform(in: db) {
            for card in cards {
                card.templatePlacementId = nil
                try TaskLifecycleService.applyStatus(.done, to: card, in: db, now: day)
            }
        }
        let result = try await summaries(in: db)
        #expect(result == [source.id: Summary(count: 1, lastDayKey: "2026-12-02")])
    }

    @Test func inactiveAndDuplicateRowsDoNotInflateCountsOrReviveAnUndo() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let day = try #require(DayKey.date(from: "2026-06-02"))
        let source = try Library.create(draft: .init(title: "정리", order: 100), isFavorite: false, in: db)
        let a = try Library.add(id: source.id, on: day, in: db)
        let b = try Library.add(id: source.id, on: day, in: db)
        let c = try Library.add(id: source.id, on: day, in: db)
        let d = try Library.add(id: source.id, on: day, in: db)
        let duplicate = Task(id: a.id, title: a.title, plannedAt: day, order: a.order)
        duplicate.savedTaskId = source.id
        duplicate.sourceTemplateItemId = source.savedItemId
        duplicate.savedLinkUpdatedAt = a.savedLinkUpdatedAt
        db.insert(duplicate)
        func insert(_ task: Task, _ key: String, _ time: Date,
                    origin: TaskCompletionActivityOrigin = .captured, retired: Bool = false) {
            db.insert(TaskCompletionActivity(
                id: TaskActivityRules.logicalID(taskID: task.id, activityDayKey: key),
                taskId: task.id, activityDayKey: key, occurredAt: time,
                origin: origin, supersededAt: retired ? day : nil))
        }
        insert(a, "2026-06-02", day)
        insert(duplicate, "2026-06-02", day)
        insert(a, "2026-06-03", day, origin: .legacyBackfill)
        insert(b, "2026-06-02", day, retired: true)
        insert(b, "2026-06-03", day.addingTimeInterval(0.5), origin: .legacyBackfill)
        insert(b, "2026-02-30", day)
        insert(c, "2026-06-01", DayKey.addingDays(-1, to: day), origin: .legacyBackfill)
        d.supersededAt = day
        insert(d, "2026-06-04", DayKey.addingDays(2, to: day))
        try db.save()

        let result = try await summaries(in: db)
        #expect(result == [source.id: Summary(count: 2, lastDayKey: "2026-06-02")])
        #expect(try db.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 8)
        #expect(!db.hasChanges)
    }

    @Test func fileStoreReopenReadsEveryBatchAndExcludesDeletedCards() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SavedCompletion-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("local.store")
        let day = try #require(DayKey.date(from: "2026-04-03"))
        let sourceID = try autoreleasepool {
            let writer = try PlanBaseContainerFactory.makePersistent(storeURL: url, mode: .local)
            let db = writer.mainContext
            let source = Library.insertSource(draft: .init(title: "매일", order: 100), in: db)
            for index in 0..<425 {
                let card = Task(title: source.name, plannedAt: day, order: Double(index))
                card.savedTaskId = source.id
                card.sourceTemplateItemId = source.savedItemId
                card.savedLinkUpdatedAt = card.createdAt
                db.insert(card)
                for key in ["2026-04-02", "2026-04-03"] {
                    db.insert(TaskCompletionActivity(
                        id: TaskActivityRules.logicalID(taskID: card.id, activityDayKey: key),
                        taskId: card.id, activityDayKey: key, occurredAt: try #require(DayKey.date(from: key))))
                }
            }
            try db.save()
            return source.id
        }
        let store = try PlanBaseContainerFactory.makePersistent(storeURL: url, mode: .local)
        let db = store.mainContext
        let initial = try await summaries(in: db)
        #expect(initial == [sourceID: Summary(count: 425, lastDayKey: "2026-04-03")])
        let removed = try #require(db.fetch(FetchDescriptor<Task>()).first)
        try PersistenceCommandService.perform(in: db) { try TaskRules.delete(removed, from: db) }
        let remaining = try await summaries(in: db)
        #expect(remaining[sourceID]?.count == 424)
    }

    @Test func relativeDayLabelsUseTheCalendarBoundaryAndIncludeOlderYears() throws {
        let today = try #require(DayKey.date(from: "2026-01-02"))
        #expect(Summary().lastDayLabel(relativeTo: today) == nil)
        #expect(Summary(count: 2, lastDayKey: "2026-01-02").lastDayLabel(relativeTo: today) == "오늘")
        #expect(Summary(count: 2, lastDayKey: "2026-01-01").lastDayLabel(relativeTo: today) == "어제")
        #expect(Summary(count: 2, lastDayKey: "2025-12-31").lastDayLabel(relativeTo: today) == "2025년 12월 31일")
        let later = DayKey.addingDays(14, to: today)
        #expect(Summary(count: 2, lastDayKey: "2026-01-02").lastDayLabel(relativeTo: later) == "1월 2일")
    }
}
