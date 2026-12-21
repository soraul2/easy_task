import Foundation
import SwiftData

/// A disposable, value-only progress index supplies intervals that span an entire query window.
/// All persistent reads stay on the owning context; batches yield so newer requests can cancel.
@MainActor
@available(watchOS 11, *)
public final class DailyActivityQueryService {
    private let context: ModelContext
    private let progressReader: DailyProgressIndexLoader
    private let reviewChanges: PersistenceViewRevision
    private var taskChanges: PersistenceViewRevision?
    private var progressIndex: [UUID: TaskProgressProjection]?
    private var progressCoverageStart: Date?
    private var progressSource: DailyProgressReadSource?
    private var readerGeneration = 0
    private let batchSize = 256

    public convenience init(context: ModelContext) {
        let container = context.container
        self.init(context: context, progressReader: { request in
            try await Self.readProgressIndex(request, in: container)
        })
    }

    init(context: ModelContext, progressReader: @escaping DailyProgressIndexLoader) {
        self.context = context
        self.progressReader = progressReader
        reviewChanges = PersistenceViewRevision(context: context, domains: .reviews)
        taskChanges = PersistenceViewRevision(context: context, domains: .tasks) { [weak self] in
            self?.invalidate()
        }
    }

    public func invalidate() {
        readerGeneration &+= 1
        progressIndex = nil
        progressCoverageStart = nil
        progressSource = nil
    }

