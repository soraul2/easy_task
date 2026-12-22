import Foundation
import SwiftData

@available(watchOS 11, *)
public struct SavedTaskEntry: Identifiable {
    public let id: UUID
    public var draft: TemplateTaskDraft
    public var isFavorite: Bool
    public var quickEntryAlias: String? = nil
    public var categoryID: UUID? = nil
    public var parentCategoryID: UUID? = nil
    public var categoryPath: String?
    public var isHidden = false
    public var isShared = false
    public var version: Date?
    public var listingVersion: Date?
    public var categoryVersion: Date?
    // Present only in the board's combined quick-entry results.
    public var routineItemCount: Int?

    public var categoryLabel: String {
        SavedTaskCategoryInfo.label(id: categoryID, path: categoryPath)
    }
}

@available(watchOS 11, *)
public enum BoardQuickEntryResult {
    case task(Task)
    case routine(name: String, added: Int, skipped: Int)

    public var notice: String {
        switch self {
        case .task(let task):
            return "‘\(task.title)’ 추가했어요"
        case .routine(let name, let added, let skipped):
            if added == 0 { return "‘\(name)’의 작업이 모두 이 날짜에 있어요" }
            return "‘\(name)’ 작업 \(added)개 추가" + (skipped > 0 ? " · 같은 제목 \(skipped)개 제외" : "")
        }
    }
}

@MainActor
@available(watchOS 11, *)
public enum SavedTaskLibraryService {
    public enum Failure: LocalizedError {
        case unavailable, emptyTitle, invalidEstimate, pending, changed

        public var errorDescription: String? {
            switch self {
            case .pending: "저장 상태를 확인하고 있어요. 동기화 후 다시 시도해 주세요."
            case .changed: "저장 상태가 바뀌었어요. 최신 상태를 확인해 주세요."
            case .unavailable: "작업이 변경되었거나 삭제됐어요. 목록을 다시 확인해 주세요."
            case .emptyTitle: "작업 제목을 입력해 주세요."
            case .invalidEstimate: "예상 시간은 0 이상의 정수로 입력해 주세요."
            }
        }
    }

    /// Keep actionable validation messages. System storage errors may be in
    /// the device's language and may include an internal file or store path.
    static func message(for error: any Error, fallback: String = "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.") -> String {
        switch error {
        case let error as CocoaError where error.code == .fileWriteOutOfSpace:
            return "기기 저장 공간이 부족해요. 공간을 확보한 뒤 다시 시도해 주세요."
        case is CocoaError:
            return fallback
        case let localized as any LocalizedError:
            return localized.errorDescription ?? fallback
        default:
            return fallback
        }
    }

    public static func entries(
        templates: [TaskTemplate], items: [TaskTemplateItem], query: String = "",
        favoritesOnly: Bool = false, includeHidden: Bool = false,
        categories: [SavedTaskCategoryInfo] = [], removed: Set<UUID> = [],
        includeRoutineShortcuts: Bool = false
    ) -> [SavedTaskEntry] {
        let paths = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let grouped = Dictionary(grouping: SavedTaskMetadata.representatives(items), by: \.templateId)
        let values: [SavedTaskEntry] = SavedTaskMetadata.representatives(templates).compactMap { template in
            guard !removed.contains(template.id) else { return nil }
            let children = grouped[template.id] ?? []
            let category = template.categoryId.flatMap { paths[$0] }
            if includeRoutineShortcuts, let alias = template.routineAlias, !children.isEmpty {
                return SavedTaskEntry(id: template.id, draft: .init(id: template.id, title: template.name, order: 0),
                    isFavorite: template.isFavorite, quickEntryAlias: alias,
                    categoryID: template.categoryId, parentCategoryID: category?.parentID, categoryPath: category?.path,
                    version: template.updatedAt, routineItemCount: children.count)
            }
            guard let item = template.libraryItem(in: children, includeHidden: includeHidden) else { return nil }
            return SavedTaskEntry(id: template.id, draft: TemplateTaskDraft(item: item),
                isFavorite: template.isFavorite, quickEntryAlias: template.quickEntryAlias,
                categoryID: template.categoryId, parentCategoryID: category?.parentID,
                categoryPath: category?.path, isHidden: template.listing == .hidden,
                isShared: !template.isLibraryOnly, version: max(template.updatedAt, item.updatedAt),
                listingVersion: template.listingUpdatedAt, categoryVersion: template.categoryUpdatedAt)
        }
        return filter(values, query: query, favoritesOnly: favoritesOnly)
    }

