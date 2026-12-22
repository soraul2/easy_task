#if os(macOS)
import AppKit
import PlanBaseCore
import SwiftData
import SwiftUI
import Testing

private struct StartupContextProbe: View {
    @Environment(\.modelContext) private var context
    let inspect: (ModelContext) -> Void

    var body: some View {
        let _ = inspect(context)
        Color.clear.frame(width: 40, height: 40)
    }
}

@Test @MainActor
func desktopWindowsUseTheExplicitStartupContext() throws {
    _ = NSApplication.shared
    let container = try PlanBaseContainerFactory.makeInMemory()
    let screen = ModelContext(container)
    var displayed: ModelContext?
    let host = NSHostingView(rootView: StartupContextProbe { displayed = $0 }
        .planBaseStartupContext(screen))
    host.setFrameSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    let result = try #require(displayed)
    #expect(result === screen)
    #expect(result !== container.mainContext)
}

/// Exercise the actual desktop card, detail and saved-task sheet off-screen.
/// The in-memory context does not open the user's desktop store or App Group.
@Test @MainActor
func desktopBookmarkLayoutsPreserveSavedDefinitionAndDatedTask() throws {
    _ = NSApplication.shared
    let container = try PlanBaseContainerFactory.makeInMemory()
    let db = container.mainContext
    let now = Date()
    let task = Task(title: "회의 자료", plannedAt: now, order: 100, estimatedMinutes: 45)
    db.insert(task)
    try db.save()
    let buttons = SavedTaskBoardActions()
    buttons.saveAfterEditing(taskID: task.id, title: task.title, in: db)
    let source = try #require(task.savedTaskId)
    let meeting = try #require(SavedTaskCategoryService.load(in: db).first { $0.path == "업무 › 회의" })
    try SavedTaskCategoryService.assign(meeting.id, to: [source], in: db)
    let placed = try SavedTaskLibraryService.add(id: source, on: DayKey.addingDays(1, to: now), in: db)
    let card = TaskCard(
        task: DesktopTaskCardSnapshot(task: task, progress: nil),
        selectedDayKey: task.plannedDayKey, onStatusChange: { _, _ in Issue.record("Unexpected progress") },
        onRecordCompletion: { _, _ in Issue.record("Unexpected completion") },
        onTitleChange: { _, _ in Issue.record("Unexpected title change"); return false },
        onEdit: { _ in Issue.record("Unexpected edit") }, onDelete: { _ in Issue.record("Unexpected delete") },
        progressText: nil)
    try measureSheet(card.frame(width: 360).savedTaskBookmarks(
        for: [task], dayKey: task.plannedDayKey, actions: buttons), in: container)
    try measureSheet(TaskDetailSheet(task: task) { _, _ in Issue.record("Unexpected save") }, in: container)
    let library = SavedTaskLibrarySheet(selectedDate: placed.plannedAt) { _ in Issue.record("Unexpected reuse") }
    try measureSheet(library.frame(width: 920, height: 660), in: container)
    try measureSheet(library.environment(\.dynamicTypeSize, .accessibility5), in: container)

    #expect(task.id != placed.id && task.status == "todo" && placed.estimatedMinutes == 45)
    #expect(buttons.bookmark(for: task.id).isSaved)
    #expect(try SavedTaskLibraryService.load(in: db).first?.categoryPath == "업무 › 회의")
    try SavedTaskLibraryService.setSaved(taskID: placed.id, desired: false, in: db)
    let states = try SavedTaskLibraryService.bookmarks(for: [task, placed], in: db)
    #expect(states.count == 2 && states.values.allSatisfy { $0.state == .hidden })
    #expect(try db.fetchCount(FetchDescriptor<Task>()) == 2)
}

