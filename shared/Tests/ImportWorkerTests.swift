import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@MainActor
struct ImportWorkerTests {
    private func fixture() throws -> ModelContainer {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        context.autosaveEnabled = false
        let day = Date(timeIntervalSince1970: 1_786_752_000)
        let task = Task(title: "before", status: .done, plannedAt: day, order: 100)
        task.completedAt = day
        task.completedDayKey = DayKey.key(for: day)
        task.tags = [" tag ", "tag"]
        context.insert(task)
        try context.save()
        return container
    }

    @Test func bothStagesUsePrivateExecutorsAndPublishAfterSave() async throws {
        let container = try fixture()
        let context = container.mainContext
        let revision = PersistenceViewRevision(context: context, domains: .all)
        let first = try await ImportReconciliation.run(.general, in: context)
        #expect(!first.executedOnMainThread && first.didSave)
        #expect(revision.value == 1)
        let second = try await ImportReconciliation.run(.completions(previous: first.revision), in: context)
        #expect(!second.executedOnMainThread && second.didSave)
        #expect(second.backfill?.insertedActivities == 1)
        #expect(revision.value == 2)
        let reader = ModelContext(container)
        #expect(try reader.fetch(FetchDescriptor<Task>()).first?.tags == ["tag"])
        #expect(try reader.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 1)
        #expect(!context.hasChanges)
    }

    @Test func staleRegisteredObjectCannotUndoNewerSavedFields() async throws {
        let container = try fixture()
        let context = container.mainContext
        let held = try #require(context.fetch(FetchDescriptor<Task>()).first)
        let incoming = ModelContext(container)
        let newer = try #require(incoming.fetch(FetchDescriptor<Task>()).first)
        newer.title = "newer outside title"
        newer.tags = [" updated ", "updated"]
        newer.updatedAt = Date().addingTimeInterval(100)
        try incoming.save()
        _ = try await ImportReconciliation.run(.general, in: context)
        let fresh = try #require(ModelContext(container).fetch(FetchDescriptor<Task>()).first)
        #expect(fresh.title == "newer outside title")
        #expect(fresh.tags == ["updated"])
        #expect(fresh.updatedAt == newer.updatedAt)
        #expect(held.tags == ["updated"])
        #expect(!context.hasChanges)
    }

    @Test func changedIDsRefreshInPagesAndNeverReplaceUncommittedText() throws {
        let container = try fixture()
        let context = container.mainContext
        for n in 0..<205 {
            context.insert(Task(title: "task-\(n)", plannedAt: Date(), order: Double(n)))
        }
        try context.save()
        let held = try context.fetch(FetchDescriptor<Task>())
        let writer = ModelContext(container)
        writer.autosaveEnabled = false
        let incoming = try writer.fetch(FetchDescriptor<Task>())
        for row in incoming { row.title = "saved" }
        let refresh = ImportRegisteredChanges(changed: writer.changedModelsArray)
        try writer.save()
        let edited = try #require(held.first)
        edited.title = "draft"
        try refresh.reload(in: context)
        #expect(edited.title == "draft" && context.hasChanges)
        #expect(held.dropFirst().allSatisfy { $0.title == "saved" })
        let reader = ModelContext(container)
        #expect(try reader.fetch(FetchDescriptor<Task>()).allSatisfy { $0.title == "saved" })
    }

    @Test func aStalePassRetriesWithoutLosingTheRequest() async throws {
        let container = try fixture()
        var attempts = 0, completions = 0
        let coordinator = CloudKitImportReconciliationCoordinator(
            context: container.mainContext, debounce: .zero, waitForDelay: { _ in },
            reconcile: { _, context in
                attempts += 1
                _ = try await ImportReconciliation.run(.general, in: context) {
                    if attempts == 1 {
                        let writer = ModelContext(container)
                        let task = try #require(writer.fetch(FetchDescriptor<Task>()).first)
                        task.title = "latest"
                        try writer.save()
                    }
                }
            }, onCompletion: { _ in completions += 1 }, onFailure: { Issue.record($0) }
        )
        coordinator.schedule(after: .init(kind: .import, isCompleted: true, succeeded: true))
        for _ in 0..<300 where coordinator.isPending { try await Swift.Task.sleep(for: .milliseconds(10)) }
        #expect(attempts == 2 && completions == 1)
        let task = try #require(ModelContext(container).fetch(FetchDescriptor<Task>()).first)
        #expect(task.title == "latest" && task.tags == ["tag"])
    }

