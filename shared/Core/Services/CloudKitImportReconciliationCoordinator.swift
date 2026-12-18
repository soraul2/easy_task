import Foundation
import Observation
import SwiftData

/// Coalesces local post-import work without changing CloudKit's transport policy.
/// The UI owns scheduling and invalidation. The worker owns its own context
/// until the pass is committed or discarded.
@MainActor
@Observable
@available(watchOS 11, *)
public final class CloudKitImportReconciliationCoordinator {
    public static let productionDebounce: Duration = .milliseconds(250)

    public private(set) var isPending = false
    public private(set) var isRunning = false
    public private(set) var isDeferringProcessing = false

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let waitForDelay: @MainActor (Duration) async throws -> Void
    @ObservationIgnored private let reconcile:
        @MainActor (CloudKitSyncEventSummary, ModelContext) async throws -> Void
    @ObservationIgnored private let onCompletion: @MainActor (CloudKitSyncEventSummary) -> Void
    @ObservationIgnored private let onFailure: @MainActor (any Error) -> Void
    @ObservationIgnored private var pendingSummary: CloudKitSyncEventSummary?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pendingTask: Swift.Task<Void, Never>?

    public convenience init(
        context: ModelContext,
        debounce: Duration = productionDebounce,
        activityCoordinator: TaskActivityImportCoordinator? = nil,
        onCompletion: @escaping @MainActor (CloudKitSyncEventSummary) -> Void,
        onFailure: @escaping @MainActor (any Error) -> Void = { _ in }
    ) {
        self.init(
            context: context,
            debounce: debounce,
            waitForDelay: { try await Swift.Task.sleep(for: $0) },
            reconcile: { summary, context in
                activityCoordinator?.generalPassStarted(for: summary)
                defer { activityCoordinator?.generalPassFinished(for: summary) }
                let result = try await ImportReconciliation.run(.general, in: context)
                if result.revision.isCurrent && !Swift.Task.isCancelled {
                    activityCoordinator?.didReconcile(summary, in: context)
                }
            },
            onCompletion: onCompletion,
            onFailure: onFailure
        )
    }

    init(
        context: ModelContext,
        debounce: Duration,
        waitForDelay: @escaping @MainActor (Duration) async throws -> Void,
        reconcile: @escaping @MainActor (CloudKitSyncEventSummary, ModelContext) async throws -> Void,
        onCompletion: @escaping @MainActor (CloudKitSyncEventSummary) -> Void,
        onFailure: @escaping @MainActor (any Error) -> Void = { _ in }
    ) {
        self.context = context
        self.debounce = debounce
        self.waitForDelay = waitForDelay
        self.reconcile = reconcile
        self.onCompletion = onCompletion
        self.onFailure = onFailure
    }

    deinit {
        pendingTask?.cancel()
    }

    public func schedule(after summary: CloudKitSyncEventSummary) {
        guard CloudKitSyncService.shouldReconcile(after: summary) else { return }
        if isRunning { cancelScheduledTask() }
        pendingSummary = summary
        isPending = true
        schedulePendingIfPossible()
    }

    /// Suspending an existing delay must retain the import it was going to process.
    public func setDefersProcessing(_ isDeferred: Bool) {
        guard isDeferringProcessing != isDeferred else { return }
        isDeferringProcessing = isDeferred
        cancelScheduledTask()
        if !isDeferred { schedulePendingIfPossible() }
    }

    public func cancel() {
        cancelScheduledTask()
        pendingSummary = nil
        isPending = false
    }
}

@available(watchOS 11, *)
private extension CloudKitImportReconciliationCoordinator {
    func cancelScheduledTask() {
        generation += 1
        pendingTask?.cancel()
        pendingTask = nil
    }

    func schedulePendingIfPossible() {
        guard !isDeferringProcessing, !isRunning, pendingSummary != nil else { return }
        cancelScheduledTask()
        let requestGeneration = generation
        pendingTask = Swift.Task { [weak self, debounce, waitForDelay] in
            do {
                try await waitForDelay(debounce)
                guard !Swift.Task.isCancelled else { return }
                await self?.runIfCurrent(requestGeneration)
            } catch is CancellationError {
                // A newer import, editing deferral, or explicit cancellation owns the request.
            } catch {
                guard !Swift.Task.isCancelled else { return }
                await self?.runIfCurrent(requestGeneration, delayFailure: error)
            }
        }
    }

    func runIfCurrent(_ requestGeneration: Int, delayFailure: (any Error)? = nil) async {
        guard generation == requestGeneration else { return }
        guard !isDeferringProcessing, let summary = pendingSummary else { return }
        // Keep the request and cancellation handle alive while the worker runs.
        // A newer generation owns pendingSummary if the main actor reenters.
        isRunning = true
        defer {
            pendingTask = nil
            isRunning = false
            schedulePendingIfPossible()
        }
        var failure: (any Error)?
        do {
            if let delayFailure { throw delayFailure }
            try await reconcile(summary, context)
        } catch ImportReconciliation.Failure.invalidated {
            return // retry the latest saved graph after the normal debounce
        } catch {
            failure = error
        }
        guard generation == requestGeneration, !Swift.Task.isCancelled else { return }
        pendingSummary = nil
        isPending = false
        if let failure { onFailure(failure) }
        // Imported rows may already be visible when local repairs fail.
        onCompletion(summary)
    }
}