    public func page(
        filter: ArchiveFilter,
        beforeDayKey: String? = nil,
        referenceDate: Date = Date()
    ) async throws -> ArchiveQueryPage {
        try Swift.Task.checkCancellation()
        let source = captureProgressSource()
        if source.hasChanges || (progressSource != nil && progressSource != source) { invalidate() }
        let requestGeneration = readerGeneration
        let reviewRevision = reviewChanges.value
        let range = ArchiveQueryRules.dayKeyRange(for: filter, referenceDate: referenceDate)
        let extent = try BoundedQueryService.archiveDayKeyExtent(basis: .completed, in: context)
        var activityFirst = FetchDescriptor<TaskCompletionActivity>(
            predicate: #Predicate { $0.supersededAt == nil },
            sortBy: [SortDescriptor(\TaskCompletionActivity.activityDayKey)]
        )
        activityFirst.fetchLimit = 1
        var focusFirst = FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.supersededAt == nil },
            sortBy: [SortDescriptor(\FocusSession.endedAt)]
        )
        focusFirst.fetchLimit = 1
        let startedKind = TaskProgressEventKind.started.rawValue
        var progressFirst = FetchDescriptor<TaskProgressEvent>(
            predicate: #Predicate { $0.supersededAt == nil && $0.kindRawValue == startedKind },
            sortBy: [SortDescriptor(\TaskProgressEvent.occurredAt)]
        )
        progressFirst.fetchLimit = 1
        let earliestProgress = try context.fetch(progressFirst).first?.occurredAt
        let sourceLower = [
            extent?.lowerBound,
            try context.fetch(activityFirst).first?.activityDayKey,
            try context.fetch(focusFirst).first.map { DayKey.key(for: $0.endedAt) },
            earliestProgress.map { DayKey.key(for: $0) },
        ].compactMap { $0 }.min()

        guard let lowerKey = range.lowerBound ?? sourceLower,
            let lowerDate = DayKey.date(from: lowerKey),
            var upperDate = DayKey.date(from: range.upperBound)
        else {
            try validate(source: source, generation: requestGeneration, reviewRevision: reviewRevision)
            return emptyPage
        }
        if let beforeDayKey, let before = DayKey.date(from: beforeDayKey) {
            upperDate = min(upperDate, DayKey.addingDays(-1, to: before))
        }
        var records: [ArchiveDayRecord] = []
        var attachments: [DiaryAttachment] = []
        var blocks: [DiaryBlock] = []
        while upperDate.timeIntervalSinceReferenceDate >= lowerDate.timeIntervalSinceReferenceDate,
              records.count < BoundedQueryService.archivePageSize {
            try Swift.Task.checkCancellation()
            let windowStart = max(lowerDate, DayKey.addingDays(-29, to: upperDate))
            let window = try await window(
                from: windowStart, through: upperDate, filter: filter,
                source: source, generation: requestGeneration)
            let selected = Array(window.records.prefix(BoundedQueryService.archivePageSize - records.count))
            records += selected
            let reviewIDs = Set(selected.compactMap { $0.review?.id })
            attachments += window.attachments.filter { reviewIDs.contains($0.reviewId) }
            blocks += window.blocks.filter { reviewIDs.contains($0.reviewId) }
            upperDate = DayKey.addingDays(-1, to: windowStart)
            await Swift.Task.yield()
        }
        let last = records.last?.dayKey
        let hasMore = records.count == BoundedQueryService.archivePageSize && (last ?? lowerKey) > lowerKey
        try validate(source: source, generation: requestGeneration, reviewRevision: reviewRevision)
        return ArchiveQueryPage(
            records: records, attachments: attachments, blocks: blocks,
            nextBeforeDayKey: hasMore ? last : nil, hasMore: hasMore
        )
    }

    private var emptyPage: ArchiveQueryPage {
        ArchiveQueryPage(records: [], attachments: [], blocks: [], nextBeforeDayKey: nil, hasMore: false)
    }

    private func captureProgressSource() -> DailyProgressReadSource {
        DailyProgressReadSource(context: context, revision: taskChanges?.value ?? 0)
    }

    private func validate(source: DailyProgressReadSource, generation: Int,
                          reviewRevision: Int? = nil) throws {
        try Swift.Task.checkCancellation()
        guard readerGeneration == generation, captureProgressSource() == source
        else { throw DailyActivityReadInvalidated.changed }
        if let reviewRevision, reviewChanges.value != reviewRevision {
            throw DailyActivityReadInvalidated.changed
        }
    }

    private func yieldAndValidate(_ source: DailyProgressReadSource, _ generation: Int,
                                  reviewRevision: Int? = nil) async throws {
        await Swift.Task.yield()
        try validate(source: source, generation: generation, reviewRevision: reviewRevision)
    }

    private func prepareProgressIndex(from lowerDate: Date, source: DailyProgressReadSource,
                                      generation: Int) async throws -> [UUID: TaskProgressProjection] {
        try validate(source: source, generation: generation)
        if !source.hasChanges, progressSource == source,
           let progressCoverageStart,
           progressCoverageStart.timeIntervalSinceReferenceDate <= lowerDate.timeIntervalSinceReferenceDate,
           let progressIndex {
            return progressIndex
        }
        let existing = !source.hasChanges && progressSource == source ? (progressIndex ?? [:]) : [:]
        let request = DailyProgressIndexRequest(
            from: lowerDate, existingTaskIDs: Set(existing.keys), excluding: Set(source.pending.keys),
            pending: source.pending.values.filter { ($0.roles & 4) == 0 }.map(\.snapshot))
        let index = try await progressReader(request)
        try validate(source: source, generation: generation)
        // Dirty overlays belong to this request, including unrelated unsaved drafts.
        guard !source.hasChanges else { return index }
        let merged = (progressIndex ?? [:]).merging(index) { _, new in new }
        progressIndex = merged
        progressSource = source
        progressCoverageStart = min(progressCoverageStart ?? lowerDate, lowerDate)
        return merged
    }

    static func readProgressIndex(_ request: DailyProgressIndexRequest,
                                  in container: ModelContainer) async throws -> [UUID: TaskProgressProjection] {
        // A dedicated context enumerates once instead of repeatedly offset-scanning the same history.
        // Only immutable projections cross back to the UI's actor.
        let read = Swift.Task.detached(priority: .userInitiated) {
            let reader = DailyProgressIndexReader(modelContainer: container)
            return try await reader.read(
                from: request.from, existingTaskIDs: request.existingTaskIDs,
                excluding: request.excluding, pending: request.pending)
        }
        return try await withTaskCancellationHandler {
            try await read.value
        } onCancel: {
            read.cancel()
        }
    }

    // The calendar math and locale-aware sort only need immutable values. Keep
    // SwiftData objects on the owning actor, including pending editor changes.
    @concurrent
    private static func progressFacts(_ progress: [UUID: TaskProgressProjection],
                                      from start: Date, through end: Date) async throws
        -> [String: [UUID: DailyActivityEvidence]]
    {
        var facts: [String: [UUID: DailyActivityEvidence]] = [:]
        let calendar = DayKey.calendar
        var keys: [Date: String] = [:]
        for (taskID, projection) in progress {
            try Swift.Task.checkCancellation()
            let progressByDay = DailyActivityRules.progressEvidenceByDay(
                projection, from: start, through: end, calendar: calendar)
            for (day, evidence) in progressByDay {
                let key = keys[day] ?? DayKey.key(for: day, calendar: calendar)
                keys[day] = key
                facts[key, default: [:]][taskID] = evidence
            }
        }
        return facts
    }

    @concurrent
    private static func sortedEntries(_ entries: [DailyActivityEntry], matchedTaskIDs: Set<UUID>)
        async throws -> [DailyActivityEntry]
    {
        try Swift.Task.checkCancellation()
        return entries.sorted {
            if matchedTaskIDs.contains($0.id) != matchedTaskIDs.contains($1.id) {
                return matchedTaskIDs.contains($0.id)
            }
            if $0.evidence.completed != $1.evidence.completed { return $0.evidence.completed }
            if $0.title != $1.title {
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private func window(from start: Date, through end: Date, filter: ArchiveFilter,
                        source: DailyProgressReadSource, generation: Int) async throws
        -> ArchiveQueryPage
    {
        let progress = try await prepareProgressIndex(from: start, source: source, generation: generation)
        let lower = DayKey.key(for: start)
        let upper = DayKey.key(for: end)
        let endExclusive = DayKey.addingDays(1, to: end)
        var facts = try await Self.progressFacts(progress, from: start, through: end)
        try validate(source: source, generation: generation)
        let activities = try await fetch(
            FetchDescriptor<TaskCompletionActivity>(
                predicate: #Predicate {
                    $0.supersededAt == nil && $0.activityDayKey >= lower && $0.activityDayKey <= upper
                }, sortBy: [SortDescriptor(\TaskCompletionActivity.instanceID)]
            ))
        var activityIDs: Set<UUID> = []
        for (offset, activity) in activities.enumerated() {
            if offset > 0, offset.isMultiple(of: batchSize) {
                try await yieldAndValidate(source, generation)
            }
            activityIDs.insert(activity.taskId)
            guard let origin = TaskCompletionActivityOrigin(rawValue: activity.originRawValue) else {
                continue
            }
            if origin == .captured {
                facts[activity.activityDayKey, default: [:]][activity.taskId, default: .init()].completed =
                    true
            } else {
                facts[activity.activityDayKey, default: [:]][activity.taskId, default: .init()]
                    .legacyCompletion = true
            }
        }

        let focusCandidates = try await fetch(
            FetchDescriptor<FocusSession>(
                predicate: #Predicate {
                    $0.supersededAt == nil && $0.endedAt >= start && $0.endedAt < endExclusive
                },
                sortBy: [SortDescriptor(\FocusSession.instanceID)]
            ))
        for ids in chunks(Array(Set(focusCandidates.map(\.id)))) {
            let focusVersions = try await fetch(
                FetchDescriptor<FocusSession>(
                    predicate: #Predicate { $0.supersededAt == nil && ids.contains($0.id) },
                    sortBy: [SortDescriptor(\FocusSession.instanceID)]
                ))
            for rows in Dictionary(grouping: focusVersions, by: \.id).values {
                let representative = rows.max {
                    if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
                    return $0.instanceID.uuidString < $1.instanceID.uuidString
                }
                guard let session = representative,
                    session.endedAt.timeIntervalSinceReferenceDate >= start.timeIntervalSinceReferenceDate,
                    session.endedAt < endExclusive, session.focusedDurationSeconds > 0,
                    session.endedAt.timeIntervalSinceReferenceDate >= session.startedAt.timeIntervalSinceReferenceDate,
                    FocusSessionOutcome(rawValue: session.outcomeRawValue) != nil else { continue }
                let key = DayKey.key(for: session.endedAt)
                facts[key, default: [:]][session.taskId, default: .init()].focusSeconds +=
                    session.focusedDurationSeconds
                facts[key, default: [:]][session.taskId, default: .init()].focusSessionCount += 1
            }
            try await yieldAndValidate(source, generation)
        }

        let legacyIDs = try await legacyCandidates(from: lower, through: upper,
            excluding: activityIDs, source: source, generation: generation)
        let taskIDs = Set(facts.values.flatMap { $0.keys }).union(legacyIDs)
        let query = filter.normalizedSearchText
        let hasSearch = !query.isEmpty
        var tasks: [UUID: Task] = [:]
        var checklistByTask: [UUID: [TaskChecklistItem]] = [:]
        // Each ID belongs to exactly one batch, including all its active versions.
        // Most batches are shorter than the page size and fetch() won't yield.
        for ids in chunks(Array(taskIDs)) {
            let taskRows = try await fetch(
                FetchDescriptor<Task>(
                    predicate: #Predicate { $0.supersededAt == nil && ids.contains($0.id) },
                    sortBy: [SortDescriptor(\Task.instanceID)]
                ))
            for task in ArchiveQueryRules.representativeTasks(taskRows) {
                tasks[task.id] = task
                // Resolve the current representative once, even when a previous
                // version is done and its current version was reopened.
                if legacyIDs.contains(task.id), task.status == TaskStatus.done.rawValue {
                    let key = TaskHistoryDateRules.completionDate(for: task).dayKey
                    if lower <= key, key <= upper {
                        facts[key, default: [:]][task.id, default: .init()].legacyCompletion = true
                    }
                }
            }
            if hasSearch {
                for item in try TaskChecklistService.items(for: ids, in: context) {
                    checklistByTask[item.taskId, default: []].append(item)
                }
            }
            try await yieldAndValidate(source, generation)
        }
        let reviewRevision = reviewChanges.value
        let reviews = try BoundedQueryService.archiveReviews(from: lower, through: upper, in: context)
        let attachments = try BoundedQueryService.archiveAttachments(
            reviewIDs: reviews.map(\.id), in: context)
        let blocks = try BoundedQueryService.archiveBlocks(reviewIDs: reviews.map(\.id), in: context)
        let contentIDs = Set(attachments.map(\.reviewId)).union(
            blocks.filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !($0.imageFileName ?? "").isEmpty
            }.map(\.reviewId))
        let reviewsByDay = Dictionary(
            grouping: reviews.filter {
                DailyReviewRules.hasContent($0) || contentIDs.contains($0.id)
            }, by: \.dayKey
        ).compactMapValues { rows in
            rows.max {
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
                return $0.instanceID.uuidString < $1.instanceID.uuidString
            }
        }

        var records: [ArchiveDayRecord] = []
        for day in Set(facts.keys).union(reviewsByDay.keys).sorted(by: >) {
            let dayFacts = facts[day] ?? [:]
            let review = reviewsByDay[day]
            var matchedTaskIDs: Set<UUID> = []
            if hasSearch, filter.scope.includesTasks {
                for (offset, id) in dayFacts.keys.enumerated() {
                    if offset > 0, offset.isMultiple(of: batchSize) {
                        try await yieldAndValidate(source, generation, reviewRevision: reviewRevision)
                    }
                    if let task = tasks[id] {
                        if ArchiveQueryRules.matchesSearch(task, checklistItems: checklistByTask[id] ?? [], query: query) {
                            matchedTaskIDs.insert(id)
                        }
                    } else if ArchiveQueryRules.contains("현재 작업 정보 없음", query: query) {
                        matchedTaskIDs.insert(id)
                    }
                }
            }
            let reviewMatch =
                hasSearch && filter.scope.includesReviews
                && (review.map { ArchiveQueryRules.matchesSearch($0, query: query) } ?? false)
            let matches =
                hasSearch
                ? (!matchedTaskIDs.isEmpty || reviewMatch)
                : ((filter.scope.includesTasks && !dayFacts.isEmpty)
                    || (filter.scope.includesReviews && review != nil))
            guard matches else { continue }
            var unsorted: [DailyActivityEntry] = []
            unsorted.reserveCapacity(dayFacts.count)
            for (id, evidence) in dayFacts {
                if !unsorted.isEmpty, unsorted.count.isMultiple(of: batchSize) {
                    try await yieldAndValidate(source, generation, reviewRevision: reviewRevision)
                }
                unsorted.append(DailyActivityEntry(
                    id: id, title: tasks[id]?.title ?? "현재 작업 정보 없음", note: tasks[id]?.note,
                    evidence: evidence, canOpenTask: tasks[id] != nil,
                    matchingChecklistTitles: hasSearch
                        ? (checklistByTask[id] ?? []).filter {
                            ArchiveQueryRules.contains($0.title, query: query)
                        }.map(\.title) : [], searchQuery: query,
                    currentStatusRawValue: tasks[id]?.status
                ))
            }
            let entries = try await Self.sortedEntries(unsorted, matchedTaskIDs: matchedTaskIDs)
            try validate(source: source, generation: generation, reviewRevision: reviewRevision)
            records.append(
                ArchiveDayRecord(
                    dayKey: day, tasks: entries.compactMap { tasks[$0.id] }, review: review,
                    matchedTaskIDs: matchedTaskIDs, reviewMatchesSearch: reviewMatch,
                    hasSearchQuery: hasSearch, activityEntries: entries
                ))
        }
        return ArchiveQueryPage(
            records: records, attachments: attachments, blocks: blocks, nextBeforeDayKey: nil, hasMore: false)
    }

    /// Old completions are visible only if there is no canonical activity
    /// on any date. IDs with an activity in this window need no second lookup.
    private func legacyCandidates(from lower: String, through upper: String,
                                  excluding activityIDs: Set<UUID>, source: DailyProgressReadSource,
                                  generation: Int) async throws -> Set<UUID> {
        var candidates: Set<UUID> = []
        for query in BoundedQueryService.archiveTaskCandidates(from: lower, through: upper, basis: .completed) {
            var descriptor = query.descriptor
            descriptor.sortBy = [SortDescriptor(\Task.instanceID)]
            let rows = try await fetch(descriptor)
            try validate(source: source, generation: generation)
            for (offset, task) in rows.enumerated() {
                if offset > 0, offset.isMultiple(of: batchSize) {
                    try await yieldAndValidate(source, generation)
                }
                if !activityIDs.contains(task.id), query.include(task) {
                    candidates.insert(task.id)
                }
            }
        }
        for ids in chunks(Array(candidates)) {
            let rows = try await fetch(
                FetchDescriptor<TaskCompletionActivity>(
                    predicate: #Predicate { $0.supersededAt == nil && ids.contains($0.taskId) },
                    sortBy: [SortDescriptor(\TaskCompletionActivity.instanceID)]
                ))
            candidates.subtract(rows.map(\.taskId))
            try await yieldAndValidate(source, generation)
        }
        return candidates
    }

    private func chunks(_ ids: [UUID]) -> [[UUID]] {
        stride(from: 0, to: ids.count, by: 100).map { Array(ids[$0..<min($0 + 100, ids.count)]) }
    }

    private func fetch<Model: PersistentModel>(_ descriptor: FetchDescriptor<Model>) async throws -> [Model] {
        let startedClean = !context.hasChanges
        var result: [Model] = []
        try await batches(descriptor) { result += $0 }
        // The saved fetch already applied its predicate. A save invalidates
        // the request through the observed revision; only drafts need overlay.
        if startedClean, !context.hasChanges { return result }
        // A batch yield can change a registered row without changing the
        // progress source (for example while an unrelated draft is pending).
        // Recheck the current window and overlay edits made during the scan.
        result += (context.insertedModelsArray + context.changedModelsArray)
            .compactMap { $0 as? Model }
        let deletedIDs = Set(context.deletedModelsArray.map(\.persistentModelID))
        var seen: Set<PersistentIdentifier> = []
        return try result.filter {
            guard !deletedIDs.contains($0.persistentModelID),
                  seen.insert($0.persistentModelID).inserted else { return false }
            return try descriptor.predicate?.evaluate($0) ?? true
        }
    }

    private func batches<Model: PersistentModel>(
        _ source: FetchDescriptor<Model>,
        consume: ([Model]) -> Void
    ) async throws {
        let generation = readerGeneration
        let pending = context.insertedModelsArray + context.changedModelsArray + context.deletedModelsArray
        let pendingIDs = Set(pending.compactMap { ($0 as? Model)?.persistentModelID })
        let deletedIDs = Set(context.deletedModelsArray.map(\.persistentModelID))
        var descriptor = source
        descriptor.fetchLimit = batchSize
        var offset = 0
        while true {
            try Swift.Task.checkCancellation()
            descriptor.fetchOffset = offset
            let page = try SavedModelPageReader.read(descriptor, in: context, excluding: pendingIDs)
            consume(page.rows)
            if page.fetchedCount < batchSize { break }
            offset += page.fetchedCount
            await Swift.Task.yield()
            // A command may have deleted a registered row while this request
            // was suspended. Reject it before reading any fields of that row.
            guard generation == readerGeneration else { throw DailyActivityReadInvalidated.changed }
        }
        var seen = Set<PersistentIdentifier>()
        let pendingRows = try pending.compactMap { $0 as? Model }.filter {
            guard !deletedIDs.contains($0.persistentModelID), seen.insert($0.persistentModelID).inserted
            else { return false }
            return try source.predicate?.evaluate($0) ?? true
        }
        consume(pendingRows)
        try Swift.Task.checkCancellation()
    }
}

