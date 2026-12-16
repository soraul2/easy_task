import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@MainActor
private struct ActivityImportFixture {
    let container: ModelContainer
    let task: EasyTaskCore.Task
    let captured: TaskCompletionActivity
    let completion: Date
    var context: ModelContext { container.mainContext }
    var utc: String { TaskActivityRules.legacyDayKey(for: completion) }

    init(offset: TimeInterval = 0, sameDay: Bool = false, cancelled: Bool = false) throws {
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-11T08:59:59+09:00"))
        completion = date
        let day = sameDay ? "2026-12-10" : "2026-12-11"
        container = try PlanBaseContainerFactory.makeInMemory()
        container.mainContext.autosaveEnabled = false
        let record = EasyTaskCore.Task(title: "완료", plannedAt: date, order: 1)
        TaskRules.applyStatus(.done, to: record, now: date, completionDayKey: day)
        task = record
        captured = TaskCompletionActivity(
            id: TaskActivityRules.logicalID(taskID: record.id, activityDayKey: day),
            taskId: record.id, activityDayKey: day, occurredAt: date.addingTimeInterval(offset),
            origin: .captured, createdAt: date, updatedAt: date, supersededAt: cancelled ? date : nil
        )
        context.insert(task)
        context.insert(captured)
        try context.save()
    }

    func backfill() throws -> TaskActivityBackfillReport {
        try TaskActivityBackfillService.backfillLegacyCompletions(in: context)
    }

    func count() throws -> Int {
        try context.fetchCount(FetchDescriptor<TaskCompletionActivity>())
    }
}

@Test @MainActor
func watchdogBackfillDoesNotAccumulateRetiredRowsAcrossImports() throws {
    let f = try ActivityImportFixture()
    #expect(f.utc == "2026-12-10")
    let id = f.captured.instanceID
    for _ in 0..<5 {
        try CloudKitSyncService.reconcileIfNeeded(
            after: .init(kind: .import, isCompleted: true, succeeded: true), context: f.context
        )
        let report = try PersistenceCommandService.perform(in: f.context) {
            let backfill = try f.backfill()
            _ = try TaskActivityIntegrityService.reconcile(in: f.context)
            return backfill
        }
        #expect(report == TaskActivityBackfillReport(scannedTasks: 1, insertedActivities: 0))
        #expect(try f.count() == 1)
        #expect(f.captured.instanceID == id && f.captured.supersededAt == nil)
    }
    let bootstrap = try DataIntegrityService.reconcile(context: f.context)
    #expect(!bootstrap.hasChanges)
    #expect(try f.count() == 1)
}

@Test(arguments: [-1.001, -1.0, 0.0, 1.0, 1.001], [false, true])
@MainActor func watchdogBackfillMatchesSameOccurrenceAcrossDates(offset: Double, cancelled: Bool) throws {
    let f = try ActivityImportFixture(offset: offset, cancelled: cancelled)
    let expected = abs(offset) <= 1 ? 0 : 1
    #expect(try f.backfill().insertedActivities == expected)
    #expect(try f.count() == 1 + expected)
    #expect(f.context.hasChanges == (expected == 1))
    #expect((f.captured.supersededAt != nil) == cancelled)
}

@Test @MainActor
func watchdogBackfillDoesNotRecreateCancelledSameDayEvidence() throws {
    let f = try ActivityImportFixture(sameDay: true, cancelled: true)
    #expect(try f.backfill().insertedActivities == 0)
    #expect(try f.count() == 1)
    #expect(!f.context.hasChanges)
}

@Test(arguments: ["invalid-day", "unrelated", "deleted", "moved", "pending", "legacy"])
@MainActor func watchdogBackfillChecksCurrentEvidenceOnly(_ edit: String) throws {
    let f = try ActivityImportFixture()
    let ctx = f.context
    switch edit {
    case "invalid-day": f.captured.activityDayKey = "2026-02-30"
    case "unrelated": f.captured.taskId = UUID()
    case "deleted": ctx.delete(f.captured)
    case "moved": f.captured.occurredAt = f.completion.addingTimeInterval(10)
    case "pending":
        f.captured.occurredAt = f.completion.addingTimeInterval(10)
        try ctx.save()
        f.captured.occurredAt = f.completion
    case "legacy": f.captured.originRawValue = TaskCompletionActivityOrigin.legacyBackfill.rawValue
    default: Issue.record("unexpected edit")
    }
    let memo = Memo(content: "미저장 초안")
    ctx.insert(memo)
    #expect(try f.backfill().insertedActivities == (edit == "pending" ? 0 : 1))
    #expect(memo.content == "미저장 초안" && ctx.hasChanges)
    let reader = ModelContext(f.container)
    #expect(try reader.fetchCount(FetchDescriptor<Memo>()) == 0)
    #expect(try reader.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 1)
}

