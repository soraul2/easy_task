import Foundation
import SwiftData
import os

/// A short-lived observation spanning a single import pass. Save notifications
/// are inspected on the writer's executor. The only shared mutable state is a
/// lock-protected Boolean; no context or model is retained by the observer.
@available(watchOS 11, *)
final class ImportStoreRevision: @unchecked Sendable {
    private let valid = OSAllocatedUnfairLock(initialState: true)
    private let observers: [any NSObjectProtocol]

    var isCurrent: Bool { valid.withLock { $0 } }

    init(container: ModelContainer, excluding context: ModelContext? = nil) {
        let containerID = ObjectIdentifier(container)
        let excludedID = context.map(ObjectIdentifier.init)
        let validity = valid
        observers = [ModelContext.willSave, ModelContext.didSave].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { notification in
                guard let writer = notification.object as? ModelContext,
                      ObjectIdentifier(writer) != excludedID,
                      ObjectIdentifier(writer.container) == containerID else { return }
                validity.withLock { $0 = false }
            }
        }
    }

    deinit { for observer in observers { NotificationCenter.default.removeObserver(observer) } }
}

@available(watchOS 11, *)
enum ImportReconciliation {
    enum Stage: Sendable {
        case general
        case completions(previous: ImportStoreRevision?)
    }

    struct Result: Sendable {
        let backfill: TaskActivityBackfillReport?
        let integrity: TaskActivityIntegrityReport?
        let refresh: ImportRegisteredChanges
        let didSave: Bool
        let revision: ImportStoreRevision
        let executedOnMainThread: Bool
    }

    enum Failure: Error { case invalidated }

    /// Only the container and value results cross executors. A new edit or
    /// competing save discards speculative work and leaves the request pending.
    @MainActor
    static func run(
        _ stage: Stage,
        in context: ModelContext,
        beforeCommit: @escaping @MainActor @Sendable () async throws -> Void = {}
    ) async throws -> Result {
        try Swift.Task.checkCancellation()
        if context.hasChanges {
            // Preserve the original command boundary for existing pending edits.
            try PersistenceCommandService.perform(in: context) {}
        }
        let container = context.container
        let validate: @MainActor @Sendable () async throws -> Void = {
            try await beforeCommit()
            guard !context.hasChanges else { throw Failure.invalidated }
        }
        let job = Swift.Task.detached(priority: .utility) {
            let worker = ImportReconciliationWorker(modelContainer: container)
            return try await worker.execute(stage, validate: validate)
        }
        let result = try await withTaskCancellationHandler {
            try await job.value
        } onCancel: {
            job.cancel()
        }
        // The commit already succeeded. Invalidate even if a registered row
        // cannot be reloaded, so the other readers still see the saved state.
        defer {
            switch stage {
            case .general:
                PersistenceCommandService.publishExternalSave(in: context)
            case .completions:
                if result.didSave { PersistenceCommandService.publishExternalSave(in: context, domains: .tasks) }
            }
        }
        // Include retired rows that disappear from active-only queries.
        // Never save values from a stale UI object.
        try result.refresh.reload(in: context)
        return result
    }
}

@ModelActor
@available(watchOS 11, *)
private actor ImportReconciliationWorker {
    private func prepare(
        _ stage: ImportReconciliation.Stage,
        revision: ImportStoreRevision
    ) throws -> (TaskActivityBackfillReport?, TaskActivityIntegrityReport?, Bool) {
        let onMain = Thread.isMainThread
        let cancelled = { Swift.Task.isCancelled || !revision.isCurrent }
        switch stage {
        case .general:
            try DataIntegrityService.reconcile(
                context: modelContext, saveChanges: false, backfillLegacyTaskActivity: false,
                scope: .live, inspectDiaryAttachment: DiaryAttachmentService.inspectReusingSuccessfulDecode,
                isCancelled: cancelled
            )
            return (nil, nil, onMain)
        case .completions(let previous):
            let backfill = try TaskActivityBackfillService.backfillImport(
                in: modelContext, isCancelled: cancelled
            )
            let integrity: TaskActivityIntegrityReport?
            if previous?.isCurrent == true && backfill.insertedActivities == 0 {
                integrity = nil
            } else {
                integrity = try TaskActivityIntegrityService.reconcile(in: modelContext, isCancelled: cancelled)
            }
            return (backfill, integrity, onMain)
        }
    }

    func execute(
        _ stage: ImportReconciliation.Stage,
        validate: @MainActor @Sendable () async throws -> Void
    ) async throws -> ImportReconciliation.Result {
        modelContext.autosaveEnabled = false
        let revision = ImportStoreRevision(container: modelContainer, excluding: modelContext)
        do {
            try Swift.Task.checkCancellation()
            let (backfill, integrity, onMain) = try prepare(stage, revision: revision)
            try Swift.Task.checkCancellation()
            try await validate()
            try Swift.Task.checkCancellation()
            guard revision.isCurrent else { throw ImportReconciliation.Failure.invalidated }
            let dirty = modelContext.hasChanges
            let refresh = ImportRegisteredChanges(changed: modelContext.changedModelsArray)
            if dirty { try modelContext.save() }
            return ImportReconciliation.Result(
                backfill: backfill, integrity: integrity, refresh: refresh, didSave: dirty,
                revision: revision, executedOnMainThread: onMain
            )
        } catch {
            modelContext.rollback()
            if error is CancellationError && !Swift.Task.isCancelled && !revision.isCurrent {
                throw ImportReconciliation.Failure.invalidated
            }
            throw error
        }
    }
}

/// A private save doesn't refresh every strongly held UI object. The owning
/// context re-fetches only its registered, clean rows, in bounded ID batches.
/// Neither the model nor its backing data travels with the reload request.
@available(watchOS 11, *)
struct ImportRegisteredChanges: Sendable {
    typealias Reload = @MainActor @Sendable (ModelContext) throws -> Void
    private let groups: [Reload]

    init(changed: [any PersistentModel]) {
        groups = Dictionary(grouping: changed, by: { $0.persistentModelID.entityName })
            .values.compactMap { rows in
                guard let first = rows.first else { return nil }
                return Self.reloadGroup(first, ids: rows.map(\.persistentModelID))
            }
    }

    private static func reloadGroup<Model: PersistentModel>(
        _ model: Model, ids: [PersistentIdentifier]
    ) -> Reload {
        { context in
            let held = ids.filter { id in
                let existing: Model? = context.registeredModel(for: id)
                return existing != nil
            }
            for start in stride(from: 0, to: held.count, by: 200) {
                let page = Array(held[start..<min(start + 200, held.count)])
                let descriptor = FetchDescriptor<Model>(predicate: #Predicate { page.contains($0.persistentModelID) })
                _ = try SavedModelPageReader.read(descriptor, in: context)
            }
        }
    }

    @MainActor
    func reload(in context: ModelContext) throws {
        for group in groups { try group(context) }
    }
}
