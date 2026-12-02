import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Test @MainActor
func cloudImportCoordinatorCoalescesOnlyCompletedSuccessfulImports() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let probe = ImportReconciliationProbe()
    let coordinator = importCoordinator(context: context, probe: probe)
    let first = successfulCoordinatorImport()
    let latest = successfulCoordinatorImport()

    coordinator.schedule(after: first)
    coordinator.schedule(after: latest)
    for summary in [
        CloudKitSyncEventSummary(kind: .import, isCompleted: false, succeeded: false),
        CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: false),
        CloudKitSyncEventSummary(kind: .export, isCompleted: true, succeeded: true),
        CloudKitSyncEventSummary(kind: .setup, isCompleted: true, succeeded: true)
    ] {
        coordinator.schedule(after: summary)
    }

    try await waitForImportCoordinator { probe.completed.count == 1 }
    #expect(probe.reconciled == [latest.identifier])
    #expect(probe.completed == [latest.identifier])
    #expect(probe.failures == 0)
    #expect(!coordinator.isPending)
    #expect(!coordinator.isRunning)
}

@Test @MainActor
func cloudImportCoordinatorRetainsLatestImportWhileDeferred() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let probe = ImportReconciliationProbe()
    let coordinator = importCoordinator(context: container.mainContext, probe: probe)
    coordinator.setDefersProcessing(true)
    coordinator.schedule(after: successfulCoordinatorImport())
    let latest = successfulCoordinatorImport()
    coordinator.schedule(after: latest)
    await yieldForImportCoordinator()

    #expect(coordinator.isPending)
    #expect(coordinator.isDeferringProcessing)
    #expect(probe.reconciled.isEmpty)
    #expect(probe.completed.isEmpty)

    coordinator.setDefersProcessing(false)
    // Repeating the same state must not cancel the newly resumed request.
    coordinator.setDefersProcessing(false)
    try await waitForImportCoordinator { probe.completed.count == 1 }
    #expect(probe.reconciled == [latest.identifier])
    #expect(probe.completed == [latest.identifier])
    #expect(!coordinator.isPending)
}

@Test @MainActor
func cloudImportCoordinatorDefersAnAlreadySleepingRequestWithoutLosingIt() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let probe = ImportReconciliationProbe()
    let delay = ImportCoordinatorDelayGate()
    let coordinator = CloudKitImportReconciliationCoordinator(
        context: context,
        debounce: .milliseconds(250),
        waitForDelay: delay.wait,
        reconcile: { summary, observedContext in
            #expect(observedContext === context)
            probe.reconciled.append(summary.identifier)
        },
        onCompletion: { probe.completed.append($0.identifier) }
    )
    let first = successfulCoordinatorImport()
    coordinator.schedule(after: first)
    try await waitForImportCoordinator { delay.count == 1 }

    coordinator.setDefersProcessing(true)
    // This test delay deliberately ignores cancellation, modeling a stale wakeup.
    delay.resumeAll()
    await yieldForImportCoordinator()
    #expect(probe.reconciled.isEmpty)
    #expect(coordinator.isPending)
    let latest = successfulCoordinatorImport()
    coordinator.schedule(after: latest)

    coordinator.setDefersProcessing(false)
    try await waitForImportCoordinator { delay.count == 1 }
    delay.resumeAll()
    try await waitForImportCoordinator { probe.completed.count == 1 }
    #expect(probe.reconciled == [latest.identifier])
    #expect(probe.completed == [latest.identifier])
    #expect(!coordinator.isPending)
}

@Test @MainActor
func cloudImportCoordinatorFailureCompletesOnceAndAllowsALaterImport() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let probe = ImportReconciliationProbe()
    let coordinator = CloudKitImportReconciliationCoordinator(
        context: context,
        debounce: .zero,
        waitForDelay: { try await Swift.Task.sleep(for: $0) },
        reconcile: { summary, observedContext in
            probe.reconciled.append(summary.identifier)
            if probe.reconciled.count == 1 { throw ImportCoordinatorFailure.injected }
            try CloudKitSyncService.reconcileIfNeeded(after: summary, context: observedContext)
        },
        onCompletion: { probe.completed.append($0.identifier) },
        onFailure: { error in
            #expect(error as? ImportCoordinatorFailure == .injected)
            probe.failures += 1
        }
    )
    let failed = successfulCoordinatorImport()
    coordinator.schedule(after: failed)
    try await waitForImportCoordinator { probe.completed.count == 1 }
    await yieldForImportCoordinator()
    #expect(probe.failures == 1)
    #expect(probe.reconciled == [failed.identifier])
    #expect(probe.completed == [failed.identifier])
    #expect(!coordinator.isPending)
    #expect(!coordinator.isRunning)

    let recovered = successfulCoordinatorImport()
    coordinator.schedule(after: recovered)
    try await waitForImportCoordinator { probe.completed.count == 2 }
    #expect(probe.reconciled == [failed.identifier, recovered.identifier])
    #expect(probe.completed == [failed.identifier, recovered.identifier])
    #expect(probe.failures == 1)
    #expect(!context.hasChanges)
}

@Test @MainActor
func cloudImportCoordinatorDelayFailureDoesNotRetryForever() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let probe = ImportReconciliationProbe()
    let coordinator = CloudKitImportReconciliationCoordinator(
        context: container.mainContext,
        debounce: .zero,
        waitForDelay: { _ in throw ImportCoordinatorFailure.injected },
        reconcile: { summary, _ in probe.reconciled.append(summary.identifier) },
        onCompletion: { probe.completed.append($0.identifier) },
        onFailure: { _ in probe.failures += 1 }
    )
    let summary = successfulCoordinatorImport()
    coordinator.schedule(after: summary)
    try await waitForImportCoordinator { probe.completed.count == 1 }
    await yieldForImportCoordinator()
    #expect(probe.reconciled.isEmpty)
    #expect(probe.completed == [summary.identifier])
    #expect(probe.failures == 1)
    #expect(!coordinator.isPending)
    #expect(!coordinator.isRunning)
}

