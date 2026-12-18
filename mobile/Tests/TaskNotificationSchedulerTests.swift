import SwiftData
import XCTest
import UserNotifications
import PlanBaseCore
@testable import PlanBase

@MainActor
private final class FakeTaskNotificationCenterClient: TaskNotificationCenterClient {
    var state: TaskNotificationAuthorizationState = .authorized
    var pendingRequests: [UNNotificationRequest] = []
    var deliveredRequests: [UNNotificationRequest] = []
    var addedRequests: [UNNotificationRequest] = []
    var rejectAdds = false
    var discardWhenAdding = false
    var beforeAdd: (@MainActor () async -> Void)?
    var beforeAuthorization: (@MainActor () async -> Void)?
    var attempts = 0
    var requestListReads = 0
    var removedPendingIdentifierBatches: [[String]] = []
    var removedDeliveredIdentifierBatches: [[String]] = []

    func authorizationState() async -> TaskNotificationAuthorizationState {
        await beforeAuthorization?()
        return state
    }

    func requestAlertAndSoundAuthorization() async throws {
        state = .authorized
    }

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        requestListReads += 1
        return pendingRequests
    }

    func deliveredNotificationRequests() async -> [UNNotificationRequest] {
        requestListReads += 1
        return deliveredRequests
    }

    func add(_ request: UNNotificationRequest) async throws {
        attempts += 1
        await beforeAdd?()
        if discardWhenAdding { pendingRequests.removeAll { $0.identifier == request.identifier } }
        if rejectAdds { throw CocoaError(.fileWriteUnknown) }
        if discardWhenAdding { return }
        addedRequests.append(request)
        pendingRequests.removeAll { $0.identifier == request.identifier }
        pendingRequests.append(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removedPendingIdentifierBatches.append(identifiers)
        pendingRequests.removeAll { identifiers.contains($0.identifier) }
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedDeliveredIdentifierBatches.append(identifiers)
        deliveredRequests.removeAll { identifiers.contains($0.identifier) }
    }
}

