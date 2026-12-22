#if os(iOS)
import PlanBaseCore
import Foundation
import Observation
import SwiftData
import UIKit
import UserNotifications

enum TaskNotificationAuthorizationState: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case unavailable

    var canSchedule: Bool {
        self == .authorized
    }

    // The system service may not answer during first launch. Bound only the
    // settings read, never the time a person has to answer the permission alert.
    @MainActor
    static func read(
        timeout: Duration = .seconds(5),
        start: (@escaping @Sendable (UNAuthorizationStatus) -> Void) -> Void
    ) async -> Self {
        let (stream, continuation) = AsyncStream<UNAuthorizationStatus>.makeStream()
        start { status in
            continuation.yield(status)
            continuation.finish()
        }
        let deadline = Swift.Task {
            try await Swift.Task.sleep(for: timeout)
            continuation.finish()
        }
        defer { deadline.cancel() }
        for await status in stream {
            switch status {
            case .authorized, .provisional, .ephemeral: return .authorized
            case .denied: return .denied
            case .notDetermined: return .notDetermined
            @unknown default: return .unavailable
            }
        }
        return .unavailable
    }
}

@MainActor
protocol TaskNotificationCenterClient: AnyObject {
    func authorizationState() async -> TaskNotificationAuthorizationState
    func requestAlertAndSoundAuthorization() async throws
    func pendingNotificationRequests() async -> [UNNotificationRequest]
    func deliveredNotificationRequests() async -> [UNNotificationRequest]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
}

@MainActor
private final class SystemTaskNotificationCenterClient: TaskNotificationCenterClient {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationState() async -> TaskNotificationAuthorizationState {
        await TaskNotificationAuthorizationState.read { reply in
            center.getNotificationSettings { reply($0.authorizationStatus) }
        }
    }