@Test @MainActor
func cloudImportCoordinatorPreservesRealDuplicateConvergenceAndPendingEdits() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    // Keep the draft unsaved until reconciliation even when other parallel tests
    // hold the main actor long enough for SwiftData's autosave timer to fire.
    context.autosaveEnabled = false
    let logicalID = UUID()
    let day = Date(timeIntervalSince1970: 1_786_752_000)
    let older = Task(id: logicalID, title: "이전 작업", plannedAt: day, order: 100,
                     createdAt: day, updatedAt: day.addingTimeInterval(1))
    let newer = Task(id: logicalID, title: "최신 작업", plannedAt: day, order: 100,
                     createdAt: day, updatedAt: day.addingTimeInterval(2))
    let memo = Memo(content: "저장 전 메모")
    context.insert(older)
    context.insert(newer)
    context.insert(memo)
    try context.save()
    memo.content = "사용자가 입력한 저장 대기 초안"

    let probe = ImportReconciliationProbe()
    let coordinator = CloudKitImportReconciliationCoordinator(
        context: context,
        debounce: .zero,
        onCompletion: { probe.completed.append($0.identifier) },
        onFailure: { _ in probe.failures += 1 }
    )
    coordinator.setDefersProcessing(true)
    let summary = successfulCoordinatorImport()
    coordinator.schedule(after: summary)
    await yieldForImportCoordinator()
    #expect(older.supersededAt == nil)
    #expect(newer.supersededAt == nil)
    #expect(context.hasChanges)

    coordinator.setDefersProcessing(false)
    try await waitForImportCoordinator { probe.completed.count == 1 }
    let active = try context.fetch(BoundedQueryService.taskCandidatesDescriptor(id: logicalID))
        .filter { $0.supersededAt == nil }
    #expect(active.count == 1)
    #expect(active.first?.instanceID == newer.instanceID)
    #expect(older.supersededAt != nil)
    #expect(probe.failures == 0)
    #expect(!context.hasChanges)
    let savedReader = ModelContext(container)
    let savedMemo = try savedReader.fetch(FetchDescriptor<Memo>()).first
    #expect(savedMemo?.content == "사용자가 입력한 저장 대기 초안")
}

@Test @MainActor
func cloudImportCoordinatorRetainsAllDomainInvalidationForCleanImports() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let probe = ImportReconciliationProbe()
    let observer = NotificationCenter.default.addObserver(
        forName: PersistenceCommandService.dataChangedNotification, object: context, queue: nil
    ) { notification in
        let domains = PersistenceCommandService.changes(in: notification).domains
        MainActor.assumeIsolated { probe.invalidations.append(domains) }
    }
    defer { NotificationCenter.default.removeObserver(observer) }
    let coordinator = CloudKitImportReconciliationCoordinator(
        context: context,
        debounce: .zero,
        onCompletion: { probe.completed.append($0.identifier) },
        onFailure: { _ in probe.failures += 1 }
    )
    coordinator.schedule(after: successfulCoordinatorImport())
    try await waitForImportCoordinator { probe.completed.count == 1 }
    #expect(probe.invalidations == [.all])
    #expect(probe.failures == 0)
    #expect(!context.hasChanges)
}

@Test @MainActor
func cloudImportCoordinatorExplicitCancellationDiscardsDeferredRequest() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let probe = ImportReconciliationProbe()
    let coordinator = importCoordinator(context: container.mainContext, probe: probe)
    coordinator.setDefersProcessing(true)
    coordinator.schedule(after: successfulCoordinatorImport())
    coordinator.cancel()
    coordinator.setDefersProcessing(false)
    await yieldForImportCoordinator()
    #expect(!coordinator.isPending)
    #expect(probe.reconciled.isEmpty)
    #expect(probe.completed.isEmpty)
}

@MainActor
private final class ImportReconciliationProbe {
    var reconciled: [UUID] = []
    var completed: [UUID] = []
    var failures = 0
    var invalidations: [PersistenceChangeDomains] = []
}

@MainActor
private final class ImportCoordinatorDelayGate {
    private var continuations: [CheckedContinuation<Void, any Error>] = []
    var count: Int { continuations.count }

    func wait(_: Duration) async throws {
        try await withCheckedThrowingContinuation { continuations.append($0) }
    }

    func resumeAll() {
        let pending = continuations
        continuations.removeAll()
        for continuation in pending { continuation.resume() }
    }
}

private enum ImportCoordinatorFailure: Error, Equatable { case injected }

@MainActor
private func importCoordinator(
    context: ModelContext,
    probe: ImportReconciliationProbe
) -> CloudKitImportReconciliationCoordinator {
    CloudKitImportReconciliationCoordinator(
        context: context,
        debounce: .zero,
        waitForDelay: { try await Swift.Task.sleep(for: $0) },
        reconcile: { summary, observedContext in
            #expect(observedContext === context)
            probe.reconciled.append(summary.identifier)
        },
        onCompletion: { probe.completed.append($0.identifier) },
        onFailure: { _ in probe.failures += 1 }
    )
}

private func successfulCoordinatorImport() -> CloudKitSyncEventSummary {
    CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
}

@MainActor
private func waitForImportCoordinator(_ condition: () -> Bool) async throws {
    for _ in 0..<100 {
        if condition() { return }
        try await Swift.Task.sleep(for: .milliseconds(10))
    }
    try #require(condition())
}

@MainActor
private func yieldForImportCoordinator() async {
    for _ in 0..<20 { await Swift.Task.yield() }
}
