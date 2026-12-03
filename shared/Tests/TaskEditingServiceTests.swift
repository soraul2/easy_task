import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@MainActor
private func editorValues(for task: Task, in context: ModelContext) throws
    -> (TaskEditingSnapshot, TaskEditorDraftSnapshot) {
    let items = try TaskChecklistService.items(for: task.id, in: context)
    var draft = TaskEditorDraftSnapshot(task: task)
    draft.checklist = TaskChecklistService.drafts(from: items)
    return (TaskEditingSnapshot(task: task).includingChecklist(items), draft)
}

@Test @MainActor
func taskEditingRejectsStaleNoteSaveAfterCompletionWithoutReopeningTask() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let date = try #require(DayKey.date(from: "2026-12-03"))
    let task = Task(title: "두 기기 작업", plannedAt: date, order: 100)
    context.insert(task)
    try context.save()
    let (original, initial) = try editorValues(for: task, in: context)
    var draft = initial
    draft.note = "메모만 수정한 초안"
    let completedAt = task.updatedAt.addingTimeInterval(1)
    try PersistenceCommandService.perform(in: context) {
        try TaskLifecycleService.applyStatus(.done, to: task, in: context, now: completedAt)
    }

    #expect(throws: TaskEditingService.Failure.changed) {
        try TaskEditingService.save(original: original, draft: draft, in: context)
    }
    #expect(task.status == TaskStatus.done.rawValue)
    #expect(task.completedAt == completedAt)
    #expect(task.completedDayKey == DayKey.key(for: completedAt))
    #expect(task.note == nil)
    #expect(draft.note == "메모만 수정한 초안")
}

@Test @MainActor
func taskEditingRejectsStaleDateAndChecklistChangesWithoutDeletingImportedItems() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let date = try #require(DayKey.date(from: "2026-12-03"))
    let task = Task(title: "이월할 작업", plannedAt: date, order: 100)
    let existing = TaskChecklistItem(taskId: task.id, title: "기존 항목", order: 100)
    context.insert(task)
    context.insert(existing)
    try context.save()
    let (original, initial) = try editorValues(for: task, in: context)
    let parentUpdatedAt = task.updatedAt
    var draft = initial
    draft.note = "작성 중인 메모"
    let addedElsewhere = TaskChecklistItem(taskId: task.id, title: "다른 기기에서 추가", order: 200)
    try PersistenceCommandService.perform(in: context) { context.insert(addedElsewhere) }
    // A child-only save need not change its parent's updatedAt.
    #expect(task.updatedAt == parentUpdatedAt)
    #expect(throws: TaskEditingService.Failure.changed) {
        try TaskEditingService.save(original: original, draft: draft, in: context)
    }
    #expect(try TaskChecklistService.items(for: task.id, in: context).map(\.id) == [existing.id, addedElsewhere.id])
    #expect(task.note == nil)

    let (afterImport, nextDraft) = try editorValues(for: task, in: context)
    let movedDate = DayKey.addingDays(1, to: date)
    try PersistenceCommandService.perform(in: context) { TaskRules.move(task, to: movedDate) }
    #expect(throws: TaskEditingService.Failure.changed) {
        try TaskEditingService.save(original: afterImport, draft: nextDraft, in: context)
    }
    #expect(task.plannedDayKey == DayKey.key(for: movedDate))
    #expect(draft.note == "작성 중인 메모")
}

@Test @MainActor
func taskEditingRejectsChecklistToggleAndDeletionEvenWithoutParentTimestampChange() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let task = Task(title: "체크리스트", plannedAt: Date(), order: 100)
    let item = TaskChecklistItem(taskId: task.id, title: "완료할 항목", order: 100)
    context.insert(task)
    context.insert(item)
    try context.save()
    let (original, draft) = try editorValues(for: task, in: context)
    try PersistenceCommandService.perform(in: context) {
        TaskChecklistService.setCompletion(true, for: item)
    }
    #expect(throws: TaskEditingService.Failure.changed) {
        try TaskEditingService.save(original: original, draft: draft, in: context)
    }
    #expect(item.isCompleted)
    let (afterToggle, nextDraft) = try editorValues(for: task, in: context)
    try PersistenceCommandService.perform(in: context) { context.delete(item) }
    #expect(throws: TaskEditingService.Failure.changed) {
        try TaskEditingService.save(original: afterToggle, draft: nextDraft, in: context)
    }
    #expect(try TaskChecklistService.items(for: task.id, in: context).isEmpty)
}

