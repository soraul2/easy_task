import Foundation
import SwiftData

@available(watchOS 11, *)
public struct TaskActivityBackfillReport: Equatable, Sendable {
    public var scannedTasks: Int
    public var insertedActivities: Int

    public init(scannedTasks: Int = 0, insertedActivities: Int = 0) {
        self.scannedTasks = scannedTasks
        self.insertedActivities = insertedActivities
    }
}

/// Synchronous work on caller-owned models and context. The caller must remain
/// on that context's executor; contexts and persistent models must not cross actors.
@available(watchOS 11, *)
public enum TaskActivityBackfillService {
    public static let batchSize = 200

    @discardableResult
    public static func backfillLegacyCompletions(
        in context: ModelContext, createdAt: Date = Date()
    ) throws -> TaskActivityBackfillReport {
        try backfillLegacyCompletions(in: context, createdAt: createdAt,
                                      isCancelled: { false }, stablePendingScope: true)
    }

    @discardableResult
    public static func backfillLegacyCompletions(
        in context: ModelContext,
        createdAt: Date = Date(),
        isCancelled: () -> Bool
    ) throws -> TaskActivityBackfillReport {
        // Caller callbacks can edit/delete/save pending activities even when
        // they return false; rebuild the pending evidence after each callback.
        try backfillLegacyCompletions(in: context, createdAt: createdAt,
                                      isCancelled: isCancelled, stablePendingScope: false)
    }

    // The detached import worker exclusively owns its context. Its cancellation
    // probe cannot mutate pending activities, so retain the batched fast path.
    static func backfillImport(
        in context: ModelContext, isCancelled: () -> Bool
    ) throws -> TaskActivityBackfillReport {
        try backfillLegacyCompletions(in: context, createdAt: Date(),
                                      isCancelled: isCancelled, stablePendingScope: true)
    }

    private static func backfillLegacyCompletions(
        in context: ModelContext, createdAt: Date,
        isCancelled: () -> Bool, stablePendingScope: Bool
    ) throws -> TaskActivityBackfillReport {
        let stablePending = stablePendingScope
            ? TaskActivityService.StableLegacyPendingProof(in: context) : nil
        let doneStatus = TaskStatus.done.rawValue
        let pendingModels = context.insertedModelsArray +
            context.changedModelsArray +
            context.deletedModelsArray
        let pendingIdentifiers = Set(
            pendingModels.compactMap { ($0 as? Task)?.persistentModelID }
        )
        var seenPending: Set<PersistentIdentifier> = []
        let pendingTasks = (context.insertedModelsArray + context.changedModelsArray)
            .compactMap { $0 as? Task }
            .filter { seenPending.insert($0.persistentModelID).inserted }
        var offset = 0
        var report = TaskActivityBackfillReport()
        var pages = SavedTaskPages(context: context)

        while true {
            if isCancelled() { throw CancellationError() }
            let batch = try pages.fetch(offset: offset).map(SavedCompletionCandidate.init)
            // A caller callback can also save changes and leave the context clean.
            // Only reuse a page's positive matches in the no-callback overload.
            let knownCompletions: Set<PersistentIdentifier> = stablePendingScope
                ? knownRecordedCompletions(
                    in: context, candidates: batch, excluding: pendingIdentifiers, doneStatus: doneStatus
                ) : []

            for task in batch where
                !pendingIdentifiers.contains(task.persistentModelID) &&
                task.supersededAt == nil &&
                task.status == doneStatus {
                if isCancelled() { throw CancellationError() }
                guard let completedAt = task.completedAt else { continue }
                // A miss or a newly dirty context needs the current overlay.
                if !context.hasChanges, knownCompletions.contains(task.persistentModelID) {
                    report.scannedTasks += 1
                    continue
                }
                try backfill(
                    taskID: task.id,
                    completedAt: completedAt,
                    createdAt: createdAt,
                    context: context,
                    stablePending: stablePending,
                    report: &report
                )
            }

            guard batch.count == batchSize else { break }
            offset += batch.count
        }

        for task in pendingTasks where
            task.supersededAt == nil &&
            task.status == doneStatus {
            if isCancelled() { throw CancellationError() }
            guard let completedAt = task.completedAt else { continue }
            try backfill(
                taskID: task.id,
                completedAt: completedAt,
                createdAt: createdAt,
                context: context,
                stablePending: stablePending,
                report: &report
            )
        }
        return report
    }

