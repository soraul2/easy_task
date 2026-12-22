import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Suite @MainActor
struct TemplateCategoryTests {
    typealias Categories = SavedTaskCategoryService
    typealias Editor = TemplateEditingService
    typealias Library = SavedTaskLibraryService

    private func routine(_ name: String, category: UUID? = nil, favorite: Bool = false,
                         in db: ModelContext) throws -> TaskTemplate {
        try Editor.save(original: nil, name: name, drafts: [.init(title: "\(name) 준비", order: 100)],
                        isFavorite: favorite, category: category.map(SavedTaskCategoryFilter.category) ?? .all, in: db)
    }

    @Test func categorySearchCombinesWithFavoritesAndIncludesChildrenWithoutCrossListing() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let categories = try Categories.load(in: db)
        let index = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        let work = try #require(categories.first { $0.path == "업무" })
        let meeting = try #require(categories.first { $0.path == "업무 › 회의" })
        let uncategorized = try routine("운동", in: db)
        #expect(try db.fetchCount(FetchDescriptor<SavedTaskCategory>()) == 0)
        let project = try routine("프로젝트", category: work.id, in: db)
        let weekly = try routine("주간", category: meeting.id, favorite: true, in: db)
        let saved = try Library.create(draft: .init(title: "메모", order: 100), isFavorite: true,
                                       categoryID: meeting.id, in: db)
        #expect(try db.fetchCount(FetchDescriptor<SavedTaskCategory>()) == 2)
        #expect(try Library.load(in: db).map(\.id) == [saved.id])
        let rows = try db.fetch(FetchDescriptor<TaskTemplate>())
        let items = try db.fetch(FetchDescriptor<TaskTemplateItem>())
        func matches(_ category: SavedTaskCategoryFilter, _ query: String = "", favorites: Bool = false) -> [UUID] {
            TemplateListRules.matching(rows, items: items, query: query, favoritesOnly: favorites,
                                      category: category, categories: index).map(\.id)
        }
        #expect(matches(.category(work.id)) == [weekly.id, project.id])
        #expect(matches(.category(meeting.id)) == [weekly.id])
        #expect(matches(.all, " 회의 ") == [weekly.id])
        #expect(matches(.category(work.id), "준비", favorites: true) == [weekly.id])
        #expect(matches(.category(meeting.id), "프로젝트").isEmpty)
        #expect(matches(.unclassified) == [uncategorized.id])
        #expect(matches(.all, "미분류") == [uncategorized.id])
    }

    @Test func categoryOnlyEditLeavesContentAndDatedPlacementsUntouched() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let row = try routine("아침", in: db)
        let category = try Categories.save(name: "개인", parentID: nil, in: db)
        let items = try db.fetch(FetchDescriptor<TaskTemplateItem>())
        // Imported templates can use a different spacing between item positions.
        let item = try #require(items.first)
        item.order = 37
        try db.save()
        let original = try Editor.snapshot(id: row.id, in: db)
        let now = Date()
        let count = TemplateService.applyTemplate(row, items: items, selectedDates: [now, DayKey.addingDays(1, to: now)],
                                                  existingTasks: [], in: db)
        try db.save()
        let cards = try db.fetch(FetchDescriptor<Task>())
        let placements = try db.fetch(FetchDescriptor<TemplatePlacement>())
        let versions = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0.updatedAt) })
        #expect(count == 2 && cards.count == 2 && placements.count == 2)
        try Editor.save(original: original, name: original.name, drafts: original.drafts,
                        isFavorite: false, category: .category(category), in: db)
        let changed = try Editor.snapshot(id: row.id, in: db)
        #expect(changed.categoryID == category && changed.categoryVersion != nil)
        #expect(changed.updatedAt == original.updatedAt && changed.itemUpdates == original.itemUpdates)
        #expect(changed.drafts == original.drafts && item.order == 37 && changed.savedItemID == nil)
        let copy = try Editor.save(original: nil, name: "아침 복제", drafts: changed.drafts,
                                   isFavorite: false, category: .category(category), in: db)
        try Editor.save(original: changed, name: changed.name, drafts: changed.drafts, isFavorite: false,
                        category: .unclassified, in: db)
        #expect(row.categoryId == nil && row.categoryUpdatedAt != nil && copy.categoryId == category)
        #expect(cards.allSatisfy { $0.updatedAt == versions[$0.id] && $0.savedTaskId == nil &&
            $0.sourceTemplateItemId == original.drafts[0].id })
        #expect(placements.allSatisfy { $0.sourceTemplateId == row.id && $0.templateName == "아침" })
    }

    @Test func staleEditsAndInvalidBatchTargetsRollBackWithoutPartialAssignments() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let a = try routine("출발", in: db)
        let b = try routine("도착", in: db)
        let saved = try Library.create(draft: .init(title: "준비물", order: 100), isFavorite: false, in: db)
        let category = try Categories.save(name: "여행", parentID: nil, in: db)
        let old = try Editor.snapshot(id: b.id, in: db)
        let both = [a, b].map(TemplateCategoryTarget.init)
        try Categories.assign(category, toTemplates: [.init(b)], in: db)
        #expect(throws: Editor.Failure.changed) {
            try Editor.save(original: old, name: "다른 이름", drafts: old.drafts, isFavorite: false, in: db)
        }
        #expect(throws: Categories.Failure.changed) {
            try Categories.assign(category, toTemplates: both, in: db)
        }
        #expect(throws: Categories.Failure.changed) {
            try Categories.assign(category, toTemplates: [.init(a), .init(saved)], in: db)
        }
        #expect(throws: Categories.Failure.missing) { _ = try routine("실패", category: UUID(), in: db) }
        #expect(try db.fetchCount(FetchDescriptor<TaskTemplate>()) == 3)
        #expect(try db.fetchCount(FetchDescriptor<TaskTemplateItem>()) == 3)
        #expect(a.categoryId == nil && b.categoryId == category && saved.categoryId == nil)
        #expect(b.name == old.name && !db.hasChanges)
    }

    @Test func sharedOriginalKeepsTemplateClassificationAfterBookmarkRemoval() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let shared = TaskTemplate(name: "기존 루틴")
        db.insert(shared)
        db.insert(TaskTemplateItem(templateId: shared.id, title: "정리", order: 100))
        try db.save()
        let category = try Categories.save(name: "개인", parentID: nil, in: db)
        try Categories.assign(category, toTemplates: [.init(shared)], in: db)
        #expect(try Library.load(in: db).first?.categoryID == category)
        let early = try BackupPackageCodec.makeContents(context: db)
        try Library.delete(id: shared.id, in: db)
        #expect(try Library.load(in: db, includeHidden: true).isEmpty)
        #expect(try Editor.snapshot(id: shared.id, in: db).categoryID == category)
        let current = try BackupPackageCodec.makeContents(context: db)
        let other = try PlanBaseContainerFactory.makeInMemory()
        let target = other.mainContext
        for package in [current, early] { try BackupPackageCodec.restoreMerging(package, into: target) }
        #expect(try Editor.snapshot(id: shared.id, in: target).categoryID == category)
        #expect(try Library.load(in: target, includeHidden: true).isEmpty)
        let info = try #require(Categories.load(in: target).first { $0.id == category })
        try Categories.remove(info, movingTo: nil, expectedIDs: [category], expectedSourceIDs: [shared.id], in: target)
        #expect(try Editor.snapshot(id: shared.id, in: target).categoryID == nil)
        _ = try BackupCodec.makePayload(context: target)
    }

    @Test func categoryRemovalMovesBothLibrariesAndStaleBackupsCannotUndoIt() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let parent = try Categories.save(name: "프로젝트", parentID: nil, in: db)
        let child = try Categories.save(name: "행사", parentID: parent, in: db)
        let destination = try Categories.save(name: "새 분야", parentID: nil, in: db)
        let a = try routine("출발", in: db)
        let b = try routine("도착", in: db)
        try Categories.assign(child, toTemplates: [.init(a), .init(b)], in: db)
        let saved = try Library.create(draft: .init(title: "준비물", order: 100), isFavorite: false,
                                       categoryID: parent, in: db)
        let early = try BackupPackageCodec.makeContents(context: db)
        let category = try #require(Categories.load(in: db).first { $0.id == parent })
        #expect(throws: Categories.Failure.changed) {
            try Categories.remove(category, movingTo: destination, expectedIDs: [parent, child],
                                  expectedSourceIDs: [saved.id], in: db)
        }
        try Categories.remove(category, movingTo: destination, expectedIDs: [parent, child],
                              expectedSourceIDs: [saved.id, a.id, b.id], in: db)
        #expect(a.categoryId == destination && b.categoryId == destination && saved.categoryId == destination)
        let moved = try BackupPackageCodec.makeContents(context: db)
        try Categories.assign(nil, toTemplates: [.init(a)], in: db)
        let latest = try BackupPackageCodec.makeContents(context: db)
        let other = try PlanBaseContainerFactory.makeInMemory()
        let target = other.mainContext
        for package in [early, latest, moved, early] { try BackupPackageCodec.restoreMerging(package, into: target) }
        let cleared = try Editor.snapshot(id: a.id, in: target)
        #expect(cleared.categoryID == nil && cleared.categoryVersion != nil)
        #expect(try Editor.snapshot(id: b.id, in: target).categoryID == destination)
        #expect(try Library.load(in: target).map(\.id) == [saved.id])
        #expect(try DataIntegrityService.reconcile(context: target) == .noChanges)
        _ = try BackupCodec.makePayload(context: target)
    }

    @Test func missingReferencesAndLibraryFieldsOnRoutineAreStillRejected() throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let db = container.mainContext
        let category = try Categories.save(name: "개인", parentID: nil, in: db)
        let template = try routine("아침", category: category, in: db)
        let data = try BackupCodec.makePayload(context: db)
        var invalid = data
        invalid.taskTemplates[0].categoryId = UUID()
        #expect(throws: BackupServiceError.self) { try BackupCodec.validate(invalid) }
        invalid = data
        invalid.taskTemplates[0].categoryUpdatedAt = nil
        #expect(throws: BackupServiceError.self) { try BackupCodec.validate(invalid) }
        invalid = data
        invalid.taskTemplates[0].savedItemId = data.taskTemplateItems[0].id
        #expect(throws: BackupServiceError.self) { try BackupCodec.validate(invalid) }
        template.assignCategory(UUID(), at: Date())
        try db.save()
        #expect(throws: BackupPackageError.pendingReferences) { _ = try BackupCodec.makePayload(context: db) }
    }
}
