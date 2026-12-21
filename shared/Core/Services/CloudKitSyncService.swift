import CloudKit
import CoreData
import Foundation
import Observation
import OSLog
import SwiftData

@available(watchOS 11, *)
public enum CloudKitSyncEventKind: String, Hashable, Sendable {
    case setup
    case `import`
    case export
    case unknown
}

@available(watchOS 11, *)
public struct CloudKitSyncEventSummary: Equatable, Sendable {
    public let identifier: UUID
    public let kind: CloudKitSyncEventKind
    public let startedAt: Date?
    public let completedAt: Date?
    public let isCompleted: Bool
    public let succeeded: Bool
    public let errorDescription: String?
    public let isSystemDeferred: Bool

    public init(
        identifier: UUID = UUID(),
        kind: CloudKitSyncEventKind,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        isCompleted: Bool,
        succeeded: Bool,
        errorDescription: String? = nil,
        isSystemDeferred: Bool = false
    ) {
        self.identifier = identifier
        self.kind = kind
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.isCompleted = isCompleted
        self.succeeded = succeeded
        self.errorDescription = errorDescription
        self.isSystemDeferred = isSystemDeferred
    }
}

@available(watchOS 11, *)
public enum CloudKitAccountAvailability: Equatable, Sendable {
    case checking
    case available
    case noAccount
    case restricted
    case temporarilyUnavailable
    case unavailable(String?)

    public var title: String {
        switch self {
        case .checking:
            "iCloud 확인 중"
        case .available:
            "iCloud 연결됨"
        case .noAccount:
            "iCloud 로그인 필요"
        case .restricted:
            "iCloud 사용 제한됨"
        case .temporarilyUnavailable:
            "iCloud 일시 사용 불가"
        case .unavailable:
            "iCloud 상태 확인 실패"
        }
    }

    public var systemImage: String {
        switch self {
        case .checking:
            "icloud"
        case .available:
            "icloud.fill"
        case .noAccount, .restricted, .temporarilyUnavailable, .unavailable:
            "exclamationmark.icloud"
        }
    }
}

@MainActor
@Observable
@available(watchOS 11, *)
public final class CloudKitSyncMonitor {
    public private(set) var accountAvailability: CloudKitAccountAvailability = .checking
    public private(set) var isSyncing = false
    public private(set) var lastSuccessfulSyncAt: Date?
    public private(set) var lastEventKind: CloudKitSyncEventKind?
    public private(set) var syncErrorDescription: String?
    public private(set) var syncAdvisoryDescription: String?
    public private(set) var dataIssueDescription: String?

    private let containerIdentifier: String
    private var activeEventIDs: Set<UUID> = []
    private struct EventStart {
        let date: Date?
        let observedOrder: UInt64
    }

    private struct EventFailure {
        let kind: CloudKitSyncEventKind
        let completedAt: Date?
        let observedOrder: UInt64
        let description: String

        func precedes(_ start: EventStart) -> Bool {
            if let completedAt, let startedAt = start.date {
                return completedAt.timeIntervalSinceReferenceDate <= startedAt.timeIntervalSinceReferenceDate
            }
            return observedOrder < start.observedOrder
        }
    }

    private var eventOrder: UInt64 = 0
    private var eventStarts: [UUID: EventStart] = [:]
    private var successfulStarts: [CloudKitSyncEventKind: EventStart] = [:]
    private var eventErrorsByID: [UUID: EventFailure] = [:]
    private var eventErrorOrder: [UUID] = []
    private var accountStatusErrorDescription: String?

    public init(
        containerIdentifier: String = PlanBaseContainerFactory.cloudKitContainerIdentifier
    ) {
        self.containerIdentifier = containerIdentifier
    }

    public var title: String {
        if isSyncing { return "iCloud 동기화 중" }
        if lastErrorDescription != nil { return "iCloud 동기화 확인 필요" }
        if syncAdvisoryDescription != nil { return "iCloud 동기화 대기 중" }
        return accountAvailability.title
    }

    public var lastErrorDescription: String? {
        dataIssueDescription ?? syncErrorDescription
    }

    public var systemImage: String {
        if isSyncing { return "arrow.triangle.2.circlepath.icloud" }
        if lastErrorDescription != nil { return "exclamationmark.icloud" }
        if syncAdvisoryDescription != nil { return "clock.arrow.circlepath" }
        return accountAvailability.systemImage
    }