    @Test(arguments: ["editing", "otherWriter", "cancellation", "failure"])
    func competingChangeDiscardsSpeculativeRepairs(_ cause: String) async throws {
        let container = try fixture()
        let context = container.mainContext
        let revision = PersistenceViewRevision(context: context, domains: .all)
        let existing = try #require(context.fetch(FetchDescriptor<Task>()).first)
        do {
            _ = try await ImportReconciliation.run(.general, in: context) {
                switch cause {
                case "editing": existing.title = "draft"
                case "otherWriter":
                    let writer = ModelContext(container)
                    let changed = try #require(writer.fetch(FetchDescriptor<Task>()).first)
                    changed.tags = ["current"]
                    try writer.save()
                case "cancellation": throw CancellationError()
                default: throw CocoaError(.fileWriteNoPermission)
                }
            }
            Issue.record("An interrupted pass committed")
        } catch is ImportReconciliation.Failure {
            #expect(cause == "editing" || cause == "otherWriter")
        } catch is CancellationError {
            #expect(cause == "cancellation")
        } catch {
            #expect(cause == "failure")
        }
        let fresh = try #require(ModelContext(container).fetch(FetchDescriptor<Task>()).first)
        #expect(fresh.tags == (cause == "otherWriter" ? ["current"] : [" tag ", "tag"]))
        #expect(revision.value == 0)
        if cause == "editing" {
            #expect(existing.title == "draft" && context.hasChanges)
            try context.save()
        }
        _ = try await ImportReconciliation.run(.general, in: context)
        let actual = try #require(ModelContext(container).fetch(FetchDescriptor<Task>()).first)
        #expect(actual.tags == (cause == "otherWriter" ? ["current"] : ["tag"]))
        #expect(actual.title == (cause == "editing" ? "draft" : "before"))
    }

    @Test func overdueActivityPassWaitsForGeneralWorkAndRespectsCancellation() async throws {
        let container = try fixture()
        let context = container.mainContext
        let coordinator = TaskActivityImportCoordinator(context: context, debounce: .zero)
        for cancelled in [true, false] {
            let summary = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
            coordinator.schedule(after: summary)
            coordinator.generalPassStarted(for: summary)
            try await Swift.Task.sleep(for: .milliseconds(50))
            #expect(coordinator.isPending && !coordinator.isRunning && coordinator.lastReport == nil)
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 0)
            if cancelled { coordinator.cancel() }
            coordinator.generalPassFinished(for: summary)
            for _ in 0..<300 where coordinator.isPending { try await Swift.Task.sleep(for: .milliseconds(10)) }
            #expect(!coordinator.isRunning && !coordinator.isPending)
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<TaskCompletionActivity>()) == (cancelled ? 0 : 1))
        }
        #expect(coordinator.lastReport?.insertedActivities == 1)
    }

    @Test func cancellationDuringBackfillPreservesRequestForRetry() async throws {
        let container = try fixture()
        let context = container.mainContext
        let job = Swift.Task { @MainActor in
            try await ImportReconciliation.run(.completions(previous: nil), in: context) {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            _ = try await job.value
            Issue.record("Cancelled backfill must roll back")
        } catch is CancellationError {}
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 0)
        let retried = try await ImportReconciliation.run(.completions(previous: nil), in: context)
        #expect(retried.backfill?.insertedActivities == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 1)
    }

    @Test func importDuringActivePassAndPauseResumeUsesNewestRequestOnce() async throws {
        let container = try fixture()
        let first = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
        let latest = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
        var completed: [UUID] = [], failures = 0
        var started = false
        let coordinator = CloudKitImportReconciliationCoordinator(
            context: container.mainContext, debounce: .zero, waitForDelay: { _ in },
            reconcile: { summary, context in
                _ = try await ImportReconciliation.run(.general, in: context) {
                    if summary == first {
                        started = true
                        try await Swift.Task.sleep(for: .seconds(15))
                    }
                }
            },
            onCompletion: { completed.append($0.identifier) }, onFailure: { _ in failures += 1 }
        )
        coordinator.schedule(after: first)
        for _ in 0..<300 where !started { try await Swift.Task.sleep(for: .milliseconds(10)) }
        try #require(started && coordinator.isRunning)
        coordinator.setDefersProcessing(true)
        coordinator.schedule(after: latest)
        for _ in 0..<300 where coordinator.isRunning { try await Swift.Task.sleep(for: .milliseconds(10)) }
        #expect(completed.isEmpty && coordinator.isPending && !coordinator.isRunning)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Task>()).first?.tags == [" tag ", "tag"])
        coordinator.setDefersProcessing(false)
        for _ in 0..<300 where coordinator.isPending { try await Swift.Task.sleep(for: .milliseconds(10)) }
        #expect(completed == [latest.identifier] && failures == 0)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Task>()).first?.tags == ["tag"])
    }
}