@Test @MainActor
func taskEditingResolvesCurrentRepresentativeAndNeverMutatesSupersededOriginal() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let task = Task(title: "이전 물리 레코드", plannedAt: Date(), order: 100)
    context.insert(task)
    try context.save()
    let (original, draft) = try editorValues(for: task, in: context)
    let newer = task.updatedAt.addingTimeInterval(1)
    let replacement = Task(id: task.id, title: "최신 대표", status: .done,
        plannedAt: task.plannedAt, order: 200, updatedAt: newer)
    try PersistenceCommandService.perform(in: context) {
        task.supersededAt = newer
        context.insert(replacement)
    }
    #expect(throws: TaskEditingService.Failure.changed) {
        try TaskEditingService.save(original: original, draft: draft, in: context)
    }
    #expect(task.title == "이전 물리 레코드")
    #expect(task.supersededAt == newer)
    #expect(replacement.title == "최신 대표")
    #expect(replacement.status == TaskStatus.done.rawValue)
    try PersistenceCommandService.perform(in: context) { context.delete(replacement) }
    #expect(throws: TaskEditingService.Failure.unavailable) {
        try TaskEditingService.save(original: original, draft: draft, in: context)
    }
}

private enum TaskEditingTestFailure: Error { case save }

@Test @MainActor
func taskEditingAtomicSaveRollsBackAndRetriesSameDraftIncludingPendingChecklistInput() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let date = try #require(DayKey.date(from: "2026-12-03"))
    let task = Task(title: "원본", plannedAt: date, order: 100)
    context.insert(task)
    try context.save()
    let (original, initial) = try editorValues(for: task, in: context)
    var draft = initial
    draft.title = "  수정한 제목  "
    draft.note = "  메모  "
    draft.status = .doing
    draft.plannedDate = DayKey.addingDays(1, to: date)
    draft.tagsText = " 업무, 업무, , 생활 "
    draft.pendingChecklistTitle = "  마지막 입력  "
    #expect(throws: TaskEditingTestFailure.self) {
        try TaskEditingService.save(original: original, draft: draft, in: context) {
            throw TaskEditingTestFailure.save
        }
    }
    #expect(task.title == "원본")
    #expect(task.status == TaskStatus.todo.rawValue)
    #expect(task.plannedDayKey == DayKey.key(for: date))
    #expect(try TaskChecklistService.items(for: task.id, in: context).isEmpty)
    #expect(draft.pendingChecklistTitle == "  마지막 입력  ")

    let saved = try TaskEditingService.save(original: original, draft: draft, in: context)
    #expect(saved.title == "수정한 제목")
    #expect(saved.note == "메모")
    #expect(saved.status == TaskStatus.doing.rawValue)
    #expect(saved.tags == ["업무", "생활"])
    #expect(saved.plannedDayKey == DayKey.key(for: draft.plannedDate))
    #expect(try TaskChecklistService.items(for: task.id, in: context).map(\.title) == ["마지막 입력"])
    #expect(try context.fetch(FetchDescriptor<TaskProgressEvent>()).count == 1)
}

@Test @MainActor
func taskEditingRequiresChecklistBaselineAndPreservesMacReminder() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let reminder = TaskReminderRules.normalizedDate(Date().addingTimeInterval(3600))
    let task = Task(title: "알림", plannedAt: Date(), order: 100, reminderAt: reminder)
    context.insert(task)
    try context.save()
    var draft = TaskEditorDraftSnapshot(task: task)
    draft.note = "Mac 메모"
    #expect(throws: TaskEditingService.Failure.checklistNotLoaded) {
        try TaskEditingService.save(original: TaskEditingSnapshot(task: task), draft: draft, in: context)
    }
    let original = TaskEditingSnapshot(task: task).includingChecklist([])
    draft.reminderAt = nil
    try TaskEditingService.save(original: original, draft: draft, updatesReminder: false, in: context)
    #expect(task.reminderAt == reminder)
    #expect(task.note == "Mac 메모")
}

@Test @MainActor
func taskEditingRechecksEditedReminderBeforeWritingAnything() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let task = Task(title: "알림 변경", plannedAt: Date(), order: 100)
    context.insert(task)
    try context.save()
    let (original, initial) = try editorValues(for: task, in: context)
    var draft = initial
    draft.title = "저장되면 안 되는 제목"
    draft.reminderAt = task.updatedAt.addingTimeInterval(-60)
    #expect(throws: TaskEditingService.Failure.reminderExpired) {
        try TaskEditingService.save(original: original, draft: draft, requiresFutureReminder: true,
            in: context, now: task.updatedAt)
    }
    #expect(task.title == "알림 변경")
    #expect(task.reminderAt == nil)
}

@Test @MainActor
func taskEditingPreservesSavedTaskEstimateCompatibility() throws {
    for value in [0, 1441, Int.max] {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let saved = try SavedTaskLibraryService.create(
            draft: TemplateTaskDraft(title: "저장한 작업", estimatedMinutes: value, order: 100),
            isFavorite: false, in: context)
        let task = try SavedTaskLibraryService.add(id: saved.id, on: Date(), in: context)
        let (original, initial) = try editorValues(for: task, in: context)
        var draft = initial
        draft.note = "예상 시간을 바꾸지 않고 메모만 수정"
        try TaskEditingService.save(original: original, draft: draft, in: context)
        #expect(task.estimatedMinutes == value)
        #expect(task.note == draft.note)
    }
}