    public func refreshAccountStatus() async {
        accountAvailability = .checking
        do {
            let status = try await Self.fetchAccountStatus(
                containerIdentifier: containerIdentifier
            )
            accountAvailability = Self.availability(for: status)
            accountStatusErrorDescription = nil
            refreshSyncErrorDescription()
        } catch {
            let description = CloudKitErrorDescription.userFacingDescription(for: error)
            accountAvailability = .unavailable(description)
            accountStatusErrorDescription = description
            refreshSyncErrorDescription()
        }
    }

    private nonisolated static func fetchAccountStatus(
        containerIdentifier: String
    ) async throws -> CKAccountStatus {
        // CKContainer initialization can synchronously enter CloudKit. Keep it
        // off the main actor to avoid a launch-time lock inversion with SwiftUI.
        try await Swift.Task.detached(priority: .utility) {
            let container = CKContainer(identifier: containerIdentifier)
            return try await container.accountStatus()
        }.value
    }

    public func record(
        _ summary: CloudKitSyncEventSummary,
        at date: Date = Date()
    ) {
        eventOrder &+= 1
        let previousStart = eventStarts[summary.identifier]
        let start = EventStart(
            date: summary.startedAt ?? previousStart?.date,
            observedOrder: previousStart?.observedOrder ?? eventOrder
        )
        lastEventKind = summary.kind
        guard summary.isCompleted else {
            eventStarts[summary.identifier] = start
            activeEventIDs.insert(summary.identifier)
            refreshSyncingState()
            return
        }

        activeEventIDs.remove(summary.identifier)
        eventStarts.removeValue(forKey: summary.identifier)
        if summary.succeeded {
            lastSuccessfulSyncAt = date
            syncAdvisoryDescription = nil
            eventErrorsByID.removeValue(forKey: summary.identifier)
            if summary.kind != .unknown {
                // A later retry may have a new event UUID. Clear only failures
                // of the same operation that ended before that retry started;
                // a successful overlapping export cannot resolve its sibling.
                let resolved = eventErrorsByID.compactMap { id, failure in
                    failure.kind == summary.kind && failure.precedes(start) ? id : nil
                }
                for id in resolved { eventErrorsByID.removeValue(forKey: id) }
                if let previous = successfulStarts[summary.kind] {
                    let isLater: Bool
                    if let currentDate = start.date, let previousDate = previous.date {
                        isLater = currentDate > previousDate
                    } else {
                        isLater = start.observedOrder > previous.observedOrder
                    }
                    if isLater { successfulStarts[summary.kind] = start }
                } else {
                    successfulStarts[summary.kind] = start
                }
            }
            eventErrorOrder.removeAll { eventErrorsByID[$0] == nil }
            if summary.kind == .import,
               dataIssueDescription?.hasPrefix("동기화 후") == true {
                dataIssueDescription = nil
            }
        } else if summary.isSystemDeferred {
            syncAdvisoryDescription =
                summary.errorDescription ?? CloudKitErrorDescription.systemDeferred
            eventErrorsByID.removeValue(forKey: summary.identifier)
            eventErrorOrder.removeAll { $0 == summary.identifier }
        } else {
            syncAdvisoryDescription = nil
            let failure = EventFailure(
                kind: summary.kind,
                completedAt: summary.completedAt,
                observedOrder: eventOrder,
                description: summary.errorDescription ?? "알 수 없는 동기화 오류"
            )
            // CloudKit can deliver completion notifications out of order.
            if summary.kind != .unknown,
               let recoveredStart = successfulStarts[summary.kind],
               failure.precedes(recoveredStart) {
                eventErrorsByID.removeValue(forKey: summary.identifier)
                eventErrorOrder.removeAll { $0 == summary.identifier }
            } else {
                eventErrorsByID[summary.identifier] = failure
                eventErrorOrder.removeAll { $0 == summary.identifier }
                eventErrorOrder.append(summary.identifier)
            }
        }
        refreshSyncingState()
        refreshSyncErrorDescription()
    }

    public func recordReconciliationFailure(_ error: any Error) {
        dataIssueDescription = "동기화 후 데이터 정리 실패: \(error.localizedDescription)"
    }

    public func recordStartupFailure(_ error: any Error) {
        dataIssueDescription = "데이터 점검 실패: \(error.localizedDescription)"
    }

    public func recordIssue(_ description: String) {
        dataIssueDescription = description
    }