@MainActor
final class FocusIntentNotificationTests: XCTestCase {
    func testServiceUnavailableDoesNotBlockOnOtherReadsOrRemoveFocusAlert() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let center = FakeTaskNotificationCenterClient()
        let id = FocusNotificationScheduler.identifierPrefix + "pending"
        center.pendingRequests = [UNNotificationRequest(
            identifier: id, content: UNMutableNotificationContent(), trigger: nil
        )]
        center.state = .unavailable
        let scheduler = FocusNotificationScheduler(center: center, directoryURL: directory)
        await scheduler.reconcile()
        XCTAssertEqual(center.requestListReads, 0)
        XCTAssertEqual(center.pendingRequests.map(\.identifier), [id])
        center.state = .authorized
        await scheduler.reconcile()
        XCTAssertTrue(center.pendingRequests.isEmpty)
    }

    func testPauseResumeAndStopUpdateEndingAlertWithoutAScene() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        var now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        let task = PlanBaseCore.Task(title: "알림 확인", plannedAt: now, order: 100)
        context.insert(task)
        try context.save()
        let active = try FocusSessionService.beginFocus(
            taskID: task.id, now: now, in: context, directoryURL: directory
        )
        let center = FakeTaskNotificationCenterClient()
        let scheduler = FocusNotificationScheduler(center: center, directoryURL: directory)
        await scheduler.reconcile(now: now)
        let initialID = try XCTUnwrap(center.pendingRequests.first?.identifier)
        var liveActivityUpdates: [Bool] = []
        let executor = PlanBaseTaskIntentCommandExecutor(
            contextProvider: { context }, focusDirectoryURL: directory,
            focusNotificationScheduler: scheduler, nowProvider: { now },
            reconcileFocusLiveActivity: { _, _, explicitStart in
                liveActivityUpdates.append(explicitStart)
            }
        )

        // No SwiftUI root/notification subscription is created by this test.
        now = now.addingTimeInterval(60)
        try await executor.perform(.pauseFocus(sessionID: active.sessionID, revision: active.revision))
        XCTAssertTrue(center.pendingRequests.isEmpty)
        XCTAssertTrue(center.removedPendingIdentifierBatches.flatMap { $0 }.contains(initialID))
        let paused = try XCTUnwrap(FocusSessionService.activeSnapshot(directoryURL: directory))
        XCTAssertEqual(paused.runState, .paused)

        now = now.addingTimeInterval(120)
        try await executor.perform(.resumeFocus(sessionID: paused.sessionID, revision: paused.revision))
        let resumed = try XCTUnwrap(FocusSessionService.activeSnapshot(directoryURL: directory))
        let request = try XCTUnwrap(center.pendingRequests.first)
        XCTAssertNotEqual(request.identifier, initialID)
        XCTAssertEqual((request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(), resumed.deadline)
        XCTAssertEqual(center.pendingRequests.count, 1)

        now = now.addingTimeInterval(30)
        try await executor.perform(.stopFocus(sessionID: resumed.sessionID, revision: resumed.revision))
        XCTAssertTrue(center.pendingRequests.isEmpty)
        XCTAssertNil(try FocusSessionService.activeSnapshot(directoryURL: directory))
        XCTAssertNil(try FocusNotificationActionTokenStore.read(directoryURL: directory))
        XCTAssertEqual(liveActivityUpdates, [false, true, false])
        XCTAssertEqual(try context.fetch(FetchDescriptor<FocusSession>()).count, 1)
    }

    func testStoppingBreakCancelsItsAlertWithoutAScene() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        let active = try FocusSessionService.beginBreak(
            taskID: UUID(), taskTitle: "휴식", now: now, directoryURL: directory
        )
        let center = FakeTaskNotificationCenterClient()
        let scheduler = FocusNotificationScheduler(center: center, directoryURL: directory)
        await scheduler.reconcile(now: now)
        XCTAssertEqual(center.pendingRequests.count, 1)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let executor = PlanBaseTaskIntentCommandExecutor(
            contextProvider: { container.mainContext }, focusDirectoryURL: directory,
            focusNotificationScheduler: scheduler, nowProvider: { now },
            reconcileFocusLiveActivity: { _, _, _ in }
        )
        try await executor.perform(.stopFocus(sessionID: active.sessionID, revision: active.revision))
        XCTAssertTrue(center.pendingRequests.isEmpty)
        XCTAssertNil(try FocusSessionService.activeSnapshot(directoryURL: directory))
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<FocusSession>()).isEmpty)
    }

    func testStaleFocusCommandCannotCancelCurrentAlert() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        let active = try FocusSessionService.beginBreak(
            taskID: UUID(), taskTitle: "휴식", now: now, directoryURL: directory
        )
        let center = FakeTaskNotificationCenterClient()
        let scheduler = FocusNotificationScheduler(center: center, directoryURL: directory)
        await scheduler.reconcile(now: now)
        let requests = center.pendingRequests.map(\.identifier)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let executor = PlanBaseTaskIntentCommandExecutor(
            contextProvider: { container.mainContext }, focusDirectoryURL: directory,
            focusNotificationScheduler: scheduler, nowProvider: { now },
            reconcileFocusLiveActivity: { _, _, _ in XCTFail("Stale command published a state change") }
        )
        do {
            try await executor.perform(.stopFocus(sessionID: UUID(), revision: active.revision))
            XCTFail("Stale session was accepted")
        } catch {
            XCTAssertTrue(error is FocusSessionServiceError)
        }
        XCTAssertEqual(center.pendingRequests.map(\.identifier), requests)
        XCTAssertEqual(try FocusSessionService.activeSnapshot(directoryURL: directory), active)
    }
}