@available(watchOS 11, *)
enum DailyActivityReadInvalidated: Error { case changed }

@available(watchOS 11, *)
struct DailyProgressIndexRequest: Sendable {
    let from: Date
    let existingTaskIDs: Set<UUID>
    let excluding: Set<PersistentIdentifier>
    let pending: [TaskProgressEventSnapshot]
}

@available(watchOS 11, *)
typealias DailyProgressIndexLoader = @MainActor (DailyProgressIndexRequest) async throws
    -> [UUID: TaskProgressProjection]

@available(watchOS 11, *)
private struct DailyProgressPendingValue: Equatable {
    let roles: Int
    let snapshot: TaskProgressEventSnapshot

    static func == (lhs: Self, rhs: Self) -> Bool {
        let a = lhs.snapshot
        let b = rhs.snapshot
        guard lhs.roles == rhs.roles, a.id == b.id, a.instanceID == b.instanceID,
              a.taskId == b.taskId, a.kindRawValue == b.kindRawValue, a.originRawValue == b.originRawValue
        else { return false }
        return a.occurredAt.timeIntervalSinceReferenceDate.bitPattern == b.occurredAt.timeIntervalSinceReferenceDate.bitPattern
            && a.createdAt.timeIntervalSinceReferenceDate.bitPattern == b.createdAt.timeIntervalSinceReferenceDate.bitPattern
            && a.updatedAt.timeIntervalSinceReferenceDate.bitPattern == b.updatedAt.timeIntervalSinceReferenceDate.bitPattern
            && a.supersededAt?.timeIntervalSinceReferenceDate.bitPattern == b.supersededAt?.timeIntervalSinceReferenceDate.bitPattern
    }
}