    func requestAlertAndSoundAuthorization() async throws {
        _ = try await center.requestAuthorization(options: [.alert, .sound])
    }

    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        await center.pendingNotificationRequests()
    }

    func deliveredNotificationRequests() async -> [UNNotificationRequest] {
        await center.deliveredNotifications().map(\.request)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

struct TaskNotificationReport: Equatable, Sendable {
    enum Issue: Equatable, Sendable {
        case notScheduled
        case previousRemains(at: Date?)
        case permissionRequired
        case denied
    }

    var issues: [UUID: Issue] = [:]
    var readFailed = false
    var isClear: Bool { !readFailed && issues.isEmpty }
}

@MainActor
@Observable
final class TaskNotificationScheduler {
    static let shared: TaskNotificationScheduler = {
#if DEBUG
        if let fixture = ReminderSchedulingFixture.shared {
            return TaskNotificationScheduler(center: fixture, timeZone: { fixture.zone })
        }
#endif
        return TaskNotificationScheduler()
    }()

    private(set) var report = TaskNotificationReport()
    private var pendingSaves = 0
    var isCheckingSavedReminder: Bool { pendingSaves > 0 }
    private let center: any TaskNotificationCenterClient
    private let usesSystemNotificationCenter: Bool
    private let timeZone: () -> TimeZone
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var nextPass: (context: ModelContext, now: Date)?
    @ObservationIgnored private var waiters: [CheckedContinuation<TaskNotificationReport, Never>] = []
    @ObservationIgnored private var cancelledDuringPass: Set<UUID> = []

    init(
        center: (any TaskNotificationCenterClient)? = nil,
        timeZone: @escaping () -> TimeZone = { .current }
    ) {
        self.center = center ?? SystemTaskNotificationCenterClient()
        usesSystemNotificationCenter = center == nil
        self.timeZone = timeZone
    }

    private var canAccessNotificationCenter: Bool {
#if DEBUG
        !usesSystemNotificationCenter || !PlanBaseLaunchEnvironment.isUITesting
            || PlanBaseLaunchEnvironment.usesNotificationDeliveryFixture
#else
        true
#endif
    }

    func authorizationState() async -> TaskNotificationAuthorizationState {
        guard canAccessNotificationCenter else { return .notDetermined }
        return await center.authorizationState()
    }

    func requestAuthorization() async -> TaskNotificationAuthorizationState {
        guard canAccessNotificationCenter else { return .notDetermined }
        do {
            try await center.requestAlertAndSoundAuthorization()
        } catch {
            print("PlanBase notification authorization failed: \(CloudKitErrorDescription.diagnosticCode(for: error))")
        }
        return await authorizationState()
    }

    func cancelNotifications(for taskIDs: [UUID]) {
        guard canAccessNotificationCenter else { return }
        if isReconciling { cancelledDuringPass.formUnion(taskIDs) }
        for id in taskIDs where report.issues[id] != nil {
            report.issues[id] = nil
        }
        let identifiers = Set(taskIDs.flatMap(TaskReminderRules.managedIdentifiers))
            .sorted()
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func reconcileAfterSave(context: ModelContext, reminderRequested: Bool) {
        guard canAccessNotificationCenter else { return }
        if reminderRequested { pendingSaves += 1 }
        Swift.Task { @MainActor in
            defer { if reminderRequested { pendingSaves -= 1 } }
            let initial = await reconcile(context: context)
            // A lookup timeout is not evidence that permission was never
            // requested. Keep the existing requests and offer a retry.
            guard reminderRequested, initial.issues.values.contains(.permissionRequired) else { return }
            _ = await requestAuthorization()
            await reconcile(context: context)
        }
    }

    @discardableResult
    func retry(context: ModelContext) async -> TaskNotificationReport {
#if DEBUG
        (center as? ReminderSchedulingFixture)?.recoverForRetry()
#endif
        let initial = await reconcile(context: context)
        guard initial.issues.values.contains(.permissionRequired) else { return initial }
        _ = await requestAuthorization()
        return await reconcile(context: context)
    }

    @discardableResult
    func reconcile(context: ModelContext, now: Date = Date()) async -> TaskNotificationReport {
        guard canAccessNotificationCenter else { return report }
        // Saves, foregrounding and an explicit retry can overlap. All callers
        // wait for the latest pass and receive the same final result.
        if isReconciling {
            nextPass = (context, now)
            return await withCheckedContinuation { waiters.append($0) }
        }

        isReconciling = true
        let interval = PlanBasePerformanceTrace.begin("TaskNotificationReconcile")
        defer { PlanBasePerformanceTrace.end("TaskNotificationReconcile", interval) }
        var pass = (context: context, now: now)
        var result: TaskNotificationReport
        while true {
            nextPass = nil
            cancelledDuringPass.removeAll()
            do {
                result = try await reconcileOnce(context: pass.context, now: pass.now)
            } catch {
                result = TaskNotificationReport(readFailed: true)
                print("PlanBase notification reconciliation failed: \(CloudKitErrorDescription.diagnosticCode(for: error))")
            }
            guard let nextPass else { break }
            pass = nextPass
        }
        cancelledDuringPass.removeAll()
        isReconciling = false
        if report != result { report = result }
        let waiting = waiters
        waiters.removeAll()
        for waiter in waiting { waiter.resume(returning: result) }
        return result
    }

    private func reconcileOnce(context: ModelContext, now: Date) async throws -> TaskNotificationReport {
        let authorization = await authorizationState()
        if authorization == .unavailable {
            // Do not infer denial or remove existing requests on a lookup failure.
            let tasks = try context.fetch(BoundedQueryService.activeReminderTasksDescriptor())
            return TaskNotificationReport(readFailed: tasks.contains {
                TaskReminderRules.snapshot(for: $0, now: now) != nil
            })
        }
        let pendingRequests = await center.pendingNotificationRequests()
        let ownedPendingIDs = pendingRequests
            .map(\.identifier)
            .filter(TaskReminderRules.isManagedIdentifier)
        let deliveredRequests = await center.deliveredNotificationRequests()
        let ownedDeliveredIDs = deliveredRequests
            .map(\.identifier)
            .filter(TaskReminderRules.isManagedIdentifier)

        if !ownedDeliveredIDs.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: ownedDeliveredIDs)
        }
        if authorization == .denied, !ownedPendingIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ownedPendingIDs)
        }

        let desired: [TaskReminderSnapshot]
        do {
            let interval = PlanBasePerformanceTrace.begin("TaskReminderRead")
            defer { PlanBasePerformanceTrace.end("TaskReminderRead", interval) }
            let tasks = try context.fetch(BoundedQueryService.activeReminderTasksDescriptor())
            desired = TaskReminderRules.desiredSnapshots(from: tasks, now: now)
        }
        var result = TaskNotificationReport()
        guard authorization.canSchedule else {
            for target in desired where !cancelledDuringPass.contains(target.taskID) {
                result.issues[target.taskID] = authorization == .denied ? .denied : .permissionRequired
            }
            return result
        }
        let pending = pendingRequests.map { request in
            PendingTaskReminder(
                identifier: request.identifier,
                title: request.content.title,
                reminderAt: (request.trigger as? UNCalendarNotificationTrigger)?
                    .nextTriggerDate()
            )
        }
        let plan = TaskReminderRules.reconciliationPlan(
            desired: desired,
            pending: pending
        )

        let replacements = Set(plan.remindersToSchedule.map(\.taskID))
        // Keep any old request (including the legacy prefix) until its new
        // counterpart is accepted. A failed add can leave either state.
        let staleIDs = plan.identifiersToCancel.filter {
            guard let id = TaskReminderRules.taskID(from: $0) else { return true }
            return !replacements.contains(id)
        }
        if !staleIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: staleIDs)
        }
        guard !plan.remindersToSchedule.isEmpty else { return result }
        for snapshot in plan.remindersToSchedule {
            guard !cancelledDuringPass.contains(snapshot.taskID) else { continue }
            do {
                try await center.add(request(for: snapshot))
            } catch {
                print("PlanBase notification scheduling failed: \(CloudKitErrorDescription.diagnosticCode(for: error))")
            }
            if cancelledDuringPass.contains(snapshot.taskID) {
                center.removePendingNotificationRequests(withIdentifiers: [snapshot.identifier])
            }
        }

        // A thrown error does not tell us whether the previous request still
        // exists. Query actual pending requests once for the entire batch.
        let verified = await center.pendingNotificationRequests()
        let byTask = Dictionary(grouping: verified) { TaskReminderRules.taskID(from: $0.identifier) }
        var legacyIDs: [String] = []
        for target in plan.remindersToSchedule where !cancelledDuringPass.contains(target.taskID) {
            let current = byTask[target.taskID] ?? []
            if current.contains(where: { matches($0, target) }) {
                legacyIDs += current.map(\.identifier).filter { $0 != target.identifier }
            } else if let previous = current.first {
                let date = (previous.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
                result.issues[target.taskID] = .previousRemains(at: date)
            } else {
                result.issues[target.taskID] = .notScheduled
            }
        }
        if !legacyIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: legacyIDs)
        }
        // The user can revoke permission in Settings while add is suspended.
        if !result.isClear {
            let current = await authorizationState()
            if current == .denied || current == .notDetermined {
                if current == .denied {
                    let ids = verified.map(\.identifier).filter(TaskReminderRules.isManagedIdentifier)
                    if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
                }
                for target in desired {
                    result.issues[target.taskID] = current == .denied ? .denied : .permissionRequired
                }
            }
            for id in cancelledDuringPass { result.issues[id] = nil }
        }
        return result
    }

    private func matches(_ request: UNNotificationRequest, _ target: TaskReminderSnapshot) -> Bool {
        guard request.identifier == target.identifier, request.content.title == target.title else { return false }
#if DEBUG
        if PlanBaseLaunchEnvironment.usesNotificationDeliveryFixture {
            return request.trigger is UNTimeIntervalNotificationTrigger
        }
#endif
        let date = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
        return TaskReminderRules.normalizedDate(date) == target.reminderAt
    }

    private func request(for snapshot: TaskReminderSnapshot) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = snapshot.title
        content.body = "예정된 작업 시간입니다."
        content.sound = .default
        content.userInfo = [
            TaskNotificationRoute.taskIDKey: snapshot.taskID.uuidString,
            TaskNotificationRoute.plannedDayKey: snapshot.plannedDayKey
        ]

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone()
        var components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: snapshot.reminderAt
        )
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        let trigger: UNNotificationTrigger
#if DEBUG
        if PlanBaseLaunchEnvironment.usesNotificationDeliveryFixture {
            trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: 5,
                repeats: false
            )
        } else {
            trigger = UNCalendarNotificationTrigger(
                dateMatching: components,
                repeats: false
            )
        }