    public static func filter(_ entries: [SavedTaskEntry], query: String = "", favoritesOnly: Bool = false,
                              category: SavedTaskCategoryFilter = .all)
        -> [SavedTaskEntry]
    {
        matching(entries, query: query, favoritesOnly: favoritesOnly, category: category)
            .sorted(by: precedes)
    }

    // load() already returns favorites first in stable title order. Keep
    // that order for searches and avoid re-sorting on every keystroke.
    static func matching(_ entries: [SavedTaskEntry], query: String, favoritesOnly: Bool,
                         category: SavedTaskCategoryFilter, hidden: Bool? = nil) -> [SavedTaskEntry] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            if let hidden, entry.isHidden != hidden { return false }
            if favoritesOnly && !entry.isFavorite { return false }
            guard category.includes(entry.categoryID, parentID: entry.parentCategoryID) else { return false }
            guard !search.isEmpty else { return true }
            let draft = entry.draft
            return draft.title.localizedStandardContains(search)
                || entry.quickEntryAlias?.localizedStandardContains(search) == true
                || draft.note.localizedStandardContains(search)
                || entry.categoryLabel.localizedStandardContains(search)
                || draft.tags.contains(where: { $0.localizedStandardContains(search) })
                || draft.checklistTitles.contains(where: { $0.localizedStandardContains(search) })
        }
    }

    private static func precedes(_ lhs: SavedTaskEntry, _ rhs: SavedTaskEntry) -> Bool {
        if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
        let comparison = lhs.draft.title.localizedStandardCompare(rhs.draft.title)
        return comparison == .orderedSame
            ? lhs.id.uuidString < rhs.id.uuidString : comparison == .orderedAscending
    }

    /// Read value snapshots while records are attached. Views never retain deleted model rows.
    public static func load(in context: ModelContext, includeHidden: Bool = false) throws -> [SavedTaskEntry] {
        try loadCatalog(in: context, includeHidden: includeHidden).entries
    }

    static func loadCatalog(in context: ModelContext, includeHidden: Bool, includeRoutineShortcuts: Bool = false)
        throws -> (entries: [SavedTaskEntry], categories: [SavedTaskCategoryInfo]) {
        let performanceInterval = PlanBasePerformanceTrace.begin("SavedTaskLibraryLoad")
        defer { PlanBasePerformanceTrace.end("SavedTaskLibraryLoad", performanceInterval) }
        let templates = try fetchPages(
            FetchDescriptor<TaskTemplate>(
                predicate: #Predicate { $0.supersededAt == nil },
                sortBy: [SortDescriptor(\TaskTemplate.instanceID)]), in: context)
        let items = try fetchPages(
            FetchDescriptor<TaskTemplateItem>(
                predicate: #Predicate { $0.supersededAt == nil },
                sortBy: [SortDescriptor(\TaskTemplateItem.instanceID)]), in: context)
        let removed = try fetchPages(FetchDescriptor<SavedTaskRemoval>(
            predicate: #Predicate { $0.supersededAt == nil },
            sortBy: [SortDescriptor(\SavedTaskRemoval.instanceID)]), in: context)
        let categories = try SavedTaskCategoryService.load(in: context)
        let values = entries(templates: templates, items: items, includeHidden: includeHidden,
                             categories: categories, removed: Set(removed.map(\.id)),
                             includeRoutineShortcuts: includeRoutineShortcuts)
        return (values, categories)
    }

    nonisolated static func fetchPages<Model: PersistentModel>(
        _ descriptor: FetchDescriptor<Model>, in context: ModelContext
    ) throws -> [Model] {
        var request = descriptor
        request.fetchLimit = 256
        var result: [Model] = []
        while true {
            let page = try context.fetch(request)
            result.append(contentsOf: page)
            guard page.count == 256 else { return result }
            request.fetchOffset = result.count
        }
    }

    @discardableResult
    public static func save(taskID: UUID, in context: ModelContext) throws -> TaskTemplate {
        try setSaved(taskID: taskID, desired: true, in: context)
    }

    @discardableResult
    public static func create(draft: TemplateTaskDraft, isFavorite: Bool, quickEntryAlias: String? = nil,
                              categoryID: UUID? = nil, in context: ModelContext) throws
        -> TaskTemplate
    {
        try PersistenceCommandService.perform(in: context) {
            let draft = try normalized(draft)
            let alias = try validatedAlias(quickEntryAlias, excluding: nil, in: context)
            try SavedTaskCategoryService.ensure(categoryID, in: context)
            let template = insertSource(draft: draft, in: context)
            template.assignCategory(categoryID, at: Date())
            template.isFavorite = isFavorite
            template.quickEntryAlias = alias
            return template
        }
    }

    public static func update(id: UUID, draft: TemplateTaskDraft, isFavorite: Bool,
                              quickEntryAlias: String? = nil, category: SavedTaskCategoryFilter = .all,
                              expected: SavedTaskEntry? = nil, in context: ModelContext)
        throws
    {
        try PersistenceCommandService.perform(in: context) {
            let (template, item) = try resolve(id, in: context)
            if let expected {
                guard expected.id == template.id, expected.draft.id == item.id,
                      expected.version == max(template.updatedAt, item.updatedAt),
                      expected.listingVersion == template.listingUpdatedAt,
                      expected.categoryVersion == template.categoryUpdatedAt else { throw Failure.changed }
            }
            let draft = try normalized(draft)
            template.pinIfLegacy(item, at: Date())
            try SavedTaskCategoryService.apply(category, to: template, in: context)
            // Existing callers preserve the alias; the editor sends an empty string to clear it.
            if let quickEntryAlias {
                template.quickEntryAlias = try validatedAlias(quickEntryAlias, excluding: id, in: context)
            }
            if template.isLibraryOnly { template.name = draft.title }
            template.isFavorite = isFavorite
            template.updatedAt = Date()
            item.title = draft.title
            item.note = draft.note.isEmpty ? nil : draft.note
            item.priority = draft.priority
            item.tags = draft.tags
            item.estimatedMinutes = draft.estimatedMinutes
            item.checklistTitles = draft.checklistTitles
            item.updatedAt = template.updatedAt
        }
    }

    public static func toggleFavorite(id: UUID, in context: ModelContext) throws {
        try PersistenceCommandService.perform(in: context) {
            let (template, item) = try resolve(id, in: context)
            template.pinIfLegacy(item, at: Date())
            template.isFavorite.toggle()
            template.updatedAt = Date()
        }
    }

    static func validatedAlias(_ value: String?, excluding id: UUID?, in context: ModelContext) throws -> String? {
        guard let alias = try SavedTaskShortcutRules.normalizedAlias(value) else { return nil }
        for template in try templates(matchingAlias: alias, in: context) where template.id != id {
            if try shortcutRecord(template: template, in: context) != nil {
                throw SavedTaskShortcutRules.Failure.duplicateAlias(alias)
            }
        }
        return alias
    }

    @discardableResult
    public static func add(id: UUID, on date: Date, expectedItemID: UUID? = nil, in context: ModelContext) throws -> Task {
        try PersistenceCommandService.perform(in: context) {
            let (template, item) = try resolve(id, in: context)
            guard expectedItemID == nil || expectedItemID == item.id else { throw Failure.changed }
            template.pinIfLegacy(item, at: Date())
            return try insertTask(from: item, on: date, in: context)
        }
    }

    /// Validate the current shortcut before the command without rebuilding the
    /// entire display library. A selected suggestion still has to match the
    /// current query; an exact alias still has to identify one reusable record.
    @discardableResult
    public static func add(input: String, selectedID: UUID? = nil, expectedItemID: UUID? = nil,
                           on date: Date, in context: ModelContext) throws -> Task {
        guard case let .task(task) = try submit(input: input, selectedID: selectedID,
            expectedItemID: expectedItemID, allowsRoutines: false, on: date, in: context)
        else { throw Failure.unavailable }
        return task
    }

    private enum ShortcutRecord {
        case saved(TaskTemplateItem)
        case routine(TaskTemplate, [TaskTemplateItem])

        var id: UUID {
            switch self {
            case .saved(let item): item.templateId
            case .routine(let template, _): template.id
            }
        }

        var selectionID: UUID {
            switch self {
            case .saved(let item): item.id
            case .routine(let template, _): template.id
            }
        }

        var title: String {
            switch self {
            case .saved(let item): item.title
            case .routine(let template, _): template.name
            }
        }
    }

    static func submit(input: String, selectedID: UUID?, expectedSourceID: UUID? = nil,
                       expectedItemID: UUID?, allowsRoutines: Bool,
                       on date: Date, in context: ModelContext) throws -> BoardQuickEntryResult {
        // Invalid shortcuts must not checkpoint unrelated edits. Pre-saving a
        // valid command can deliver observers, so recheck identity afterwards.
        let record = try submissionRecord(input: input, selectedID: selectedID, in: context)
        let sourceID = record.id
        let selectionID = record.selectionID
        guard expectedSourceID == nil || expectedSourceID == sourceID,
              expectedItemID == nil || expectedItemID == selectionID else { throw Failure.changed }
        if case .routine = record, !allowsRoutines { throw Failure.unavailable }
        let hadPendingChanges = context.hasChanges
        return try PersistenceCommandService.perform(in: context) {
            let current = hadPendingChanges
                ? try submissionRecord(input: input, selectedID: selectedID, in: context) : record
            guard current.id == sourceID, current.selectionID == selectionID else { throw Failure.unavailable }
            switch current {
            case .saved(let currentItem):
                let (template, item) = try resolve(sourceID, in: context)
                guard item.id == selectionID, item.instanceID == currentItem.instanceID else { throw Failure.unavailable }
                template.pinIfLegacy(item, at: Date())
                return .task(try insertTask(from: currentItem, on: date, in: context))
            case .routine(let template, let items):
                guard allowsRoutines else { throw Failure.unavailable }
                let drafts = try items.map { try normalized(TemplateTaskDraft(item: $0)) }
                let key = DayKey.key(for: date)
                let tasks = try BoundedQueryService.tasks(from: key, through: key, in: context)
                let summary = TemplateApplicationRules.summary(drafts: drafts, dates: [date], tasks: tasks)
                let added = TemplateService.applyTemplate(template, drafts: drafts, selectedDates: [date],
                    existingTasks: tasks, in: context, skipDuplicateTitles: true)
                // A failed source re-read must not be reported as a duplicate.
                guard added == summary.newCount else { throw Failure.changed }
                return .routine(name: template.name, added: added, skipped: summary.duplicateCount)
            }
        }
    }

    static func submissionTemplateID(input: String, selectedID: UUID?, in context: ModelContext) throws -> UUID {
        try submissionRecord(input: input, selectedID: selectedID, in: context).id
    }

    private static func submissionRecord(input: String, selectedID: UUID?, in context: ModelContext) throws
        -> ShortcutRecord {
        let interval = PlanBasePerformanceTrace.begin("SavedTaskSubmissionResolve")
        defer { PlanBasePerformanceTrace.end("SavedTaskSubmissionResolve", interval) }
        guard let query = SavedTaskShortcutRules.query(in: input) else {
            throw SavedTaskShortcutRules.Failure.selectionRequired
        }
        if let selectedID {
            let templates = try context.fetch(
                FetchDescriptor<TaskTemplate>(predicate: #Predicate { $0.id == selectedID }))
            guard let template = SavedTaskMetadata.representatives(templates).first,
                  let record = try shortcutRecord(template: template, in: context) else {
                throw Failure.unavailable
            }
            let entry = SavedTaskEntry(id: selectedID,
                draft: TemplateTaskDraft(title: record.title, order: 0),
                isFavorite: template.isFavorite, quickEntryAlias: template.quickEntryAlias)
            guard !SavedTaskShortcutRules.suggestions([entry], input: input).isEmpty else {
                throw Failure.unavailable
            }
            return record
        }
        guard !query.isEmpty else { throw SavedTaskShortcutRules.Failure.selectionRequired }
        var match: ShortcutRecord?
        for template in try templates(matchingAlias: query, in: context) {
            guard let record = try shortcutRecord(template: template, in: context) else { continue }
            guard match == nil else { throw SavedTaskShortcutRules.Failure.ambiguousAlias }
            match = record
        }
        guard let match else { throw SavedTaskShortcutRules.Failure.unknownAlias }
        return match
    }

    private static func templates(matchingAlias alias: String, in context: ModelContext) throws -> [TaskTemplate] {
        // Select representatives before comparing aliases. An older physical
        // copy may still carry an alias the winning record no longer uses.
        let rows = try fetchPages(FetchDescriptor<TaskTemplate>(
            predicate: #Predicate { $0.supersededAt == nil },
            sortBy: [SortDescriptor(\TaskTemplate.instanceID)]), in: context)
        return SavedTaskMetadata.representatives(rows).filter {
            let key = $0.listing == .listed ? SavedTaskShortcutRules.aliasKey($0.quickEntryAlias) : $0.routineAlias
            return key == alias
        }
    }

    /// Match the library's global child representative rule, including copies
    /// whose templateId was changed before convergence. Filtering by parent
    /// alone could resurrect an old physical copy under its previous parent.
    private static func shortcutRecord(template: TaskTemplate, in context: ModelContext) throws -> ShortcutRecord? {
        let templateID = template.id
        guard template.listing == .listed || template.routineAlias != nil,
              try !SavedTaskMetadata.removed(templateID, in: context) else { return nil }
        let seeds = try context.fetch(FetchDescriptor<TaskTemplateItem>(
            predicate: #Predicate { $0.supersededAt == nil && $0.templateId == templateID }))
        let children = try SavedTaskMetadata.currentItems(from: seeds, in: context)
            .filter { $0.templateId == templateID }
        if template.routineAlias != nil, !children.isEmpty {
            return .routine(template, children.sorted {
                $0.order == $1.order ? $0.id.uuidString < $1.id.uuidString : $0.order < $1.order
            })
        }
        return template.libraryItem(in: children).map(ShortcutRecord.saved)
    }

    private static func insertTask(from item: TaskTemplateItem, on date: Date,
                                   in context: ModelContext) throws -> Task {
        let draft = try normalized(TemplateTaskDraft(item: item))
        let day = DayKey.startOfDay(for: date)
        let order = try BoundedQueryService.nextOrder(
            in: context, dayKey: DayKey.key(for: day), status: .todo)
        let task = Task(
            title: draft.title, note: draft.note.isEmpty ? nil : draft.note,
            status: .todo, plannedAt: day, order: order,
            priority: draft.priority.flatMap(TaskPriority.init(rawValue:)), tags: draft.tags,
            estimatedMinutes: draft.estimatedMinutes)
        task.savedTaskId = item.templateId
        task.sourceTemplateItemId = item.id
        task.savedLinkUpdatedAt = task.createdAt
        context.insert(task)
        for (index, title) in draft.checklistTitles.enumerated() {
            context.insert(TaskChecklistItem(taskId: task.id, title: title, order: Double(index + 1) * 100))
        }
        return task
    }

    public static func delete(id: UUID, expected: SavedTaskEntry? = nil, in context: ModelContext) throws {
        try PersistenceCommandService.perform(in: context) {
            let (source, item) = try resolve(id, in: context, includeHidden: true)
            if let expected {
                guard expected.id == id, expected.draft.id == item.id,
                      expected.version == max(source.updatedAt, item.updatedAt),
                      expected.listingVersion == source.listingUpdatedAt,
                      expected.categoryVersion == source.categoryUpdatedAt else { throw Failure.changed }
            }
            let now = Date()
            try SavedTaskMetadata.markRemoved(id: id, in: context, now: now)
            if !source.isLibraryOnly {
                source.pinIfLegacy(item, at: now)
                source.setListing(.removed, at: now)
                source.quickEntryAlias = nil
                source.updatedAt = SavedTaskMetadata.nextDate(after: source.updatedAt, now: now)
                return
            }
            // Delete all physical copies of the explicitly selected logical record.
            for item in try context.fetch(
                FetchDescriptor<TaskTemplateItem>(predicate: #Predicate { $0.templateId == id }))
            {
                context.delete(item)
            }
            for template in try context.fetch(
                FetchDescriptor<TaskTemplate>(predicate: #Predicate { $0.id == id }))
            {
                context.delete(template)
            }
        }
    }

    static func resolve(_ id: UUID, in context: ModelContext, includeHidden: Bool = false) throws -> (
        TaskTemplate, TaskTemplateItem
    ) {
        let templates = try context.fetch(
            FetchDescriptor<TaskTemplate>(predicate: #Predicate { $0.id == id }))
        let items = try context.fetch(
            FetchDescriptor<TaskTemplateItem>(predicate: #Predicate { $0.templateId == id }))
        let activeItems = SavedTaskMetadata.representatives(items)
        guard let template = SavedTaskMetadata.representatives(templates).first,
            try !SavedTaskMetadata.removed(id, in: context),
            let item = template.libraryItem(in: activeItems, includeHidden: includeHidden),
            try SavedTaskMetadata.currentItems(from: [item], in: context).first?.instanceID == item.instanceID
        else { throw Failure.unavailable }
        return (template, item)
    }

    static func normalized(_ draft: TemplateTaskDraft) throws -> TemplateTaskDraft {
        var result = draft
        result.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.title.isEmpty else { throw Failure.emptyTitle }
        guard TaskEstimateRules.isValid(draft.estimatedMinutes) else { throw Failure.invalidEstimate }
        result.note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        result.priority = draft.priority.flatMap { TaskPriority(rawValue: $0)?.rawValue }
        result.checklistTitles = draft.checklistTitles.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        return result
    }

}
