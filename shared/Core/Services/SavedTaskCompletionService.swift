import Foundation
import SwiftData

@available(watchOS 11, *)
struct SavedTaskCompletionSummary: Equatable, Sendable {
    var count = 0
    var lastDayKey: String?

    func lastDayLabel(relativeTo today: Date) -> String? {
        guard let lastDayKey, let date = DayKey.date(from: lastDayKey) else { return nil }
        let calendar = DayKey.calendar
        if calendar.isDate(date, inSameDayAs: today) { return "오늘" }
        if calendar.isDate(date, inSameDayAs: DayKey.addingDays(-1, to: today)) { return "어제" }
        let monthDay = "\(calendar.component(.month, from: date))월 \(calendar.component(.day, from: date))일"
        if calendar.isDate(date, equalTo: today, toGranularity: .year) { return monthDay }
        return "\(calendar.component(.year, from: date))년 " + monthDay
    }
}

@available(watchOS 11, *)
enum SavedTaskCompletionService {
    /// Read committed history only when the library is open. Quick entry and
    /// search use the existing catalog and never need to fetch activity.
    @concurrent
    static func summaries(itemIDsBySource: [UUID: UUID], in container: ModelContainer) async throws
        -> [UUID: SavedTaskCompletionSummary]
    {
        guard !itemIDsBySource.isEmpty else { return [:] }
        try Swift.Task.checkCancellation()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try sourceIDsByTask(itemIDsBySource, in: context)
        let ids = Array(sources.keys)
        var summaries: [UUID: SavedTaskCompletionSummary] = [:]
        let days = IntegrityDayKeyLookup()
        for start in stride(from: 0, to: ids.count, by: 200) {
            try Swift.Task.checkCancellation()
            let batch = Array(ids[start..<min(start + 200, ids.count)])
            let lastDays = try lastActivityDays(for: batch, days: days, in: context)
            for (taskID, day) in lastDays {
                guard let sourceID = sources[taskID] else { continue }
                var summary = summaries[sourceID, default: .init()]
                summary.count += 1
                summary.lastDayKey = max(summary.lastDayKey ?? day, day)
                summaries[sourceID] = summary
            }
        }
        return summaries
    }

    private static func sourceIDsByTask(_ items: [UUID: UUID], in context: ModelContext) throws -> [UUID: UUID] {
        // The bookmark and the copied content have independent identities.
        // The original card and manually linked cards have no matching item.
        // Apply the newest link last, using the same tie-break as mergeSavedLinks.
        var descriptor = FetchDescriptor<Task>(
            predicate: #Predicate { $0.supersededAt == nil && $0.savedTaskId != nil },
            sortBy: [SortDescriptor(\Task.savedLinkUpdatedAt), SortDescriptor(\Task.instanceID)])
        descriptor.propertiesToFetch = [\.id, \.savedTaskId, \.sourceTemplateItemId, \.savedLinkUpdatedAt, \.instanceID]
        var sources: [UUID: UUID] = [:]
        try context.enumerate(descriptor, batchSize: 256) { task in
            try Swift.Task.checkCancellation()
            guard let source = task.savedTaskId else { return }
            if let item = task.sourceTemplateItemId, items[source] == item {
                sources[task.id] = source
            } else {
                sources[task.id] = nil
            }
        }
        return sources
    }

    private static func lastActivityDays(for ids: [UUID], days: IntegrityDayKeyLookup, in context: ModelContext)
        throws -> [UUID: String]
    {
        let descriptor = FetchDescriptor<TaskCompletionActivity>(
            predicate: #Predicate { ids.contains($0.taskId) })
        var latest: [UUID: String] = [:]
        var captures: [UUID: [Date]] = [:]
        var legacy: [(taskID: UUID, day: String, time: Date)] = []
        try context.enumerate(descriptor, batchSize: 256) { activity in
            try Swift.Task.checkCancellation()
            guard let origin = TaskActivityRules.origin(for: activity.originRawValue),
                  DataIntegrityService.isFinite(activity.occurredAt),
                  let day = days.validKey(activity.activityDayKey) else { return }
            let id = activity.taskId
            if origin == .captured {
                // Even an undone capture suppresses its late UTC backfill.
                captures[id, default: []].append(activity.occurredAt)
                if activity.supersededAt == nil { latest[id] = max(latest[id] ?? day, day) }
            } else if activity.supersededAt == nil {
                legacy.append((id, day, activity.occurredAt))
            }
        }
        for row in legacy {
            if captures[row.taskID]?.contains(where: {
                TaskActivityRules.representsSameCompletion($0, row.time)
            }) == true { continue }
            latest[row.taskID] = max(latest[row.taskID] ?? row.day, row.day)
        }
        return latest
    }
}