#else
        trigger = UNCalendarNotificationTrigger(
            dateMatching: components,
            repeats: false
        )
#endif
        return UNNotificationRequest(
            identifier: snapshot.identifier,
            content: content,
            trigger: trigger
        )
    }
}

#if DEBUG
@MainActor
@Observable
final class ReminderSchedulingFixture: TaskNotificationCenterClient {
    enum Scenario: String, CaseIterable { case new, replacement, denied, unavailable }
    static let shared: ReminderSchedulingFixture? = {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--ui-testing"),
              let scenario = Scenario.allCases.first(where: {
                  args.contains("--ui-testing-reminder-fail-" + $0.rawValue)
              }) else { return nil }
        return ReminderSchedulingFixture(scenario)
    }()

    let scenario: Scenario
    private var recovered = false
    private var pending: [UNNotificationRequest] = []
    private var latest: UNNotificationRequest?
    private(set) var zone = TimeZone(identifier: "Asia/Seoul") ?? .current
    private var zoneChangeRequest: UNNotificationRequest?
    private var readAfterZoneChange = false

    private init(_ scenario: Scenario) {
        self.scenario = scenario
    }

    var audit: String {
        let matches = pending.count == 1 && pending.first === latest
        var value = "pending=\(pending.count) latest=\(matches)"
        if readAfterZoneChange {
            value += " unchanged=\(pending.first === zoneChangeRequest)"
        }
        return value
    }

