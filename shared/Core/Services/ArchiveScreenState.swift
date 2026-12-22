import Foundation
import Observation

/// Owned by the app root so navigating to a board does not discard the archive session.
@MainActor
@Observable
@available(watchOS 11, *)
public final class ArchiveScreenState {
    public var pane: ArchivePane = .activity
    public var reviewFilter = ReviewDiscoveryFilter()
    public var reviewSession: ReviewDiscoverySession?
    public var reviewScrollDayKey: String?
    public var selectedReviewDayKey: String?
    public var reviewShowsDetail = false
    public var filter = ArchiveFilter(contentMode: .dailyActivity)
    public var querySession: ArchiveQuerySession?
    public var activitySession: ActivityOverviewSession?
    /// Start each window expanded. Remember a manual collapse when switching tabs.
    public var showsActivityOverview = true
    public var selectedActivityDayKey: String?
    public var expandedTaskDays: Set<String> = []
    public var expandedReviewDays: Set<String> = []
    public var scrollDayKey: String?

    public init() {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-archive-collapsed") {
            showsActivityOverview = false
        }
#endif
    }
}

@available(watchOS 11, *)
public struct ArchiveDaySelection: Identifiable {
    public let date: Date
    public var id: String { DayKey.key(for: date) }

    public init(date: Date) { self.date = date }
}