@Test @MainActor
func desktopTemplateCategoriesFitBoardAndCalendarWithoutApplyingTasks() throws {
    _ = NSApplication.shared
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let category = try #require(SavedTaskCategoryService.load(in: context).first { $0.path == "업무 › 회의" })
    let routine = try TemplateEditingService.save(original: nil, name: "주간 회의",
        drafts: [.init(title: "자료 정리", order: 100), .init(title: "회의록 공유", order: 200)],
        isFavorite: true, category: .category(category.id), in: context)
    let board = TemplateLibraryView(selectedDate: Date(), currentBoardTasks: []) { _ in
        Issue.record("Unexpected template application")
    }
    let calendar = TemplateLibraryView { _, _ in Issue.record("Unexpected date selection") }
    try measureSheet(board.frame(width: 920, height: 660), in: container)
    try measureSheet(calendar.frame(width: 560, height: 680), in: container)
    try measureSheet(board.environment(\.dynamicTypeSize, .accessibility5), in: container)
    #expect(try TemplateEditingService.snapshot(id: routine.id, in: context).categoryID == category.id)
    #expect(try SavedTaskLibraryService.load(in: context).isEmpty)
    #expect(try context.fetchCount(FetchDescriptor<Task>()) == 0)
}

/// Compiled with the app's actual editor source in an isolated local package.
/// No window, live app group, file panel or signed CloudKit container is used.
@MainActor
private func measureSheet<Content: View>(_ view: Content, in container: ModelContainer) throws {
    let host = NSHostingView(rootView: view.modelContainer(container)
        .environment(\.locale, Locale(identifier: "ko_KR")))
    let size = host.fittingSize
    try #require(size.width.isFinite && size.width > 0)
    try #require(size.height.isFinite && size.height > 0)
    host.setFrameSize(size)
    host.layoutSubtreeIfNeeded()
    try #require(host.bounds.size == size)
    try #require(host.fittingSize.width.isFinite && host.fittingSize.height.isFinite)
    try #require(host.fittingSize.width > 0 && host.fittingSize.height > 0)
}

@Test @MainActor
func desktopConflictAndTransferSheetsKeepTheDraftAndOriginal() throws {
    _ = NSApplication.shared
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let date = DayKey.startOfDay(for: Date())
    let event = CalendarEvent(title: "처음", startAt: date, endAt: date)
    context.insert(event)
    try context.save()
    let original = CalendarEventEditSnapshot(event)
    try measureSheet(EventEditorSheet(original: original) { _ in Issue.record("Unexpected delete") },
                     in: container)
    let writer = ModelContext(container)
    let remote = try #require(writer.fetch(FetchDescriptor<CalendarEvent>()).first)
    let later = DayKey.addingDays(1, to: date)
    CalendarEventRules.update(remote, title: "동기화", startAt: later, endAt: later, note: "새 메모")
    try writer.save()
    var draft = original.draft
    draft.title = "내 편집"
    do {
        try CalendarEventEditing.save(draft, original: original, in: context)
        Issue.record("A concurrent title change must require a decision")
    } catch let conflict as CalendarEventEditConflict {
        #expect(conflict.reason == .fields([.title]))
        #expect(conflict.latest?.note == "새 메모")
        try measureSheet(CalendarEventConflictView(conflict: conflict, canSave: true) {
            Issue.record("The copy action must be explicit")
        }, in: container)
    }
    try CalendarEventEditing.saveCopy(draft, in: context)
    let reader = ModelContext(container)
    let events = try reader.fetch(FetchDescriptor<CalendarEvent>())
    #expect(events.count == 2)
    #expect(events.contains { $0.title == "동기화" && $0.startAt == later && $0.note == "새 메모" })
    #expect(events.contains { $0.title == "내 편집" && $0.startAt == date && $0.id != event.id })
    try measureSheet(BackupExportOptionsView { _ in Issue.record("Unexpected export") }, in: container)
    try measureSheet(RelatedDataRecoveryView(), in: container)
    #expect(!context.hasChanges)
}
#endif