    func changeSchedulingZone() {
        zoneChangeRequest = pending.first
        zone = TimeZone(identifier: "America/New_York") ?? .current
        NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
    }

    func recoverForRetry() { recovered = true }
    func authorizationState() async -> TaskNotificationAuthorizationState {
        if scenario == .unavailable && !recovered { return .unavailable }
        return scenario == .denied && !recovered ? .denied : .authorized
    }
    func requestAlertAndSoundAuthorization() async throws {}
    func pendingNotificationRequests() async -> [UNNotificationRequest] {
        if zoneChangeRequest != nil { readAfterZoneChange = true }
        return pending
    }
    func deliveredNotificationRequests() async -> [UNNotificationRequest] { [] }
    func add(_ request: UNNotificationRequest) async throws {
        latest = request
        guard recovered || (scenario == .replacement && pending.isEmpty) else {
            throw CocoaError(.fileWriteUnknown)
        }
        pending.removeAll { $0.identifier == request.identifier }
        pending.append(request)
    }
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        pending.removeAll { identifiers.contains($0.identifier) }
    }
    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {}
}
#endif

struct TaskNotificationRoute: Equatable, Sendable {
    static let taskIDKey = "taskID"
    static let plannedDayKey = "plannedDayKey"

    var taskID: UUID
    var fallbackDayKey: String?

    init?(userInfo: [AnyHashable: Any]) {
        guard let taskIDValue = userInfo[Self.taskIDKey] as? String,
              let taskID = UUID(uuidString: taskIDValue) else { return nil }
        self.taskID = taskID
        if let dayKey = userInfo[Self.plannedDayKey] as? String,
           DayKey.date(from: dayKey) != nil {
            fallbackDayKey = dayKey
        } else {
            fallbackDayKey = nil
        }
    }
}

@MainActor
final class TaskNotificationRouteStore {
    static let shared = TaskNotificationRouteStore()
    static let didReceiveRoute = Notification.Name("PlanBaseTaskNotificationRoute")

    private var pendingRoute: TaskNotificationRoute?

    func enqueue(_ route: TaskNotificationRoute) {
        pendingRoute = route
        NotificationCenter.default.post(name: Self.didReceiveRoute, object: nil)
    }

    func consume() -> TaskNotificationRoute? {
        defer { pendingRoute = nil }
        return pendingRoute
    }
}

final class PlanBaseAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler(LegacyFocusNotifications.owns(notification.request.identifier) ? [] : [.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        guard !LegacyFocusNotifications.owns(response.notification.request.identifier),
              userInfo[LegacyFocusNotifications.routeKindKey] as? String != LegacyFocusNotifications.routeKindValue else { return }
        let route = TaskNotificationRoute(
            userInfo: userInfo
        )
        guard let route else { return }
        await TaskNotificationRouteStore.shared.enqueue(route)
    }
}
#endif