@MainActor
final class TaskNotificationSchedulerTests: XCTestCase {
    func testSettingsReadDeadlinePreservesPendingAndAllowsRetry() async throws {
        var delayed: (@Sendable (UNAuthorizationStatus) -> Void)?
        let unavailable = await TaskNotificationAuthorizationState.read(timeout: .milliseconds(30)) {
            delayed = $0
        }
        XCTAssertEqual(unavailable, .unavailable)
        delayed?(.denied)
        let authorized = await TaskNotificationAuthorizationState.read { $0(.authorized) }
        XCTAssertEqual(authorized, .authorized)

        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)
        let task = PlanBaseCore.Task(title: "예약 유지", plannedAt: Date(), order: 1,
                                    reminderAt: Date().addingTimeInterval(3_600))
        context.insert(task)
        try context.save()
        await scheduler.reconcile(context: context)
        fake.state = unavailable
        let report = await scheduler.reconcile(context: context)
        XCTAssertTrue(report.readFailed)
        XCTAssertEqual(fake.pendingRequests.count, 1)
        XCTAssertTrue(fake.removedPendingIdentifierBatches.isEmpty)
        // A stalled service must not start another, unbounded authorization
        // request when we don't yet know whether the user has made a choice.
        scheduler.reconcileAfterSave(context: context, reminderRequested: true)
        for _ in 0..<100 where scheduler.isCheckingSavedReminder { await Swift.Task.yield() }
        XCTAssertFalse(scheduler.isCheckingSavedReminder)
        XCTAssertEqual(fake.state, .unavailable)
        XCTAssertTrue(scheduler.report.readFailed)
        fake.state = authorized
        let recovered = await scheduler.retry(context: context)
        XCTAssertTrue(recovered.isClear)
        XCTAssertEqual(fake.attempts, 1)
    }

    func testSavedTaskIsAvailableWhilePermissionCheckIsSuspended() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(title: "권한 조회 지연", plannedAt: Date(), order: 1,
                                    reminderAt: Date().addingTimeInterval(3_600))
        context.insert(task)
        try context.save()
        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)
        var unlock: CheckedContinuation<Void, Never>?
        fake.beforeAuthorization = { await withCheckedContinuation { unlock = $0 } }
        scheduler.reconcileAfterSave(context: context, reminderRequested: true)
        for _ in 0..<100 where unlock == nil { await Swift.Task.yield() }
        let release = try XCTUnwrap(unlock)
        fake.beforeAuthorization = nil
        XCTAssertTrue(scheduler.isCheckingSavedReminder)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<PlanBaseCore.Task>()), 1)
        XCTAssertTrue(fake.pendingRequests.isEmpty)
        release.resume()
        for _ in 0..<100 where scheduler.isCheckingSavedReminder { await Swift.Task.yield() }
        XCTAssertFalse(scheduler.isCheckingSavedReminder)
        XCTAssertEqual(fake.pendingRequests.count, 1)
        XCTAssertTrue(scheduler.report.isClear)
    }

    func testReportsFailedNewReplacementAndDeniedWithoutLosingSavedTask() async throws {
        let now = Date()
        let first = try XCTUnwrap(TaskReminderRules.normalizedDate(now.addingTimeInterval(3_600)))
        let next = first.addingTimeInterval(3_600)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(title: "처음", plannedAt: now, order: 1, reminderAt: first)
        context.insert(task)
        try context.save()
        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)
        fake.rejectAdds = true
        let initial = await scheduler.reconcile(context: context, now: now)
        XCTAssertEqual(fake.attempts, 1)
        XCTAssertTrue(fake.pendingRequests.isEmpty)
        XCTAssertEqual(task.reminderAt, first)
        XCTAssertEqual(initial.issues[task.id], .notScheduled)
        XCTAssertEqual(scheduler.report, initial)

        fake.rejectAdds = false
        await scheduler.reconcile(context: context, now: now)
        XCTAssertEqual(fake.pendingRequests.count, 1)

        task.title = "변경"
        task.reminderAt = next
        try context.save()
        fake.rejectAdds = true
        let replaced = await scheduler.reconcile(context: context, now: now)
        XCTAssertEqual(fake.pendingRequests.count, 1)
        XCTAssertEqual(fake.pendingRequests.first?.content.title, "처음")
        XCTAssertEqual((fake.pendingRequests.first?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(), first)
        let persisted = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<PlanBaseCore.Task>()).first)
        XCTAssertEqual(persisted.reminderAt, next)
        XCTAssertEqual(persisted.title, "변경")
        XCTAssertEqual(replaced.issues[task.id], .previousRemains(at: first))
        XCTAssertEqual(scheduler.report, replaced)

        fake.state = .denied
        let denied = await scheduler.reconcile(context: context, now: now)
        XCTAssertTrue(fake.pendingRequests.isEmpty)
        XCTAssertEqual(denied.issues[task.id], .denied)
        XCTAssertEqual(scheduler.report, denied)
    }

    func testRetryUsesLatestDataAndLeavesOnePendingReminderThroughTimeZoneChange() async throws {
        let now = Date()
        let start = try XCTUnwrap(TaskReminderRules.normalizedDate(now.addingTimeInterval(7_200)))
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(title: "원본", plannedAt: now, order: 1, reminderAt: start)
        context.insert(task)
        try context.save()
        let fake = FakeTaskNotificationCenterClient()
        let focusID = FocusNotificationScheduler.identifierPrefix + "other"
        let focus = UNNotificationRequest(identifier: focusID, content: UNMutableNotificationContent(), trigger: nil)
        fake.pendingRequests = [focus]
        fake.deliveredRequests = [focus]
        var zone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let scheduler = TaskNotificationScheduler(center: fake, timeZone: { zone })
        await scheduler.reconcile(context: context, now: now)
        let id = TaskReminderRules.identifier(for: task.id)
        func active() -> [UNNotificationRequest] { fake.pendingRequests.filter { $0.identifier == id } }
        XCTAssertEqual(active().count, 1)
        fake.rejectAdds = true
        task.title = "제목만 수정"
        try context.save()
        let failed = await scheduler.reconcile(context: context, now: now)
        XCTAssertEqual(failed.issues[task.id], .previousRemains(at: start))
        XCTAssertEqual(active().first?.content.title, "원본")

        fake.rejectAdds = false
        let corrected = await scheduler.retry(context: context)
        XCTAssertTrue(corrected.isClear)
        XCTAssertEqual(active().count, 1)
        XCTAssertEqual(active().first?.content.title, "제목만 수정")

        let future = start.addingTimeInterval(3_600)
        fake.rejectAdds = true
        task.reminderAt = future
        try context.save()
        let changedTime = await scheduler.reconcile(context: context, now: now)
        XCTAssertEqual(changedTime.issues[task.id], .previousRemains(at: start))
        fake.rejectAdds = false
        zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let after = await scheduler.retry(context: context)
        XCTAssertTrue(after.isClear)
        let trigger = try XCTUnwrap(active().first?.trigger as? UNCalendarNotificationTrigger)
        XCTAssertEqual(trigger.dateComponents.timeZone?.identifier, zone.identifier)
        XCTAssertEqual(trigger.nextTriggerDate(), future)
        let attempts = fake.attempts
        zone = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        await scheduler.retry(context: context)
        XCTAssertEqual(fake.attempts, attempts)
        XCTAssertEqual(active().count, 1)
        XCTAssertEqual((active().first?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(), future)

        try TaskLifecycleService.applyStatus(.done, to: task, in: context)
        try context.save()
        scheduler.cancelNotifications(for: [task.id])
        await scheduler.reconcile(context: context)
        XCTAssertTrue(active().isEmpty)
        XCTAssertEqual(task.reminderAt, future)
        try TaskLifecycleService.applyStatus(.todo, to: task, in: context)
        try context.save()
        await scheduler.reconcile(context: context)
        XCTAssertEqual(active().count, 1)
        let expired = await scheduler.reconcile(context: context, now: future)
        XCTAssertTrue(active().isEmpty)
        XCTAssertTrue(expired.isClear)
        await scheduler.reconcile(context: context)
        XCTAssertEqual(active().count, 1)
        try TaskRules.delete(task, from: context)
        try context.save()
        await scheduler.reconcile(context: context)
        XCTAssertTrue(active().isEmpty)
        XCTAssertEqual(fake.pendingRequests.map(\.identifier), [focusID])
        XCTAssertEqual(fake.deliveredRequests.map(\.identifier), [focusID])
    }

    func testLostPreviousRequestAndUnconfirmedAddAreReportedAccurately() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(title: "확인", plannedAt: Date(), order: 1,
                                    reminderAt: Date().addingTimeInterval(3_600))
        context.insert(task)
        try context.save()
        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)
        fake.state = .notDetermined
        let undecided = await scheduler.reconcile(context: context)
        XCTAssertEqual(undecided.issues[task.id], .permissionRequired)
        XCTAssertEqual(fake.attempts, 0)
        let allowed = await scheduler.retry(context: context)
        XCTAssertTrue(allowed.isClear)
        XCTAssertEqual(fake.pendingRequests.count, 1)

        task.title = "보관"
        try context.save()
        fake.discardWhenAdding = true
        fake.rejectAdds = true
        let disappeared = await scheduler.reconcile(context: context)
        XCTAssertEqual(disappeared.issues[task.id], .notScheduled)
        XCTAssertTrue(fake.pendingRequests.isEmpty)
        fake.rejectAdds = false
        let unconfirmed = await scheduler.retry(context: context)
        XCTAssertEqual(unconfirmed.issues[task.id], .notScheduled)

        fake.discardWhenAdding = false
        fake.state = .denied
        let rejected = await scheduler.retry(context: context)
        XCTAssertEqual(rejected.issues[task.id], .denied)
        fake.state = .authorized
        let accepted = await scheduler.retry(context: context)
        XCTAssertTrue(accepted.isClear)
        XCTAssertEqual(fake.pendingRequests.map(\.content.title), ["보관"])
    }

    func testRetryOverlappingSaveUsesNewestTitleAndBothCallersWait() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(title: "첫 변경", plannedAt: Date(), order: 1,
                                    reminderAt: Date().addingTimeInterval(3_600))
        context.insert(task)
        try context.save()
        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)
        var unlock: CheckedContinuation<Void, Never>?
        fake.beforeAdd = {
            await withCheckedContinuation { unlock = $0 }
        }
        let first = Swift.Task { await scheduler.reconcile(context: context) }
        for _ in 0..<100 where unlock == nil { await Swift.Task.yield() }
        let resume = try XCTUnwrap(unlock)
        fake.beforeAdd = nil
        task.title = "저장된 최종 제목"
        try context.save()
        fake.rejectAdds = true
        Swift.Task { @MainActor in resume.resume() }
        let newest = await scheduler.reconcile(context: context)
        let original = await first.value
        XCTAssertEqual(original.issues[task.id], .notScheduled)
        XCTAssertEqual(original, newest)
        XCTAssertEqual(scheduler.report, newest)
        XCTAssertEqual(fake.attempts, 2)
        fake.rejectAdds = false
        let retried = await scheduler.retry(context: context)
        XCTAssertTrue(retried.isClear)
        XCTAssertEqual(fake.pendingRequests.map(\.content.title), ["저장된 최종 제목"])
    }

    func testCompletionDuringAddDoesNotRecreateTheCancelledNotification() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(title: "도중에 완료", plannedAt: Date(), order: 1,
                                    reminderAt: Date().addingTimeInterval(3_600))
        context.insert(task)
        try context.save()
        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)
        fake.beforeAdd = { [weak scheduler] in
            do {
                try TaskLifecycleService.applyStatus(.done, to: task, in: context)
                try context.save()
                scheduler?.cancelNotifications(for: [task.id])
            } catch { XCTFail("완료 저장이 실패했습니다") }
        }
        let result = await scheduler.reconcile(context: context)
        XCTAssertTrue(result.isClear)
        XCTAssertEqual(fake.attempts, 1)
        XCTAssertTrue(fake.pendingRequests.isEmpty)
        XCTAssertNotNil(task.reminderAt)
    }

    func testPreviousLegacyReminderSurvivesFailureButNotSuccessfulReplacement() async throws {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(title: "구형 예약", plannedAt: Date(), order: 1,
                                    reminderAt: Date().addingTimeInterval(3_600))
        context.insert(task)
        try context.save()
        let current = TaskReminderRules.identifier(for: task.id)
        let legacy = TaskReminderRules.legacyIdentifierPrefix + task.id.uuidString.lowercased()
        let fake = FakeTaskNotificationCenterClient()
        fake.pendingRequests = [UNNotificationRequest(
            identifier: legacy, content: UNMutableNotificationContent(), trigger: nil
        )]
        let scheduler = TaskNotificationScheduler(center: fake)
        fake.rejectAdds = true
        let failed = await scheduler.reconcile(context: context)
        XCTAssertEqual(failed.issues[task.id], .previousRemains(at: nil))
        XCTAssertEqual(fake.pendingRequests.map(\.identifier), [legacy])
        fake.rejectAdds = false
        let confirmed = await scheduler.retry(context: context)
        XCTAssertTrue(confirmed.isClear)
        XCTAssertEqual(fake.pendingRequests.map(\.identifier), [current])

        task.title = "시스템 설정에서 권한 변경"
        try context.save()
        fake.beforeAdd = { [weak fake] in fake?.state = .denied }
        fake.rejectAdds = true
        let revoked = await scheduler.reconcile(context: context)
        XCTAssertEqual(revoked.issues[task.id], .denied)
        XCTAssertTrue(fake.pendingRequests.isEmpty)
    }

    func testImmediateCancellationRemovesCurrentAndLegacyPendingAndDeliveredIDs() {
        let taskID = UUID(uuidString: "A2CF04D6-00B1-4102-A7EB-4F54DA81D398")!
        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)

        scheduler.cancelNotifications(for: [taskID, taskID])

        let expected = TaskReminderRules.managedIdentifiers(for: taskID).sorted()
        XCTAssertEqual(fake.removedPendingIdentifierBatches, [expected])
        XCTAssertEqual(fake.removedDeliveredIdentifierBatches, [expected])
    }

    func testReconcileSchedulesFutureOpenTask() async throws {
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        let reminderAt = now.addingTimeInterval(3_600)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let task = PlanBaseCore.Task(
            title: "미래 알림",
            status: .todo,
            plannedAt: now,
            order: 100,
            reminderAt: reminderAt
        )
        context.insert(task)
        try context.save()

        let fake = FakeTaskNotificationCenterClient()
        let scheduler = TaskNotificationScheduler(center: fake)
        await scheduler.reconcile(context: context, now: now)

        XCTAssertEqual(fake.addedRequests.map(\.identifier), [
            TaskReminderRules.identifier(for: task.id)
        ])
        XCTAssertTrue(fake.removedPendingIdentifierBatches.isEmpty)
    }

    func testReconcileCancelsOnlyManagedRequestsForCompletedTask() async throws {
        let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
        let taskID = UUID(uuidString: "80964E58-F1F0-4569-814F-0FDB419E0102")!
        let managedID = TaskReminderRules.identifier(for: taskID)
        let unmanagedID = "other-app.notification"
        let fake = FakeTaskNotificationCenterClient()
        fake.pendingRequests = [
            UNNotificationRequest(
                identifier: managedID,
                content: UNMutableNotificationContent(),
                trigger: nil
            ),
            UNNotificationRequest(
                identifier: unmanagedID,
                content: UNMutableNotificationContent(),
                trigger: nil
            )
        ]
        let scheduler = TaskNotificationScheduler(center: fake)
        let container = try PlanBaseContainerFactory.makeInMemory()

        await scheduler.reconcile(context: container.mainContext, now: now)

        XCTAssertEqual(fake.removedPendingIdentifierBatches, [[managedID]])
        XCTAssertFalse(
            fake.removedPendingIdentifierBatches.flatMap { $0 }.contains(unmanagedID)
        )
        XCTAssertTrue(fake.addedRequests.isEmpty)
    }
}