@available(watchOS 11, *)
private struct DailyProgressReadSource: Equatable {
    let revision: Int
    let hasChanges: Bool
    let pending: [PersistentIdentifier: DailyProgressPendingValue]

    @MainActor
    init(context: ModelContext, revision: Int) {
        self.revision = revision
        hasChanges = context.hasChanges
        let groups = [(context.insertedModelsArray, 1), (context.changedModelsArray, 2),
                      (context.deletedModelsArray, 4)]
        var roles: [PersistentIdentifier: Int] = [:]
        for (models, role) in groups {
            for case let event as TaskProgressEvent in models {
                roles[event.persistentModelID, default: 0] |= role
            }
        }
        var values: [PersistentIdentifier: DailyProgressPendingValue] = [:]
        for (models, _) in groups {
            for case let event as TaskProgressEvent in models {
                values[event.persistentModelID] = DailyProgressPendingValue(
                    roles: roles[event.persistentModelID] ?? 0, snapshot: TaskProgressEventSnapshot(event))
            }
        }
        pending = values
    }
}

@ModelActor
@available(watchOS 11, *)
private actor DailyProgressIndexReader {
    func read(
        from lowerDate: Date,
        existingTaskIDs: Set<UUID>,
        excluding identifiers: Set<PersistentIdentifier>,
        pending: [TaskProgressEventSnapshot]
    ) throws -> [UUID: TaskProgressProjection] {
        // Any closed interval overlapping this range has a stop on/after its lower bound.
        // Open intervals contribute only their start day. Do not impose an upper bound here:
        // a stop after the requested window can close an interval spanning the whole window.
        let candidates = FetchDescriptor<TaskProgressEvent>(
            predicate: #Predicate {
                $0.supersededAt == nil && $0.occurredAt >= lowerDate
            })
        var groups: [UUID: [TaskProgressEventSnapshot]] = [:]
        try modelContext.enumerate(candidates, batchSize: 256) { event in
            try Swift.Task.checkCancellation()
            guard !identifiers.contains(event.persistentModelID),
                  !existingTaskIDs.contains(event.taskId) else { return }
            groups[event.taskId, default: []].append(TaskProgressEventSnapshot(event))
        }
        var taskIDs = Set(groups.keys)
        taskIDs.formUnion(
            pending.filter {
                $0.supersededAt == nil
                    && $0.occurredAt.timeIntervalSinceReferenceDate >= lowerDate.timeIntervalSinceReferenceDate
            }.map(\.taskId))
        taskIDs.subtract(existingTaskIDs)
        guard !taskIDs.isEmpty else { return [:] }

        // Reuse the snapshots above. Only earlier history is missing, including
        // starts before the window or older versions of an event already seen.
        var earlier = FetchDescriptor<TaskProgressEvent>(
            predicate: #Predicate { $0.supersededAt == nil && $0.occurredAt < lowerDate })
        earlier.fetchLimit = 1
        if try !modelContext.fetchIdentifiers(earlier).isEmpty {
            let ids = Array(taskIDs)
            for offset in stride(from: 0, to: ids.count, by: 100) {
                try Swift.Task.checkCancellation()
                let batch = Array(ids[offset..<min(offset + 100, ids.count)])
                let descriptor = FetchDescriptor<TaskProgressEvent>(
                    predicate: #Predicate {
                        $0.supersededAt == nil && $0.occurredAt < lowerDate && batch.contains($0.taskId)
                    })
                try modelContext.enumerate(descriptor, batchSize: 256) { event in
                    try Swift.Task.checkCancellation()
                    guard !identifiers.contains(event.persistentModelID) else { return }
                    groups[event.taskId, default: []].append(TaskProgressEventSnapshot(event))
                }
            }
        }
        for event in pending where taskIDs.contains(event.taskId) {
            groups[event.taskId, default: []].append(event)
        }
        var index: [UUID: TaskProgressProjection] = [:]
        for taskID in taskIDs {
            try Swift.Task.checkCancellation()
            index[taskID] = TaskProgressEventRules.projection(snapshots: groups.removeValue(forKey: taskID) ?? [])
        }
        return index
    }
}