@Test @MainActor
func watchdogIntegrityPagesOnlyActiveRowsAndKeepsPendingRevival() throws {
    let f = try ActivityImportFixture()
    let ctx = f.context
    var inactive = [TaskCompletionActivity]()
    for _ in 0..<401 {
        let row = TaskCompletionActivity(
            id: TaskActivityRules.logicalID(taskID: f.task.id, activityDayKey: f.utc),
            taskId: f.task.id, activityDayKey: f.utc, occurredAt: f.completion,
            origin: .legacyBackfill, supersededAt: f.completion
        )
        ctx.insert(row)
        inactive.append(row)
    }
    try ctx.save()
    var cancellationChecks = 0
    let first = try TaskActivityIntegrityService.reconcile(in: ctx, pageSize: 2) {
        cancellationChecks += 1
        return false
    }
    #expect(first.scannedRecords == 1 && !first.hasChanges)
    #expect(cancellationChecks < 5)
    #expect(try f.count() == 402)
    inactive[200].supersededAt = nil
    let revived = try TaskActivityIntegrityService.reconcile(in: ctx, pageSize: 1)
    #expect(revived.scannedRecords == 2)
    #expect(revived.supersededRecords == 1)
    #expect(inactive[200].supersededAt == f.captured.updatedAt)
    #expect(try f.count() == 402)
}

@Test @MainActor
func watchdogPairedImportSkipsSecondScanOnlyAfterCleanSuccess() async throws {
    let f = try ActivityImportFixture()
    let activity = TaskActivityImportCoordinator(context: f.context, debounce: .zero)
    let event = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
    var completed = 0
    let imports = CloudKitImportReconciliationCoordinator(
        context: f.context, debounce: .zero, activityCoordinator: activity,
        onCompletion: { _ in completed += 1 }, onFailure: { Issue.record($0) }
    )
    activity.setDefersProcessing(true)
    imports.setDefersProcessing(true)
    activity.schedule(after: event)
    imports.schedule(after: event)
    #expect(imports.isPending && activity.isPending)
    imports.setDefersProcessing(false)
    for _ in 0..<100 where imports.isPending { try await Swift.Task.sleep(for: .milliseconds(10)) }
    #expect(completed == 1 && activity.isPending)
    activity.setDefersProcessing(false)
    for _ in 0..<100 where activity.isPending { try await Swift.Task.sleep(for: .milliseconds(10)) }
    #expect(activity.lastReport == TaskActivityBackfillReport(scannedTasks: 1, insertedActivities: 0))
    #expect(activity.lastIntegrityReport == nil)
    #expect(try f.count() == 1)
}

@Test(arguments: ["unpaired", "different-context", "different-event", "new-event", "interrupted",
                  "pending", "saved", "command", "other-writer", "missing", "failed"])
@MainActor func watchdogDelayedImportFallsBackToFullCheck(_ scenario: String) async throws {
    let f = try ActivityImportFixture()
    let ctx = f.context
    let event = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
    let other = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
    let activity = TaskActivityImportCoordinator(context: ctx, debounce: .zero, onFailure: { Issue.record($0) })
    if scenario == "missing" { ctx.delete(f.captured); try ctx.save() }
    activity.schedule(after: event)
    if scenario != "unpaired" {
        let failed = CloudKitSyncEventSummary(
            identifier: event.identifier, kind: .import, isCompleted: true, succeeded: false
        )
        try CloudKitSyncService.reconcileIfNeeded(
            after: scenario == "different-event" ? other : (scenario == "failed" ? failed : event),
            context: scenario == "different-context" ? ModelContext(f.container) : ctx,
            activityCoordinator: activity
        )
    }
    switch scenario {
    case "new-event": activity.schedule(after: other)
    case "interrupted":
        activity.setDefersProcessing(true)
        activity.setDefersProcessing(false)
    case "pending": f.captured.id = UUID()
    case "saved": f.captured.id = UUID(); try ctx.save()
    case "command": try PersistenceCommandService.perform(in: ctx) { f.captured.id = UUID() }
    case "other-writer":
        let writer = ModelContext(f.container)
        let capture = try #require(try writer.fetch(FetchDescriptor<TaskCompletionActivity>()).first)
        capture.id = UUID()
        try writer.save()
    default: break
    }
    for _ in 0..<100 where activity.isPending { try await Swift.Task.sleep(for: .milliseconds(10)) }
    #expect(activity.lastReport?.insertedActivities == (scenario == "missing" ? 1 : 0))
    #expect(activity.lastIntegrityReport?.scannedRecords == 1)
    let reader = ModelContext(f.container)
    let rows = try reader.fetch(FetchDescriptor<TaskCompletionActivity>())
    #expect(rows.count == 1)
    let row = try #require(rows.first)
    #expect(row.id == TaskActivityRules.logicalID(taskID: f.task.id, activityDayKey: row.activityDayKey))
}
