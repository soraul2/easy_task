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
    var removedPendingIdentifierBatches: [[String]] = []
    var removedDeliveredIdentifierBatches: [[String]] = []

    func authorizationState() async -> TaskNotificationAuthorizationState {
        state
    }

    func requestAlertAndSoundAuthorization() async throws {
        state = .authorized
    }

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        pendingRequests
    }

    func deliveredNotificationRequests() async -> [UNNotificationRequest] {
        deliveredRequests
    }

    func add(_ request: UNNotificationRequest) async throws {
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
