import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Suite @MainActor
struct SavedTaskBookmarkTests {
    typealias Library = SavedTaskLibraryService
    typealias Categories = SavedTaskCategoryService

    @Test func targetStateIsIdempotentAndSharedButExecutionIsIndependent() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let card = Task(title: "회의", plannedAt: Date(), order: 100, tags: ["주간"])
        db.insert(card)
        let timestamp = card.updatedAt
        let original = try Library.setSaved(taskID: card.id, desired: true, expected: .init(.unsaved), in: db)
        let again = try Library.setSaved(taskID: card.id, desired: true, expected: .init(.unsaved), in: db)
        #expect(original.id == again.id && card.savedTaskId == original.id)
        #expect(card.updatedAt == timestamp && card.sourceTemplateItemId == nil)
        original.quickEntryAlias = "주간"
        try db.save()
        let future = DayKey.addingDays(3, to: Date())
        let a = try Library.add(input: "/주간", on: future, in: db)
        let b = try Library.add(id: original.id, on: future, in: db)
        #expect(a.id != b.id && a.savedTaskId == b.savedTaskId && b.savedTaskId == original.id)
        #expect(a.sourceTemplateItemId == original.savedItemId && b.sourceTemplateItemId == original.savedItemId)
        #expect(a.plannedDayKey == DayKey.key(for: future))
        let before = try Library.bookmark(taskID: b.id, in: db)
        try Library.setSaved(taskID: b.id, desired: false, expected: before, in: db)
        let stamps = try Library.bookmarks(for: [a, b, card], in: db)
        #expect(stamps.count == 3 && stamps.values.allSatisfy { $0.state == .hidden })
        #expect(try Library.load(in: db).isEmpty)
        #expect(throws: (any Error).self) { _ = try Library.add(input: "/주간", on: future, in: db) }
        #expect(throws: Library.Failure.self) {
            try Library.setListed(id: original.id, desired: true, expectedVersion: before.version, in: db)
        }
        try Library.setListed(id: original.id, desired: true, expectedVersion: stamps[a.id]?.version, in: db)
        #expect(try Library.load(in: db).count == 1)
        #expect(card.updatedAt == timestamp && a.tags == ["주간"])
    }

    @Test func originalsNeverInferredByNameAndRemovalRequiresExplicitResave() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let card = Task(title: "산책", plannedAt: Date(), order: 100)
        let other = Task(title: "산책", plannedAt: Date(), order: 200)
        db.insert(card)
        db.insert(other)
        let source = try Library.save(taskID: card.id, in: db)
        let id = source.id
        #expect(try Library.bookmark(taskID: other.id, in: db).state == .unsaved)
        try Library.link(taskID: other.id, to: id, in: db)
        try Library.delete(id: id, in: db)
        let removed = try Library.bookmark(taskID: card.id, in: db)
        #expect(removed.state == .removed && other.savedTaskId == id)
        #expect(throws: Library.Failure.self) { _ = try Library.save(taskID: card.id, in: db) }
        let new = try Library.setSaved(taskID: card.id, desired: true, expected: removed, replacingDeleted: true, in: db)
        #expect(new.id != id && card.savedTaskId == new.id && other.savedTaskId == id)
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 2)
    }

    @Test func missingParentDoesNotUnlinkOrEnableSecondSave() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let card = Task(title: "계획", plannedAt: Date(), order: 100)
        let id = UUID()
        card.savedTaskId = id
        card.savedLinkUpdatedAt = Date()
        db.insert(card)
        try db.save()
        try DataIntegrityService.reconcile(context: db)
        #expect(try Library.bookmark(taskID: card.id, in: db).state == .pending)
        #expect(throws: Library.Failure.self) { _ = try Library.save(taskID: card.id, in: db) }
        #expect(throws: BackupPackageError.pendingReferences) { _ = try BackupCodec.makePayload(context: db) }
        #expect(card.savedTaskId == id)
        db.insert(TaskTemplate(id: id, name: "다른 제목"))
        db.insert(TaskTemplateItem(templateId: id, title: "다른 제목", order: 1))
        try db.save()
        #expect(try Library.bookmark(taskID: card.id, in: db).state == .saved)
    }

    @Test func staleShortcutSuggestionDoesNotFollowAReplacementWithTheSameTitle() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let source = TaskTemplate(name: "준비", quickEntryAlias: "회의")
        let first = TaskTemplateItem(templateId: source.id, title: "안건 준비", order: 100)
        db.insert(source)
        db.insert(first)
        try db.save()
        let controller = SavedTaskQuickEntryController()
        controller.update("/회의", in: db)
        #expect(controller.suggestions.first?.draft.id == first.id)
        db.delete(first)
        let replacement = TaskTemplateItem(templateId: source.id, title: "안건 준비", order: 100)
        db.insert(replacement)
        try db.save()
        #expect(controller.add(input: "/회의", selectedID: source.id, on: Date(), in: db) == nil)
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 0)
        #expect(controller.suggestions.first?.draft.id == replacement.id)
        let selected = try #require(controller.add(input: "/회의", selectedID: source.id, on: Date(), in: db))
        #expect(selected.sourceTemplateItemId == replacement.id && selected.savedTaskId == source.id)
    }

    @Test func categoryPresetsAreLazyAndBulkMoveIncludesHiddenSources() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let options = try Categories.load(in: db)
        let office = try #require(options.first { $0.name == "업무" })
        let meetings = try #require(options.first { $0.name == "회의" })
        let life = try #require(options.first { $0.name == "일상" })
        #expect(try db.fetchCount(FetchDescriptor<SavedTaskCategory>()) == 0)
        let a = try Library.create(draft: .init(title: "자료 준비", checklistTitles: ["파일 열기"], order: 1),
                                   isFavorite: true, quickEntryAlias: "자료", in: db)
        let b = try Library.create(draft: .init(title: "공지", order: 1), isFavorite: false, in: db)
        try Categories.assign(meetings.id, to: [a.id, b.id], in: db)
        #expect(try db.fetchCount(FetchDescriptor<SavedTaskCategory>()) == 2)
        let entries = try Library.load(in: db)
        #expect(Library.filter(entries, query: "회의", category: .category(office.id)).count == 2)
        #expect(Library.filter(entries, query: "파일", favoritesOnly: true, category: .category(office.id)).first?.id == a.id)
        #expect(Library.filter(entries, query: "자료", category: .category(life.id)).isEmpty)
        #expect(throws: (any Error).self) { try Categories.assign(nil, to: [a.id, UUID()], in: db) }
        #expect(a.categoryId == meetings.id)
        try Library.setListed(id: b.id, desired: false, expectedVersion: b.listingUpdatedAt, in: db)
        let current = try Categories.load(in: db)
        let updatedOffice = try #require(current.first { $0.id == office.id })
        let impact = Categories.impact(of: office.id, in: current)
        #expect(impact.count == 4)
        #expect(throws: Categories.Failure.self) {
            try Categories.remove(updatedOffice, movingTo: meetings.id, expectedIDs: impact, in: db)
        }
        try Categories.remove(updatedOffice, movingTo: life.id, expectedIDs: impact, in: db)
        #expect(a.categoryId == life.id && b.categoryId == life.id && b.listing == .hidden)
        #expect(try Categories.load(in: db).allSatisfy { !impact.contains($0.id) })
        a.categoryId = meetings.id
        try DataIntegrityService.reconcile(context: db)
        #expect(a.categoryId == life.id)
        #expect(try DataIntegrityService.reconcile(context: db) == .noChanges)
        _ = try BackupCodec.makePayload(context: db)
    }

    @Test func categoryValidationRejectsDeepMovesCyclesDuplicatesAndStaleRemoval() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let a = try Categories.save(name: "집", parentID: nil, in: db)
        let b = try Categories.save(name: "책상", parentID: a, in: db)
        let list = try Categories.load(in: db)
        let first = try #require(list.first { $0.id == a })
        #expect(throws: Categories.Failure.self) { _ = try Categories.save(name: " 책상 ", parentID: a, in: db) }
        #expect(throws: Categories.Failure.self) { _ = try Categories.save(name: "   ", parentID: nil, in: db) }
        #expect(throws: Categories.Failure.self) { _ = try Categories.save(name: "노트", parentID: b, in: db) }
        #expect(throws: Categories.Failure.self) { _ = try Categories.save(original: first, name: "집", parentID: b, in: db) }
        _ = try Categories.save(name: "방", parentID: a, in: db)
        #expect(throws: Categories.Failure.self) {
            try Categories.remove(first, movingTo: nil, expectedIDs: [a, b], in: db)
        }
        #expect(try Categories.save(original: first, name: "거실", parentID: nil, in: db) == a)
        #expect(try Categories.load(in: db).first { $0.id == b }?.path == "거실 › 책상")
    }

    @Test func categoryArrivingBeforeItsParentCanBeFoundAndRepairedWithoutLosingTheLink() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let source = try Library.create(draft: .init(title: "산책", order: 100), isFavorite: false, in: db)
        let parent = UUID()
        let child = SavedTaskCategory(name: "공원", parentId: parent)
        db.insert(child)
        source.assignCategory(child.id, at: Date())
        try db.save()
        try DataIntegrityService.reconcile(context: db)
        let pending = try #require(Library.load(in: db).first)
        #expect(pending.categoryID == child.id && pending.categoryLabel.contains("분류 확인 중"))
        #expect(try Categories.load(in: db).first { $0.id == child.id }?.needsReview == true)
        let untouched = Task(title: "  기록  ", plannedAt: Date(), order: 1)
        db.insert(untouched)
        let prior = untouched.title
        #expect(throws: BackupPackageError.pendingReferences) { _ = try BackupCodec.makePayload(context: db) }
        #expect(untouched.title == prior && db.hasChanges && source.categoryId == child.id)
        db.insert(SavedTaskCategory(id: parent, name: "산책길"))
        try db.save()
        try DataIntegrityService.reconcile(context: db)
        #expect(try Library.load(in: db).first?.categoryLabel == "산책길 › 공원")
        #expect(try BackupCodec.makePayload(context: db).savedTaskCategories?.count == 2)
    }

    @Test func cyclicCategoryImportsRemainVisibleUntilExplicitRepair() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let a = SavedTaskCategory(name: "독서회")
        let b = SavedTaskCategory(name: "토론", parentId: a.id)
        a.parentId = b.id
        db.insert(a)
        db.insert(b)
        try db.save()
        let stale = try Categories.load(in: db).filter(\.needsReview)
        #expect(stale.count == 2)
        #expect(throws: Categories.Failure.self) {
            _ = try Library.create(draft: .init(title: "발제", order: 100), isFavorite: false, categoryID: b.id, in: db)
        }
        let original = try #require(stale.first { $0.id == a.id })
        try Categories.save(original: original, name: "독서회", parentID: nil, in: db)
        let current = try Categories.load(in: db)
        #expect(current.filter(\.needsReview).isEmpty)
        #expect(current.first { $0.id == b.id }?.path == "독서회 › 토론")
        #expect(try Library.load(in: db).isEmpty)
        _ = try BackupCodec.makePayload(context: db)
    }

    @Test func explicitUnclassificationAndCategoryRemovalSurviveStaleBackupMerge() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let a = try Categories.save(name: "일정", parentID: nil, in: db)
        let b = try Categories.save(name: "운영", parentID: nil, in: db)
        let source = try Library.create(draft: .init(title: "발표 준비", order: 100), isFavorite: false, categoryID: a, in: db)
        let card = try Library.add(id: source.id, on: Date(), in: db)
        let early = try BackupPackageCodec.makeContents(context: db)
        let deleted = try #require(Categories.load(in: db).first { $0.id == a })
        try Categories.remove(deleted, movingTo: b, expectedIDs: [a], expectedSourceIDs: [source.id], in: db)
        let moved = try BackupPackageCodec.makeContents(context: db)
        try Categories.assign(nil, to: [source.id], in: db)
        let latest = try BackupPackageCodec.makeContents(context: db)
        let other = try PlanBaseContainerFactory.makeInMemory()
        let target = other.mainContext
        for package in [moved, early, latest, early, moved] {
            try BackupPackageCodec.restoreMerging(package, into: target)
        }
        let entry = try #require(Library.load(in: target).first)
        #expect(entry.categoryID == nil && entry.categoryVersion != nil)
        #expect(try !Categories.load(in: target).contains { $0.id == a })
        #expect(try Library.bookmark(taskID: card.id, in: target).sourceID == source.id)
        _ = try BackupCodec.makePayload(context: target)
    }

    @Test func legacySharedRoutinePinsOriginalItemAcrossEdits() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let template = TaskTemplate(name: "아침")
        let first = TaskTemplateItem(templateId: template.id, title: "1", order: 1)
        db.insert(template)
        db.insert(first)
        try db.save()
        let original = try TemplateEditingService.snapshot(id: template.id, in: db)
        try TemplateEditingService.save(original: original, name: template.name,
            drafts: [.init(title: "2", order: 1)] + original.drafts, isFavorite: false, in: db)
        let current = try TemplateEditingService.snapshot(id: template.id, in: db)
        #expect(current.savedItemID == first.id)
        #expect(try Library.load(in: db).first?.draft.id == first.id)
        let result = TemplateService.applyTemplateWithPlacements(template, drafts: current.drafts,
            selectedDates: [Date()], existingTasks: [], in: db)
        try db.save()
        #expect(result.createdTaskCount == 2)
        let cards = try db.fetch(FetchDescriptor<Task>())
        let linked = try #require(cards.first { $0.savedTaskId == template.id })
        let unlinked = try #require(cards.first { $0.savedTaskId == nil })
        let provenance = unlinked.sourceTemplateItemId
        #expect(linked.sourceTemplateItemId == first.id && provenance != nil)
        let saved = try Library.save(taskID: unlinked.id, in: db)
        #expect(saved.id != template.id && unlinked.sourceTemplateItemId == provenance)
        #expect(throws: TemplateEditingService.Failure.self) {
            _ = try TemplateEditingService.save(original: current, name: "아침", drafts: [current.drafts[0]],
                                                 isFavorite: false, in: db)
        }
        try TemplateEditingService.save(original: current, name: "아침", drafts: [current.drafts[0]],
                                       isFavorite: false, allowRemovingSavedItem: true, in: db)
        #expect(try Library.bookmark(taskID: linked.id, in: db).state == .removed)
        #expect(try Library.load(in: db).map(\.id) == [saved.id])
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 2)
        _ = try BackupCodec.makePayload(context: db)
    }

    @Test func offlineFirstSaveConvergesWithoutLosingLaterListingOrCategoryUpdates() throws {
        let id = UUID()
        let local = try PlanBaseContainerFactory.makeInMemory()
        let remote = try PlanBaseContainerFactory.makeInMemory()
        let a = local.mainContext
        let b = remote.mainContext
        let first = Task(id: id, title: "산책", plannedAt: Date(), order: 100)
        let second = Task(id: id, title: "산책", plannedAt: Date(), order: 100)
        a.insert(first)
        b.insert(second)
        let x = try Library.save(taskID: id, in: a)
        let y = try Library.save(taskID: id, in: b)
        #expect(x.id == y.id && x.instanceID != y.instanceID && x.savedItemId == y.savedItemId)
        let category = try Categories.save(name: "휴식", parentID: nil, in: b)
        try Categories.assign(category, to: [y.id], in: b)
        try Library.setSaved(taskID: id, desired: false, in: b)
        first.title = "나중에 편집한 산책"
        first.updatedAt = Date().addingTimeInterval(100)
        x.updatedAt = first.updatedAt
        try a.save()
        let backup = try BackupPackageCodec.makeContents(context: b)
        for _ in 0...1 { try BackupPackageCodec.restoreMerging(backup, into: a) }
        let entries = try Library.load(in: a, includeHidden: true)
        #expect(entries.count == 1 && entries.first?.categoryID == category && entries.first?.isHidden == true)
        #expect(first.title == "나중에 편집한 산책" && first.savedTaskId == x.id)
        #expect(try DataIntegrityService.reconcile(context: a) == .noChanges)
    }

    @Test func backupOrderDoesNotEraseMetadataAndInvalidReferencesAreRejected() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let card = Task(title: "걷기", plannedAt: Date(), order: 100)
        db.insert(card)
        let source = try Library.save(taskID: card.id, in: db)
        let id = source.id
        let category = try Categories.save(name: "밖", parentID: nil, in: db)
        try Categories.assign(category, to: [id], in: db)
        let visible = try BackupPackageCodec.makeContents(context: db)
        try Library.setSaved(taskID: card.id, desired: false, in: db)
        let hidden = try BackupPackageCodec.makeContents(context: db)
        var invalid = hidden.records.payload
        invalid.savedTaskCategories = nil
        #expect(throws: BackupServiceError.self) { try BackupCodec.validate(invalid) }
        invalid = hidden.records.payload
        invalid.tasks[0].savedTaskId = UUID()
        #expect(throws: BackupServiceError.self) { try BackupCodec.validate(invalid) }
        let other = try PlanBaseContainerFactory.makeInMemory()
        let target = other.mainContext
        for backup in [visible, hidden, visible, hidden] {
            try BackupPackageCodec.restoreMerging(backup, into: target)
        }
        let bookmark = try Library.bookmark(taskID: card.id, in: target)
        #expect(bookmark.state == .hidden)
        #expect(try Library.load(in: target, includeHidden: true).first?.categoryID == category)
        try Library.delete(id: id, in: target)
        try BackupPackageCodec.restoreMerging(visible, into: target)
        #expect(try Library.bookmark(taskID: card.id, in: target).state == .removed)
        let after = try BackupCodec.makePayload(context: target)
        #expect(after.taskTemplates.isEmpty && after.taskTemplateItems.isEmpty && after.savedTaskRemovals?.count == 1)
    }

    @Test func bookmarkDoesNotInvalidateCompletionUndoOrCopyExecutionState() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let now = Date()
        let card = Task(title: "월말 보고", note: "초안", plannedAt: now, order: 100, estimatedMinutes: 45)
        card.reminderAt = now.addingTimeInterval(3_600)
        db.insert(card)
        db.insert(TaskChecklistItem(taskId: card.id, title: "금액 검토", isCompleted: true, order: 100))
        try TaskLifecycleService.applyStatus(.doing, to: card, in: db, now: now.addingTimeInterval(-60))
        let token = try #require(try TaskCompletionUndoService.complete(card, in: db, now: now))
        let events = try db.fetchCount(FetchDescriptor<TaskProgressEvent>())
        let source = try Library.save(taskID: card.id, in: db)
        #expect(card.updatedAt == now && card.status == "done" && card.reminderAt == now.addingTimeInterval(3_600))
        #expect(try db.fetchCount(FetchDescriptor<TaskProgressEvent>()) == events)
        #expect(try TaskCompletionUndoService.undo(token, in: db, now: now.addingTimeInterval(2)))
        #expect(card.status == "doing" && card.savedTaskId == source.id && card.reminderAt != nil)
        let next = try Library.add(id: source.id, on: DayKey.addingDays(1, to: now), in: db)
        #expect(next.id != card.id && next.status == "todo" && next.reminderAt == nil)
        #expect(next.estimatedMinutes == 45 && next.note == "초안")
        let items = try TaskChecklistService.items(for: next.id, in: db)
        #expect(items.count == 1 && items.first?.isCompleted == false && items.first?.title == "금액 검토")
        #expect(try TaskChecklistService.items(for: card.id, in: db).first?.isCompleted == true)
    }

    @Test func aliasCannotBeStolenByUnhidingOrByDelayedUndo() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let first = try Library.create(draft: .init(title: "아침 회의", order: 100), isFavorite: true,
                                       quickEntryAlias: "회의", in: db)
        let card = try Library.add(input: "/회의", on: Date(), in: db)
        try Library.setSaved(taskID: card.id, desired: false, in: db)
        let hidden = try Library.bookmark(taskID: card.id, in: db)
        let second = try Library.create(draft: .init(title: "팀 회의", order: 100), isFavorite: false,
                                        quickEntryAlias: "회의", in: db)
        #expect(throws: SavedTaskShortcutRules.Failure.self) {
            try Library.setListed(id: first.id, desired: true, expectedVersion: hidden.version, in: db)
        }
        #expect(try Library.bookmark(taskID: card.id, in: db) == hidden)
        try Library.setListed(id: first.id, desired: true, expectedVersion: hidden.version,
                              clearingConflictingAlias: "회의", in: db)
        #expect(first.quickEntryAlias == nil && first.isFavorite)
        #expect(try Library.add(input: "/회의", on: Date(), in: db).savedTaskId == second.id)
        #expect(throws: Library.Failure.self) {
            try Library.setListed(id: first.id, desired: false, expectedVersion: hidden.version, in: db)
        }
    }

    @Test func restoreOnlyDiscardsTheAliasIfItIsStillInConflict() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let first = try Library.create(draft: .init(title: "산책", order: 100), isFavorite: false,
                                       quickEntryAlias: "아침", in: db)
        try Library.setListed(id: first.id, desired: false, expectedVersion: first.listingUpdatedAt, in: db)
        let hiddenVersion = first.listingUpdatedAt
        let second = try Library.create(draft: .init(title: "정리", order: 100), isFavorite: false,
                                        quickEntryAlias: "아침", in: db)
        first.quickEntryAlias = "오전"
        try db.save()
        #expect(throws: Library.Failure.self) {
            try Library.setListed(id: first.id, desired: true, expectedVersion: hiddenVersion,
                                  clearingConflictingAlias: "아침", in: db)
        }
        #expect(first.quickEntryAlias == "오전" && first.listing == .hidden)
        first.quickEntryAlias = "아침"
        try db.save()
        try Library.setListed(id: second.id, desired: false, expectedVersion: second.listingUpdatedAt, in: db)
        try Library.setListed(id: first.id, desired: true, expectedVersion: hiddenVersion,
                              clearingConflictingAlias: "아침", in: db)
        #expect(try Library.add(input: "/아침", on: Date(), in: db).savedTaskId == first.id)
    }

    @Test func deletionImportedIntoListedDeviceCannotExportPrivateContentsAgain() throws {
        let original = try PlanBaseContainerFactory.makeInMemory()
        let replica = try PlanBaseContainerFactory.makeInMemory()
        let db = original.mainContext
        let target = replica.mainContext
        let card = Task(title: "본문은 카드에만 남기기", plannedAt: Date(), order: 100)
        db.insert(card)
        let id = try Library.save(taskID: card.id, in: db).id
        let visible = try BackupPackageCodec.makeContents(context: db)
        try BackupPackageCodec.restoreMerging(visible, into: target)
        try Library.delete(id: id, in: db)
        let removal = try BackupPackageCodec.makeContents(context: db)
        for package in [removal, visible, removal] {
            try BackupPackageCodec.restoreMerging(package, into: target)
            let result = try BackupPackageCodec.makeContents(context: target).records.payload
            #expect(result.taskTemplates.isEmpty && result.taskTemplateItems.isEmpty)
            #expect(result.savedTaskRemovals?.first?.id == id)
            #expect(result.tasks.count == 1 && result.tasks.first?.savedTaskId == id)
            #expect(try Library.bookmark(taskID: card.id, in: target).state == .removed)
        }
    }

    @Test func failedSaveLeavesNoLinkOrPartiallyCreatedSource() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlanBaseBookmark-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("test.store")
        let id = UUID()
        try autoreleasepool {
            let writer = try PlanBaseContainerFactory.makePersistent(storeURL: store, mode: .local)
            writer.mainContext.insert(Task(id: id, title: "수정 불가", plannedAt: Date(), order: 100))
            try writer.mainContext.save()
        }
        try autoreleasepool {
            let schema = PlanBaseContainerFactory.schema
            let config = ModelConfiguration(PlanBaseCompatibility.modelConfigurationName,
                schema: schema, url: store, allowsSave: false, cloudKitDatabase: .none)
            let reader = try ModelContainer(for: schema, configurations: [config])
            let db = reader.mainContext
            db.autosaveEnabled = false
            #expect(throws: (any Error).self) { _ = try Library.save(taskID: id, in: db) }
            #expect(try Library.bookmark(taskID: id, in: db).state == .unsaved)
            #expect(!db.hasChanges)
            #expect(try db.fetch(FetchDescriptor<TaskTemplate>()).isEmpty)
            #expect(try db.fetch(FetchDescriptor<TaskTemplateItem>()).isEmpty)
        }
    }

    @Test func sourceMovedToAnotherTemplateCannotReappearOnItsOldCard() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let card = Task(title: "회의", plannedAt: Date(), order: 100)
        db.insert(card)
        let source = try Library.save(taskID: card.id, in: db)
        let id = try #require(source.savedItemId)
        let newer = TaskTemplate(name: "옮긴 곳")
        db.insert(newer)
        db.insert(TaskTemplateItem(id: id, templateId: newer.id, title: "변경", order: 100,
                                   updatedAt: Date().addingTimeInterval(30)))
        try db.save()
        #expect(try Library.bookmark(taskID: card.id, in: db).state == .pending)
        #expect(throws: Library.Failure.self) { try Library.add(id: source.id, on: Date(), in: db) }
        #expect(try Library.load(in: db).map(\.id) == [newer.id])
        #expect(try db.fetchCount(FetchDescriptor<Task>()) == 1)
    }

    @Test func thousandOriginalsReuseSortedSnapshotsAndBatchCardReads() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        db.autosaveEnabled = false
        let meeting = try #require(try Categories.load(in: db).first { $0.path == "업무 › 회의" })
        var toClassify = Set<UUID>()
        var cards = [Task]()
        let now = Date()
        for index in 0..<1_000 {
            let draft = TemplateTaskDraft(title: "안건 \(index)", checklistTitles: ["검토 \(index)"], order: 100)
            let source = Library.insertSource(draft: draft, in: db)
            if index.isMultiple(of: 2) { toClassify.insert(source.id) }
            source.isFavorite = index.isMultiple(of: 10)
            if index < 400 {
                let task = Task(title: draft.title, plannedAt: now, order: Double(index))
                task.savedTaskId = source.id
                task.savedLinkUpdatedAt = now
                db.insert(task)
                cards.append(task)
            }
        }
        try db.save()
        let start = Date()
        try Categories.assign(meeting.id, to: toClassify, in: db)
        let assigned = Date()
        let entries = try Library.load(in: db)
        let loaded = Date()
        #expect(entries.count == 1_000)
        let parent = try #require(meeting.parentID)
        for text in ["회의", "업무", "검토", "안건"] {
            let filtered = Library.matching(entries, query: text, favoritesOnly: true, category: .category(parent))
            #expect(filtered.count == 100 && filtered.first?.id == entries.first?.id)
        }
        #expect(Library.matching(entries, query: "", favoritesOnly: false, category: .unclassified).count == 500)
        let searched = Date()
        let states = try Library.bookmarks(for: cards, in: db)
        let finished = Date()
        #expect(states.count == 400 && states.values.allSatisfy(\.isSaved))
        #expect(cards.allSatisfy { !$0.hasChanges } && !db.hasChanges)
        let times = [assigned.timeIntervalSince(start), loaded.timeIntervalSince(assigned),
                     searched.timeIntervalSince(loaded), finished.timeIntervalSince(searched)]
        print("PB_SAVED_TASKS assign500/load1000/filter5/cards400 ms", times.map { Int($0 * 1_000) })
    }
}
