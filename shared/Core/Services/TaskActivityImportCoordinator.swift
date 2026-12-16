import Foundation
import Observation
import os
import SwiftData

@MainActor
@Observable
@available(watchOS 11, *)
public final class TaskActivityImportCoordinator {
    public static let productionDebounce: Duration = .seconds(2)

    public private(set) var isPending = false
    public private(set) var isRunning = false
    public private(set) var isDeferringProcessing = false
    public private(set) var lastReport: TaskActivityBackfillReport?
    public private(set) var errorMessage: String?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let onFailure: @MainActor (any Error) -> Void
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pendingTask: Swift.Task<Void, Never>?
    @ObservationIgnored private var pendingImportID: UUID?
    @ObservationIgnored private var checkedRevision: ActivityImportCheckpoint?
    @ObservationIgnored private(set) var lastIntegrityReport: TaskActivityIntegrityReport?

    public init(
        context: ModelContext,
        clock: any Clock<Duration> = ContinuousClock(),
        debounce: Duration = productionDebounce,
        onFailure: @escaping @MainActor (any Error) -> Void = { _ in }
    ) {
        self.context = context
        self.clock = clock
        self.debounce = debounce
        self.onFailure = onFailure
    }

    deinit {
        pendingTask?.cancel()
    }

    public func schedule(after summary: CloudKitSyncEventSummary) {
        guard CloudKitSyncService.shouldScheduleActivityReconciliation(
            after: summary
        ) else { return }
        pendingImportID = summary.identifier
        checkedRevision = nil
        isPending = true
        errorMessage = nil
        schedulePendingIfPossible()
    }

    /// The earlier general pass already checked activity integrity. Only reuse
    /// that result for the same import, context and unchanged task data.
    func didReconcile(_ summary: CloudKitSyncEventSummary, in checkedContext: ModelContext) {
        guard isPending, checkedContext === context,
              pendingImportID == summary.identifier else { return }
        checkedRevision = ActivityImportCheckpoint(container: context.container)
    }

    /// Keeps the requested backfill while the app is inactive or editing.
    public func setDefersProcessing(_ isDeferred: Bool) {
        guard isDeferringProcessing != isDeferred else { return }
        isDeferringProcessing = isDeferred
        if isDeferred { checkedRevision = nil }
        cancelScheduledTask()
        if !isDeferred { schedulePendingIfPossible() }
    }

    public func cancel() {
        cancelScheduledTask()
        clearRequest()
    }
}

@available(watchOS 11, *)
private extension TaskActivityImportCoordinator {
    func clearRequest() {
        isPending = false
        pendingImportID = nil
        checkedRevision = nil
    }

    func cancelScheduledTask() {
        generation += 1
        pendingTask?.cancel()
        pendingTask = nil
    }

    func schedulePendingIfPossible() {
        guard isPending, !isDeferringProcessing, !isRunning else { return }
        cancelScheduledTask()
        let requestGeneration = generation
        pendingTask = Swift.Task { [weak self, clock, debounce] in
            do {
                try await clock.sleep(for: debounce)
                guard !Swift.Task.isCancelled else { return }
                self?.runIfCurrent(requestGeneration)
            } catch is CancellationError {
                // A newer import, editing deferral, or explicit cancellation owns the request.
            } catch {
                guard !Swift.Task.isCancelled else { return }
                self?.recordFailure(error, generation: requestGeneration)
            }
        }
    }

    func runIfCurrent(_ requestGeneration: Int) {
        guard generation == requestGeneration else { return }
        pendingTask = nil
        guard isPending, !isDeferringProcessing else { return }
        // Keep observing through the backfill, including saves from another context.
        let checkpoint = context.hasChanges ? nil : checkedRevision
        clearRequest()
        isRunning = true
        defer {
            isRunning = false
            schedulePendingIfPossible()
        }

        do {
            var integrity: TaskActivityIntegrityReport?
            let report = try PersistenceCommandService.perform(in: context) {
                let backfill = try TaskActivityBackfillService.backfillLegacyCompletions(
                    in: context
                )
                if checkpoint?.isCurrent != true || backfill.insertedActivities > 0 {
                    integrity = try TaskActivityIntegrityService.reconcile(in: context)
                }
                return backfill
            }
            guard generation == requestGeneration else { return }
            lastIntegrityReport = integrity
            lastReport = report
            errorMessage = nil
        } catch {
            recordFailure(error, generation: requestGeneration)
        }
    }

    func recordFailure(_ error: any Error, generation requestGeneration: Int) {
        guard generation == requestGeneration else { return }
        pendingTask = nil
        clearRequest()
        isRunning = false
        errorMessage = "활동 기록을 정리하지 못했습니다."
        onFailure(error)
    }
}

/// A Watch companion command can save through a different ModelContext.
/// Observe this container's saves on the writer's queue only until the next pass.
@available(watchOS 11, *)
private final class ActivityImportCheckpoint {
    private let valid = OSAllocatedUnfairLock(initialState: true)
    private let observer: any NSObjectProtocol

    var isCurrent: Bool { valid.withLock { $0 } }

    init(container: ModelContainer) {
        let containerID = ObjectIdentifier(container)
        observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: nil
        ) { [valid] notification in
            guard let writer = notification.object as? ModelContext,
                  ObjectIdentifier(writer.container) == containerID else { return }
            valid.withLock { $0 = false }
        }
    }

    deinit { NotificationCenter.default.removeObserver(observer) }
}
