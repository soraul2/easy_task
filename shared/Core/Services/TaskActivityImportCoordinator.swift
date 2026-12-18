import Foundation
import Observation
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
    @ObservationIgnored private var generalImportID: UUID?
    @ObservationIgnored private var delayElapsed = false
    @ObservationIgnored private var checkedRevision: ImportStoreRevision?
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
        if isRunning { cancelScheduledTask() }
        delayElapsed = false
        pendingImportID = summary.identifier
        checkedRevision = nil
        isPending = true
        errorMessage = nil
        schedulePendingIfPossible()
    }

    // A long general pass may outlive the 2 s delay. Let it finish before
    // starting the second reader, and do not pay the debounce twice.
    func generalPassStarted(for summary: CloudKitSyncEventSummary) {
        generalImportID = summary.identifier
    }

    func generalPassFinished(for summary: CloudKitSyncEventSummary) {
        guard generalImportID == summary.identifier else { return }
        generalImportID = nil
        if delayElapsed { schedulePendingIfPossible() }
    }

    /// The earlier general pass already checked activity integrity. Only reuse
    /// that result for the same import, context and unchanged task data.
    func didReconcile(_ summary: CloudKitSyncEventSummary, in checkedContext: ModelContext) {
        guard isPending, checkedContext === context,
              pendingImportID == summary.identifier else { return }
        checkedRevision = ImportStoreRevision(container: context.container)
    }

    /// Keeps the requested backfill while the app is inactive or editing.
    public func setDefersProcessing(_ isDeferred: Bool) {
        guard isDeferringProcessing != isDeferred else { return }
        isDeferringProcessing = isDeferred
        if isDeferred { checkedRevision = nil; delayElapsed = false }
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
        delayElapsed = false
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
        let wait = !delayElapsed
        pendingTask = Swift.Task { [weak self, clock, debounce] in
            do {
                if wait { try await clock.sleep(for: debounce) }
                guard !Swift.Task.isCancelled else { return }
                await self?.runIfCurrent(requestGeneration)
            } catch is CancellationError {
                // A newer import, editing deferral, or explicit cancellation owns the request.
            } catch {
                guard !Swift.Task.isCancelled else { return }
                self?.recordFailure(error, generation: requestGeneration)
            }
        }
    }

    func runIfCurrent(_ requestGeneration: Int) async {
        guard generation == requestGeneration, isPending, !isDeferringProcessing else { return }
        if generalImportID == pendingImportID {
            delayElapsed = true
            pendingTask = nil
            return
        }
        delayElapsed = false
        let checkpoint = context.hasChanges ? nil : checkedRevision
        isRunning = true
        defer {
            pendingTask = nil
            isRunning = false
            schedulePendingIfPossible()
        }
        do {
            let result = try await ImportReconciliation.run(.completions(previous: checkpoint), in: context)
            guard generation == requestGeneration, !Swift.Task.isCancelled else { return }
            clearRequest()
            lastIntegrityReport = result.integrity
            lastReport = result.backfill
            errorMessage = nil
        } catch ImportReconciliation.Failure.invalidated {
            checkedRevision = nil
        } catch {
            recordFailure(error, generation: requestGeneration)
        }
    }

    func recordFailure(_ error: any Error, generation requestGeneration: Int) {
        guard generation == requestGeneration else { return }
        pendingTask = nil
        clearRequest()
        errorMessage = "활동 기록을 정리하지 못했습니다."
        onFailure(error)
    }
}