    public func clearError() {
        accountStatusErrorDescription = nil
        eventErrorsByID = [:]
        eventErrorOrder = []
        successfulStarts = [:]
        syncAdvisoryDescription = nil
        refreshSyncErrorDescription()
        dataIssueDescription = nil
    }

    private func refreshSyncingState() {
        isSyncing = !activeEventIDs.isEmpty
    }

    private func refreshSyncErrorDescription() {
        let latestEventError = eventErrorOrder.reversed().lazy.compactMap {
            self.eventErrorsByID[$0]?.description
        }.first
        syncErrorDescription = accountStatusErrorDescription ?? latestEventError
    }
}

@available(watchOS 11, *)
public enum CloudKitSyncService {
    private static let logger = Logger(
        subsystem: PlanBaseCompatibility.appStoreBundleIdentifier,
        category: "CloudKitSync"
    )

    public static var eventChangedNotification: Notification.Name {
        NSPersistentCloudKitContainer.eventChangedNotification
    }

    public static func summary(from notification: Notification) -> CloudKitSyncEventSummary? {
        guard let event = notification.userInfo?[
            NSPersistentCloudKitContainer.eventNotificationUserInfoKey
        ] as? NSPersistentCloudKitContainer.Event else {
            return nil
        }

        let eventError = event.error
        if let eventError, event.endDate != nil, !event.succeeded {
            logFailure(kind: kind(for: event.type), error: eventError)
        }

        return CloudKitSyncEventSummary(
            identifier: event.identifier,
            kind: kind(for: event.type),
            startedAt: event.startDate,
            completedAt: event.endDate,
            isCompleted: event.endDate != nil,
            succeeded: event.succeeded,
            errorDescription: eventError.map(CloudKitErrorDescription.userFacingDescription),
            isSystemDeferred: eventError.map(CloudKitErrorDescription.isSystemDeferred) ?? false
        )
    }

    static func logFailure(kind: CloudKitSyncEventKind, error: any Error) {
        let diagnostic = CloudKitErrorDescription.diagnosticDescription(for: error)
        logger.error("CloudKit \(kind.rawValue, privacy: .public) failed: \(diagnostic, privacy: .public)")
    }

    public static func shouldReconcile(after summary: CloudKitSyncEventSummary) -> Bool {
        summary.kind == .import && summary.isCompleted && summary.succeeded
    }

    public static func shouldScheduleActivityReconciliation(
        after summary: CloudKitSyncEventSummary
    ) -> Bool {
        shouldReconcile(after: summary)
    }

    @MainActor
    public static func reconcileIfNeeded(
        after summary: CloudKitSyncEventSummary,
        context: ModelContext,
        activityCoordinator: TaskActivityImportCoordinator? = nil
    ) throws {
        guard shouldReconcile(after: summary) else { return }
        // Imported rows may already be saved even when convergence makes no edits.
        try PersistenceCommandService.perform(in: context, invalidating: .all) {
            _ = try DataIntegrityService.reconcile(
                context: context,
                saveChanges: false,
                backfillLegacyTaskActivity: false,
                scope: .live,
                inspectDiaryAttachment: DiaryAttachmentService.inspectReusingSuccessfulDecode
            )
        }
        activityCoordinator?.didReconcile(summary, in: context)
    }

    @MainActor
    @discardableResult
    public static func handle(
        _ notification: Notification,
        context: ModelContext
    ) throws -> CloudKitSyncEventSummary? {
        guard let summary = summary(from: notification) else { return nil }
        try reconcileIfNeeded(after: summary, context: context)
        return summary
    }
}

@available(watchOS 11, *)
private extension CloudKitSyncService {
    static func kind(
        for eventType: NSPersistentCloudKitContainer.EventType
    ) -> CloudKitSyncEventKind {
        switch eventType {
        case .setup:
            .setup
        case .import:
            .import
        case .export:
            .export
        @unknown default:
            .unknown
        }
    }
}

@available(watchOS 11, *)
private extension CloudKitSyncMonitor {
    static func availability(for status: CKAccountStatus) -> CloudKitAccountAvailability {
        switch status {
        case .available:
            .available
        case .noAccount:
            .noAccount
        case .restricted:
            .restricted
        case .temporarilyUnavailable:
            .temporarilyUnavailable
        case .couldNotDetermine:
            .unavailable(nil)
        @unknown default:
            .unavailable(nil)
        }
    }
}
