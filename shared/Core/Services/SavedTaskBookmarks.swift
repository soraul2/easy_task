import Foundation
import SwiftData

@available(watchOS 11, *)
extension SavedTaskLibraryService {
    /// Resolve a page of cards or a bulk classification without three
    /// separate fetches for every source. Only materialize requested IDs.
    static func sourceBatch(_ sourceIDs: Set<UUID>, in context: ModelContext) throws -> (
        originals: [UUID: (TaskTemplate, TaskTemplateItem)], removed: Set<UUID>
    ) {
        let ids = Array(sourceIDs)
        var sources: [TaskTemplate] = []
        var items: [TaskTemplateItem] = []
        var removed = Set<UUID>()
        for start in stride(from: 0, to: ids.count, by: 180) {
            let batch = Array(ids[start..<min(ids.count, start + 180)])
            sources += try fetchPages(FetchDescriptor<TaskTemplate>(
                predicate: #Predicate { $0.supersededAt == nil && batch.contains($0.id) },
                sortBy: [SortDescriptor(\TaskTemplate.instanceID)]), in: context)
            items += try fetchPages(FetchDescriptor<TaskTemplateItem>(
                predicate: #Predicate { $0.supersededAt == nil && batch.contains($0.templateId) },
                sortBy: [SortDescriptor(\TaskTemplateItem.instanceID)]), in: context)
            let markers = try fetchPages(FetchDescriptor<SavedTaskRemoval>(
                predicate: #Predicate { $0.supersededAt == nil && batch.contains($0.id) },
                sortBy: [SortDescriptor(\SavedTaskRemoval.instanceID)]), in: context)
            removed.formUnion(markers.map(\.id))
        }
        let grouped = Dictionary(grouping: try SavedTaskMetadata.currentItems(from: items, in: context),
                                 by: \.templateId)
        var originals = [UUID: (TaskTemplate, TaskTemplateItem)]()
        for source in SavedTaskMetadata.representatives(sources) {
            if source.listing == .removed { removed.insert(source.id) }
            guard let item = source.libraryItem(in: grouped[source.id] ?? [], includeHidden: true) else { continue }
            if !removed.contains(source.id) { originals[source.id] = (source, item) }
        }
        return (originals, removed)
    }

    public static func bookmarks(for tasks: [Task], in context: ModelContext) throws -> [UUID: SavedTaskBookmark] {
        let (originals, removed) = try sourceBatch(Set(tasks.compactMap(\.savedTaskId)), in: context)
        let byID = originals.mapValues { source, item in
            SavedTaskBookmark(source.listing == .listed ? .saved : .hidden,
                sourceID: source.id, version: source.listingUpdatedAt, itemID: item.id)
        }
        var result: [UUID: SavedTaskBookmark] = [:]
        for task in tasks {
            if let id = task.savedTaskId {
                result[task.id] = removed.contains(id) ? .init(.removed, sourceID: id)
                    : (byID[id] ?? .init(.pending, sourceID: id))
            } else {
                result[task.id] = .init(.unsaved)
            }
        }
        return result
    }

    public static func bookmark(taskID: UUID, in context: ModelContext) throws -> SavedTaskBookmark {
        let task = try currentTask(taskID, in: context)
        return try bookmarks(for: [task], in: context)[taskID] ?? .init(.pending)
    }

    private static func currentTask(_ taskID: UUID, in context: ModelContext) throws -> Task {
        let rows = try context.fetch(BoundedQueryService.taskCandidatesDescriptor(id: taskID))
        guard let task = BoundedQueryService.representativeTask(from: rows) else { throw Failure.unavailable }
        return task
    }

    /// A target state, never a blind inversion. Replaying an acknowledged
    /// command cannot switch a source back off or create another copy.
    @discardableResult
    public static func setSaved(taskID: UUID, desired: Bool, expected: SavedTaskBookmark? = nil,
                                replacingDeleted: Bool = false, in context: ModelContext) throws -> TaskTemplate {
        try PersistenceCommandService.perform(in: context) {
            try stageSaved(taskID: taskID, desired: desired, expected: expected,
                           replacingDeleted: replacingDeleted, in: context)
        }
    }