    /// Scoped to one synchronous pass. A saved-only fetch on a dirty context can
    /// overwrite registered fields before the caller filters out pending rows.
    /// Recheck on each page because the previous page may have inserted activity.
    struct SavedTaskPages {
        private let context: ModelContext
        private var savedReader: ModelContext?

        init(context: ModelContext) { self.context = context }

        mutating func fetch(offset: Int) throws -> [Task] {
            let doneStatus = TaskStatus.done.rawValue
            var descriptor = FetchDescriptor<Task>(
                predicate: #Predicate<Task> { task in
                    task.supersededAt == nil &&
                        task.status == doneStatus &&
                        task.completedAt != nil
                },
                sortBy: [SortDescriptor(\Task.instanceID)]
            )
            descriptor.fetchOffset = offset
            descriptor.fetchLimit = batchSize
            descriptor.includePendingChanges = false
            guard context.hasChanges else { return try context.fetch(descriptor) }
            if let savedReader { return try savedReader.fetch(descriptor) }
            let reader = ModelContext(context.container)
            reader.autosaveEnabled = false
            savedReader = reader
            return try reader.fetch(descriptor)
        }
    }
}

@available(watchOS 11, *)
private extension TaskActivityBackfillService {
    struct SavedCompletionCandidate {
        let persistentModelID: PersistentIdentifier
        let id: UUID
        let status: String
        let completedAt: Date?
        let supersededAt: Date?

        init(_ task: Task) {
            persistentModelID = task.persistentModelID
            id = task.id
            status = task.status
            completedAt = task.completedAt
            supersededAt = task.supersededAt
        }
    }

    struct CompletionProofTarget {
        let persistentModelID: PersistentIdentifier
        let key: TaskActivitySnapshot
        let completedAt: Date
    }

    static func knownRecordedCompletions(
        in context: ModelContext, candidates: [SavedCompletionCandidate],
        excluding pendingIdentifiers: Set<PersistentIdentifier>, doneStatus: String
    ) -> Set<PersistentIdentifier> {
        guard !context.hasChanges else { return [] }
        let targets = candidates.compactMap { task -> CompletionProofTarget? in
            guard !pendingIdentifiers.contains(task.persistentModelID), task.supersededAt == nil,
                  task.status == doneStatus, let completion = task.completedAt,
                  completion.timeIntervalSinceReferenceDate.isFinite else { return nil }
            let day = TaskActivityRules.legacyDayKey(for: completion)
            guard DayKey.date(from: day) != nil else { return nil }
            return CompletionProofTarget(
                persistentModelID: task.persistentModelID,
                key: TaskActivitySnapshot(taskID: task.id, activityDayKey: day),
                completedAt: completion)
        }
        guard !targets.isEmpty else { return [] }
        // A capture and its UTC legacy projection can have different logical IDs.
        // Fetch by task instead. A capped page can only prove presence, not absence.
        let byTask = Dictionary(grouping: targets, by: \.key.taskID)
        let ids = Array(byTask.keys)
        var descriptor = FetchDescriptor<TaskCompletionActivity>(
            predicate: #Predicate { $0.supersededAt == nil && ids.contains($0.taskId) },
            sortBy: [SortDescriptor(\TaskCompletionActivity.instanceID)])
        descriptor.fetchLimit = batchSize
        descriptor.includePendingChanges = false
        // A failed advisory read falls back to the authoritative queries.
        guard let rows = try? context.fetch(descriptor), !context.hasChanges else { return [] }
        var proven: Set<PersistentIdentifier> = []
        for row in rows {
            guard row.supersededAt == nil, let matches = byTask[row.taskId] else { continue }
            for target in matches where row.activityDayKey == target.key.activityDayKey ||
                (TaskActivityRules.representsSameCompletion(row.occurredAt, target.completedAt) &&
                    TaskActivityService.isValidCapture(row)) {
                proven.insert(target.persistentModelID)
            }
        }
        return proven
    }

    static func backfill(
        taskID: UUID,
        completedAt: Date,
        createdAt: Date,
        context: ModelContext,
        stablePending: TaskActivityService.StableLegacyPendingProof?,
        report: inout TaskActivityBackfillReport
    ) throws {
        report.scannedTasks += 1
        let activityDayKey = TaskActivityRules.legacyDayKey(for: completedAt)
        let pending = stablePending ?? TaskActivityService.StableLegacyPendingProof(in: context)
        let inserted = try TaskActivityService.recordLegacyCompletion(
            taskID: taskID, activityDayKey: activityDayKey, occurredAt: completedAt,
            createdAt: createdAt, in: context, pending: pending)
        if inserted != nil { report.insertedActivities += 1 }
    }
}
