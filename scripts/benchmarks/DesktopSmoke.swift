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