    /// The Watch bridge already owns the command transaction and journal.
    static func stageSaved(taskID: UUID, desired: Bool, expected: SavedTaskBookmark?,
                           replacingDeleted: Bool = false, in context: ModelContext) throws -> TaskTemplate {
        let task = try currentTask(taskID, in: context)
        let current = try bookmarks(for: [task], in: context)[taskID] ?? .init(.pending)
        if current.state == .pending { throw Failure.pending }
        if let expected, current != expected {
            guard current.state == (desired ? .saved : .hidden), let id = current.sourceID,
                  expected.sourceID == id || (expected.state == .unsaved && desired) else {
                throw Failure.changed
            }
            return try resolve(id, in: context, includeHidden: true).0
        }
        if let id = current.sourceID, current.state != .removed {
            return try stageListing(id: id, desired: desired, in: context)
        }
        guard desired, current.state == .unsaved || (replacingDeleted && current.state == .removed)
        else { throw Failure.unavailable }
        let id = SavedTaskMetadata.sourceID(for: task.id, replacing: current.sourceID)
        guard try !SavedTaskMetadata.removed(id, in: context) else { throw Failure.changed }
        let existing = try context.fetch(FetchDescriptor<TaskTemplate>(predicate: #Predicate { $0.id == id }))
        let source: TaskTemplate
        if !existing.isEmpty {
            // A remote creation may arrive before its Task link.
            guard let found = SavedTaskMetadata.representatives(existing).first,
                  found.createdFromTaskId == taskID, found.isLibraryOnly else { throw Failure.pending }
            source = try stageListing(id: id, desired: true, in: context)
        } else {
            let checklist = try TaskChecklistService.items(for: taskID, in: context)
            let draft = TemplateTaskDraft(
                title: task.title, note: task.note ?? "", priority: task.priority,
                tags: task.tags, estimatedMinutes: task.estimatedMinutes,
                checklistTitles: TaskChecklistService.titles(in: checklist), order: 100)
            source = insertSource(draft: try normalized(draft), id: id, taskID: taskID, in: context)
        }
        task.savedTaskId = source.id
        task.savedLinkUpdatedAt = SavedTaskMetadata.nextDate(after: task.savedLinkUpdatedAt, now: Date())
        return source
    }

    public static func link(taskID: UUID, to sourceID: UUID, expected: SavedTaskEntry? = nil,
                            in context: ModelContext) throws {
        try PersistenceCommandService.perform(in: context) {
            let task = try currentTask(taskID, in: context)
            guard task.savedTaskId == nil else { throw Failure.changed }
            let (source, item) = try resolve(sourceID, in: context)
            if let expected {
                guard expected.id == sourceID, expected.draft.id == item.id,
                      expected.version == max(source.updatedAt, item.updatedAt),
                      expected.categoryVersion == source.categoryUpdatedAt,
                      expected.listingVersion == source.listingUpdatedAt else { throw Failure.changed }
            }
            let now = Date()
            source.pinIfLegacy(item, at: now)
            task.savedTaskId = sourceID
            task.savedLinkUpdatedAt = now
        }
    }

    /// Restoring or hiding a bookmark never deletes its definition, undoes
    /// task completion, or touches the contents/timestamps of related tasks.
    public static func setListed(id: UUID, desired: Bool, expectedVersion: Date?,
                                 clearingConflictingAlias: String? = nil, in context: ModelContext) throws {
        try PersistenceCommandService.perform(in: context) {
            let (source, _) = try resolve(id, in: context, includeHidden: true)
            guard source.listingUpdatedAt == expectedVersion else { throw Failure.changed }
            _ = try stageListing(id: id, desired: desired, clearingConflictingAlias: clearingConflictingAlias,
                                 in: context)
        }
    }

    private static func stageListing(id: UUID, desired: Bool, clearingConflictingAlias: String? = nil,
                                     in context: ModelContext) throws -> TaskTemplate {
        let (source, item) = try resolve(id, in: context, includeHidden: true)
        let now = Date()
        source.pinIfLegacy(item, at: now)
        let state: SavedTaskListing = desired ? .listed : .hidden
        if source.listing != state {
            if desired {
                // A confirmation only applies to the alias in the prompt. An edit or a
                // resolved conflict arriving in the meantime must not lose the alias.
                if let alias = clearingConflictingAlias,
                   SavedTaskShortcutRules.aliasKey(source.quickEntryAlias) != alias { throw Failure.changed }
                do {
                    _ = try validatedAlias(source.quickEntryAlias, excluding: id, in: context)
                } catch SavedTaskShortcutRules.Failure.duplicateAlias(let alias) where alias == clearingConflictingAlias {
                    source.quickEntryAlias = nil
                    source.updatedAt = SavedTaskMetadata.nextDate(after: source.updatedAt, now: now)
                }
            }
            source.setListing(state, at: now)
        }
        return source
    }

    static func insertSource(draft: TemplateTaskDraft, id: UUID = UUID(), taskID: UUID? = nil,
                             in context: ModelContext) -> TaskTemplate {
        let source = TaskTemplate(id: id, name: draft.title)
        let item = TaskTemplateItem(id: SavedTaskMetadata.id("item", id.uuidString),
            templateId: id, title: draft.title, note: draft.note.isEmpty ? nil : draft.note,
            priority: draft.priority, tags: draft.tags,
            estimatedMinutes: draft.estimatedMinutes, checklistTitles: draft.checklistTitles, order: 100)
        source.createdFromTaskId = taskID
        source.savedItemId = item.id
        source.libraryRoleRaw = SavedTaskRole.library.rawValue
        source.setListing(.listed, at: source.createdAt)
        context.insert(source)
        context.insert(item)
        return source
    }
}
