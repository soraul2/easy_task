import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Suite @MainActor
struct TemplateQuickEntryTests {
    typealias Editor = TemplateEditingService
    typealias Library = SavedTaskLibraryService

    private func morning(alias: String? = "/아침", in db: ModelContext) throws -> TaskTemplate {
        try Editor.save(original: nil, name: "하루 시작", drafts: [
            .init(title: "산책", note: "공원", tags: ["건강"], estimatedMinutes: 30,
                  checklistTitles: ["물 챙기기", "스트레칭"], order: 100),
            .init(title: "뉴스 읽기", order: 200)
        ], isFavorite: false, quickEntryAlias: alias, in: db)
    }

    @Test func exactAliasPlacesWholeRoutineOnSelectedDayWithoutChangingSavedLibrary() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let template = try morning(in: db)
        let date = try #require(DayKey.date(from: "2027-01-04")).addingTimeInterval(36000)
        let controller = SavedTaskQuickEntryController()
        controller.update("/아", in: db)
        #expect(controller.suggestions.map(\.id) == [template.id])
        #expect(controller.suggestions.first?.routineItemCount == 2)
        #expect(controller.suggestions.first?.draft.title == "하루 시작")
        #expect(controller.submit(input: "/아", on: date, in: db) == nil)
        #expect(controller.input == "/아" && controller.failure != nil)
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 0)
        guard case .routine("하루 시작", 2, 0) = controller.submit(input: " /아침 ", on: date, in: db)
        else { Issue.record("Expected a two-task placement"); return }
        #expect(!controller.isPresented && controller.input.isEmpty && controller.failure == nil)
        let placements = try db.fetch(FetchDescriptor<TemplatePlacement>())
        #expect(placements.count == 1)
        let placement = try #require(placements.first)
        #expect(placement.dayKey == "2027-01-04" && placement.sourceTemplateId == template.id)
        let tasks = try db.fetch(FetchDescriptor<Task>(sortBy: [SortDescriptor(\.order)]))
        #expect(tasks.map(\.title) == ["산책", "뉴스 읽기"])
        #expect(tasks.allSatisfy { $0.templatePlacementId == placement.id && $0.savedTaskId == nil &&
            $0.sourceTemplateItemId != nil && $0.plannedDayKey == placement.dayKey && $0.status == TaskStatus.todo.rawValue })
        let first = try #require(tasks.first)
        #expect(first.tags == ["건강"] && first.note == "공원" && first.estimatedMinutes == 30)
        let checks = try TaskChecklistService.items(for: first.id, in: db)
        #expect(checks.count == 2 && checks.allSatisfy { !$0.isCompleted })
        #expect(try Library.load(in: db).isEmpty)
        #expect(try TemplateListRules.filterAndSort([template], items: db.fetch(FetchDescriptor<TaskTemplateItem>()),
                                                    query: "/아침").map(\.id) == [template.id])
        #expect(try DataIntegrityService.reconcile(context: db) == .noChanges)
    }

    @Test func skipsOnlySameDayDuplicatesAndNeverCreatesEmptyPlacements() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let template = try morning(in: db)
        let date = try #require(DayKey.date(from: "2027-01-04"))
        db.insert(Task(title: " 산책 ", plannedAt: date, order: 100))
        try db.save()
        let controller = SavedTaskQuickEntryController()
        controller.update("/하루", in: db)
        #expect(controller.moveSelection(by: 1))
        #expect(controller.highlightedID == template.id)
        guard case .routine(_, 1, 1) = controller.submit(input: "/하루", on: date, in: db),
              case .routine(_, 0, 2) = controller.submit(input: "/아침", on: date, in: db)
        else { Issue.record("Wrong duplicate count"); return }
        #expect(try db.fetchCount(FetchDescriptor<TemplatePlacement>()) == 1)
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 2)
        let otherDay = DayKey.addingDays(1, to: date)
        guard case .routine(_, 2, 0) = controller.submit(input: "/아", selectedID: template.id, on: otherDay, in: db)
        else { Issue.record("Expected explicit selection to apply to another day"); return }
        #expect(try db.fetchCount(FetchDescriptor<TemplatePlacement>()) == 2)
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 4)
    }

    @Test func bothEditorsRejectConflictsAndCloudCollisionRequiresASelection() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let saved = try Library.create(draft: .init(title: "아침 식사", order: 100), isFavorite: true,
                                       quickEntryAlias: "START", in: db)
        #expect(throws: SavedTaskShortcutRules.Failure.self) { try morning(alias: "/Start", in: db) }
        #expect(throws: SavedTaskShortcutRules.Failure.self) { try morning(alias: "공백 불가", in: db) }
        #expect(try db.fetchCount(FetchDescriptor<TaskTemplate>()) == 1)
        let template = try morning(in: db)
        #expect(throws: SavedTaskShortcutRules.Failure.self) {
            try Library.create(draft: .init(title: "추가", order: 100), isFavorite: false,
                               quickEntryAlias: "/아침", in: db)
        }
        let controller = SavedTaskQuickEntryController()
        controller.update("/아침", in: db)
        #expect(controller.suggestions.first?.id == template.id)
        saved.quickEntryAlias = "아침"
        try db.save()
        #expect(controller.submit(input: "/아침", on: Date(), in: db) == nil)
        #expect(controller.suggestions.count == 2 && controller.input == "/아침")
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 0)
        guard case .task(let task) = controller.submit(input: "/아침", selectedID: saved.id, on: Date(), in: db)
        else { Issue.record("Explicit saved choice should still create one task"); return }
        #expect(task.savedTaskId == saved.id && task.templatePlacementId == nil)
    }

    @Test func reassignedAliasCannotSilentlyChangeASingleTaskIntoSeveral() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let task = try Library.create(draft: .init(title: "차 끓이기", order: 100), isFavorite: false,
                                      quickEntryAlias: "아침", in: db)
        let routine = try morning(alias: "시작", in: db)
        let controller = SavedTaskQuickEntryController()
        controller.update("/아침", in: db)
        #expect(controller.suggestions.map(\.id) == [task.id])
        task.quickEntryAlias = "차"
        routine.quickEntryAlias = "아침"
        try db.save()
        #expect(controller.submit(input: "/아침", on: Date(), in: db) == nil)
        #expect(controller.suggestions.map(\.id) == [routine.id])
        #expect(controller.failure != nil && controller.input == "/아침")
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 0)
        guard case .routine(_, 2, 0) = controller.submit(input: "/아침", on: Date(), in: db)
        else { Issue.record("Retry should use the refreshed choice"); return }
    }

    @Test func invalidRoutineNeverPartiallyPlacesTasksOrChecklists() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let routine = try morning(in: db)
        let items = try db.fetch(FetchDescriptor<TaskTemplateItem>(sortBy: [SortDescriptor(\.order)]))
        let last = try #require(items.last)
        last.title = " "
        try db.save()
        let controller = SavedTaskQuickEntryController()
        controller.update("/아침", in: db)
        #expect(controller.submit(input: "/아침", on: Date(), in: db) == nil)
        #expect(controller.input == "/아침" && controller.failure != nil)
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 0)
        #expect(try db.fetchCount(FetchDescriptor<TemplatePlacement>()) == 0)
        #expect(try db.fetchCount(FetchDescriptor<TaskChecklistItem>()) == 0)
        #expect(try Editor.snapshot(id: routine.id, in: db).drafts.count == 2)
    }

    @Test func aliasOnlyEditClearCopyAndDeletedSuggestionRespectIdentity() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let template = try morning(alias: nil, in: db)
        let original = try Editor.snapshot(id: template.id, in: db)
        let controller = SavedTaskQuickEntryController()
        controller.update("/", in: db)
        #expect(controller.suggestions.isEmpty)
        try Editor.save(original: original, name: original.name, drafts: original.drafts,
                        isFavorite: false, quickEntryAlias: " /Morning ", in: db)
        let changed = try Editor.snapshot(id: template.id, in: db)
        #expect(changed.quickEntryAlias == "morning" && changed.itemUpdates == original.itemUpdates)
        let copy = try Editor.save(original: nil, name: "복사본", drafts: original.drafts, isFavorite: false, in: db)
        #expect(copy.quickEntryAlias == nil)
        #expect(throws: Editor.Failure.changed) {
            try Editor.save(original: original, name: "덮어쓰기", drafts: original.drafts, isFavorite: false, in: db)
        }
        controller.refresh(in: db)
        #expect(controller.suggestions.map(\.id) == [template.id])
        try Editor.save(original: changed, name: changed.name, drafts: changed.drafts,
                        isFavorite: false, quickEntryAlias: "", in: db)
        #expect(controller.submit(input: "/morning", selectedID: template.id, on: Date(), in: db) == nil)
        #expect(controller.suggestions.isEmpty && controller.failure != nil)
        let again = try morning(in: db)
        let id = again.id
        controller.update("", in: db)
        controller.update("/아침", in: db)
        #expect(controller.suggestions.first?.id == id)
        try Editor.delete(id: id, in: db)
        #expect(controller.submit(input: "/아침", selectedID: id, on: Date(), in: db) == nil)
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 0)
    }

    @Test func legacyPinnedShortcutNeverAppliesTheWholeRoutine() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let legacy = TaskTemplate(name: "예전 묶음", quickEntryAlias: "원본")
        db.insert(legacy)
        db.insert(TaskTemplateItem(templateId: legacy.id, title: "원본 작업", order: 100))
        try db.save()
        let snapshot = try Editor.snapshot(id: legacy.id, in: db)
        #expect(!snapshot.canSetRoutineAlias)
        #expect(throws: Editor.Failure.changed) {
            try Editor.save(original: snapshot, name: snapshot.name, drafts: snapshot.drafts, isFavorite: false,
                            quickEntryAlias: "바꾸기", in: db)
        }
        try Editor.save(original: snapshot, name: snapshot.name, drafts: snapshot.drafts + [.init(title: "둘", order: 200)],
                        isFavorite: false, in: db)
        let controller = SavedTaskQuickEntryController()
        controller.update("/원본", in: db)
        #expect(controller.suggestions.first?.routineItemCount == nil)
        guard case .task(let task) = controller.submit(input: "/원본", on: Date(), in: db)
        else { Issue.record("Saved task alias should stay pinned"); return }
        #expect(task.title == "원본 작업" && task.savedTaskId == legacy.id)
        #expect(try db.fetchCount(FetchDescriptor<TemplatePlacement>()) == 0)
    }

    @Test func reopenedSingleItemRoutineAndSavedTaskKeepDistinctLinks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("aliases.store")
        let date = try #require(DayKey.date(from: "2027-01-04"))
        let (routineID, savedID) = try autoreleasepool {
            let container = try PlanBaseContainerFactory.makePersistent(storeURL: store, mode: .local)
            let db = container.mainContext
            let routine = try Editor.save(original: nil, name: "기상 후", drafts: [
                .init(title: "창문 열기", order: 100)
            ], isFavorite: false, quickEntryAlias: "아침", in: db)
            let saved = try Library.create(draft: .init(title: "물 마시기", order: 100),
                                           isFavorite: false, quickEntryAlias: "물", in: db)
            return (routine.id, saved.id)
        }
        try autoreleasepool {
            let container = try PlanBaseContainerFactory.makePersistent(storeURL: store, mode: .local)
            let db = container.mainContext
            _ = try DataIntegrityService.reconcile(context: db)
            #expect(try Library.load(in: db).map(\.id) == [savedID])
            let controller = SavedTaskQuickEntryController()
            guard case .routine("기상 후", 1, 0) = controller.submit(input: "/아침", on: date, in: db),
                  case .task = controller.submit(input: "/물", on: date, in: db)
            else { Issue.record("다시 연 보관함의 입력어 종류가 달라졌습니다."); return }
        }
        let container = try PlanBaseContainerFactory.makePersistent(storeURL: store, mode: .local)
        let db = container.mainContext
        let tasks = try BoundedQueryService.tasks(from: DayKey.key(for: date), through: DayKey.key(for: date), in: db)
        #expect(tasks.count == 2)
        let first = try #require(tasks.first { $0.title == "창문 열기" })
        let second = try #require(tasks.first { $0.title == "물 마시기" })
        let placement = try #require(db.fetch(FetchDescriptor<TemplatePlacement>()).first)
        #expect(placement.sourceTemplateId == routineID)
        #expect(first.templatePlacementId == placement.id && first.savedTaskId == nil)
        #expect(second.templatePlacementId == nil && second.savedTaskId == savedID)
    }

    @Test func restoringAHiddenTaskCannotStealARoutineShortcut() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let saved = try Library.create(draft: .init(title: "물 마시기", order: 100), isFavorite: false,
                                       quickEntryAlias: "아침", in: db)
        try Library.setListed(id: saved.id, desired: false, expectedVersion: saved.listingUpdatedAt, in: db)
        let routine = try morning(in: db)
        let version = saved.listingUpdatedAt
        #expect(throws: SavedTaskShortcutRules.Failure.self) {
            try Library.setListed(id: saved.id, desired: true, expectedVersion: version, in: db)
        }
        #expect(saved.listing == .hidden)
        try Library.setListed(id: saved.id, desired: true, expectedVersion: version,
                              clearingConflictingAlias: "아침", in: db)
        #expect(saved.listing == .listed && saved.quickEntryAlias == nil)
        #expect(try Library.submissionTemplateID(input: "/아침", selectedID: nil, in: db) == routine.id)
    }

    @Test func libraryErrorsUseKoreanGuidanceAndKeepValidationDetails() {
        let duplicate = SavedTaskShortcutRules.Failure.duplicateAlias("아침")
        #expect(Library.message(for: duplicate).contains("/아침"))
        let conflict = SavedTaskShortcutRules.restoreConflictMessage("/아침")
        #expect(conflict.contains("작업 묶음") && conflict.contains("‘/아침’"))
        #expect(Library.message(for: CocoaError(.fileWriteOutOfSpace)).contains("저장 공간"))
        let system = NSError(domain: "LocalTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "internal path"])
        #expect(Library.message(for: system, fallback: "다시 시도해 주세요.") == "다시 시도해 주세요.")
    }

    @Test func shortcutSurvivesBackupAndRestoreWithTheCurrentSchema() throws {
        let source = try PlanBaseContainerFactory.makeInMemory()
        let template = try morning(in: source.mainContext)
        let package = try BackupPackageCodec.makeContents(context: source.mainContext)
        let target = try PlanBaseContainerFactory.makeInMemory()
        let db = target.mainContext
        _ = try BackupPackageCodec.restoreMerging(package, into: db)
        let restored = try Editor.snapshot(id: template.id, in: db)
        #expect(restored.quickEntryAlias == "아침")
        guard case .routine(_, 2, 0) = SavedTaskQuickEntryController().submit(input: "/아침", on: Date(), in: db)
        else { Issue.record("Expected restored alias to place tasks"); return }
    }
}
