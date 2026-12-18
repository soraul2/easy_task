import Foundation
import SwiftData
import Testing

@testable import EasyTaskCore

private func activityDate(_ key: String, hour: Int = 0, minute: Int = 0) throws -> Date {
    let date = try #require(DayKey.date(from: key))
    return try #require(DayKey.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date))
}

private func dailyFilter(_ day: Date) -> ArchiveFilter {
    ArchiveFilter(contentMode: .dailyActivity, period: .custom, customStartDate: day, customEndDate: day)
}

@Test @MainActor
func dailyActivityRefreshIncludesPendingEditsAndLateHistoricalImport() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    context.autosaveEnabled = false
    let day = try activityDate("2020-01-01")
    let task = Task(title: "과거 작업", plannedAt: day, order: 100)
    context.insert(task)
    let start = TaskProgressEvent(taskId: task.id, kind: .started, occurredAt: day)
    context.insert(start)
    try context.save()
    let service = DailyActivityQueryService(context: context)
    let first = try await service.page(filter: dailyFilter(day))
    #expect(first.records.first?.activityEntries?.first?.evidence.progressSeconds == 0)
    // User edits use the normal save boundary; imported progress can still be pending.
    let editable = try #require(context.fetch(BoundedQueryService.taskCandidatesDescriptor(id: task.id)).first)
    try PersistenceCommandService.perform(in: context) {
        editable.title = "제목 변경"
        editable.updatedAt = day.addingTimeInterval(1)
    }
    context.insert(TaskProgressEvent(taskId: task.id, kind: .stopped, occurredAt: day.addingTimeInterval(600)))
    service.invalidate()
    let refreshed = try await service.page(filter: dailyFilter(day))
    #expect(refreshed.records.first?.activityEntries?.first?.evidence.progressSeconds == 600)
    #expect(refreshed.records.first?.activityEntries?.first?.title == "제목 변경")
    try context.save()
    service.invalidate()
    let all = try await service.page(filter: ArchiveFilter(contentMode: .dailyActivity), referenceDate: day.addingTimeInterval(86400 * 365))
    #expect(all.records.map(\.dayKey) == ["2020-01-01"])
}

@Test
func dailyActivityRespectsShortAndLongCalendarDays() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        let end = try #require(calendar.date(byAdding: .day, value: 1, to: date))
        let projection = TaskProgressProjection(intervals: [.init(startedAt: date, stoppedAt: end)])
        #expect(DailyActivityRules.progressEvidence(projection, on: date, calendar: calendar).progressSeconds == Double(hours * 3600))
    }
}

@Test(arguments: ["America/Los_Angeles", "Asia/Seoul", "Australia/Lord_Howe", "UTC"])
func dailyActivitySparseProjectionMatchesDailyClipping(timeZone: String) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: timeZone))
    for month in [3, 4, 10, 11] {
        let lower = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: 1)))
        let upper = try #require(calendar.date(byAdding: .day, value: 29, to: lower))
        let outside = lower.addingTimeInterval(-3600)
        let boundary = try #require(calendar.date(byAdding: .day, value: 10, to: lower))
        let projection = TaskProgressProjection(
            intervals: [
                .init(startedAt: outside, stoppedAt: lower.addingTimeInterval(0.5)),
                .init(startedAt: lower.addingTimeInterval(3600), stoppedAt: boundary),
                .init(startedAt: boundary, stoppedAt: boundary.addingTimeInterval(90)),
                .init(startedAt: upper, stoppedAt: upper.addingTimeInterval(300_000)),
                .init(startedAt: upper, stoppedAt: lower),
            ], recordedStarts: [outside, lower, boundary, upper],
            unknownIntervalStarts: [boundary.addingTimeInterval(1800)])
        let sparse = DailyActivityRules.progressEvidenceByDay(projection, from: lower, through: upper, calendar: calendar)
        var date = lower
        while date <= upper {
            let expected = DailyActivityRules.progressEvidence(projection, on: date, calendar: calendar)
            #expect((sparse[date] ?? .init()) == expected)
            date = try #require(calendar.date(byAdding: .day, value: 1, to: date))
        }
        #expect(sparse.keys.allSatisfy { lower <= $0 && $0 <= upper })
        #expect(DailyActivityRules.progressEvidenceByDay(projection, from: upper, through: lower, calendar: calendar).isEmpty)
    }
}

@Test @MainActor
func dailyActivityCombinesWorkWithoutReviewAndKeepsCompletionAfterReopening() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let day = try activityDate("2026-09-04")
    let task = Task(title: "기획서", status: .todo, plannedAt: try activityDate("2026-09-02"), order: 100)
    context.insert(task)
    try TaskActivityService.recordCapturedCompletion(taskID: task.id, occurredAt: day, in: context)
    context.insert(TaskProgressEvent(taskId: task.id, kind: .started, occurredAt: day))
    context.insert(
        TaskProgressEvent(taskId: task.id, kind: .stopped, occurredAt: day.addingTimeInterval(2400)))
    context.insert(
        FocusSession(
            taskId: task.id, startedAt: day, endedAt: day.addingTimeInterval(1500),
            plannedDurationSeconds: 1500, focusedDurationSeconds: 1200, outcome: .completed))
    try context.save()
    let page = try await DailyActivityQueryService(context: context).page(filter: dailyFilter(day))
    let record = try #require(page.records.first)
    let entry = try #require(record.activityEntries?.first)
    #expect(record.review == nil)
    #expect(record.activityEntries?.count == 1)
    #expect(entry.title == "기획서")
    #expect(entry.evidence.completed)
    #expect(entry.evidence.progressSeconds == 2400)
    #expect(entry.evidence.focusSeconds == 1200)
    #expect(entry.evidence.focusSessionCount == 1)
    #expect(task.status == TaskStatus.todo.rawValue)
    #expect(entry.completionStatusText == "현재 할 일 · 완료 이력 유지")
}

@Test @MainActor
func dailyActivityClipsClosedProgressButAttributesFocusToEndDay() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let start = try activityDate("2026-09-03", hour: 23, minute: 50)
    let end = try activityDate("2026-09-04", hour: 0, minute: 20)
    let task = Task(title: "읽기", plannedAt: start, order: 100)
    context.insert(task)
    context.insert(TaskProgressEvent(taskId: task.id, kind: .started, occurredAt: start))
    context.insert(TaskProgressEvent(taskId: task.id, kind: .stopped, occurredAt: end))
    context.insert(
        FocusSession(
            taskId: task.id, startedAt: start, endedAt: end,
            plannedDurationSeconds: 1800, focusedDurationSeconds: 1500, outcome: .stopped))
    try context.save()
    let service = DailyActivityQueryService(context: context)
    let first = try await service.page(filter: dailyFilter(start))
    let second = try await service.page(filter: dailyFilter(end))
    #expect(first.records.first?.activityEntries?.first?.evidence.progressSeconds == 600)
    #expect(first.records.first?.activityEntries?.first?.evidence.focusSeconds == 0)
    #expect(second.records.first?.activityEntries?.first?.evidence.progressSeconds == 1200)
    #expect(second.records.first?.activityEntries?.first?.evidence.focusSeconds == 1500)
}

@Test @MainActor
func dailyActivityFindsIntervalsWithBothBoundariesOutsideWindow() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let task = Task(title: "장기 진행", plannedAt: try activityDate("2026-08-01"), order: 100)
    context.insert(task)
    context.insert(
        TaskProgressEvent(taskId: task.id, kind: .started, occurredAt: try activityDate("2026-08-01")))
    context.insert(
        TaskProgressEvent(taskId: task.id, kind: .stopped, occurredAt: try activityDate("2026-09-04")))
    try context.save()
    let page = try await DailyActivityQueryService(context: context).page(
        filter: dailyFilter(try activityDate("2026-08-20")))
    #expect(page.records.first?.dayKey == "2026-08-20")
    #expect(page.records.first?.activityEntries?.first?.evidence.progressSeconds == 86400)
}

@Test @MainActor
func dailyActivityDoesNotInventOpenOrCompatibilityDuration() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let start = try activityDate("2026-09-01", hour: 10)
    let task = Task(title: "열린 시작", plannedAt: start, order: 100)
    context.insert(task)
    context.insert(TaskProgressEvent(taskId: task.id, kind: .started, occurredAt: start))
    context.insert(TaskProgressEvent(taskId: UUID(), kind: .stopped, occurredAt: start))
    try context.save()
    let service = DailyActivityQueryService(context: context)
    let first = try await service.page(filter: dailyFilter(start))
    let later = try await service.page(filter: dailyFilter(try activityDate("2026-09-03")))
    #expect(first.records.first?.activityEntries?.first?.evidence.started == true)
    #expect(first.records.first?.activityEntries?.first?.evidence.progressSeconds == 0)
    #expect(later.records.isEmpty)
    context.insert(
        TaskProgressEvent(
            taskId: task.id, kind: .stopped, origin: .compatibilityBoundary,
            occurredAt: try activityDate("2026-09-02")))
    try context.save()
    service.invalidate()
    let unknown = try await service.page(filter: dailyFilter(start))
    #expect(unknown.records.first?.activityEntries?.first?.evidence.unknownProgress == true)
    #expect(unknown.records.first?.activityEntries?.first?.evidence.progressSeconds == 0)
}

@Test @MainActor
func dailyActivityPreservesMissingTaskAndDeduplicatesFocusVersions() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let day = try activityDate("2026-09-04")
    let taskID = UUID()
    let sessionID = UUID()
    for update in 0..<2 {
        context.insert(
            FocusSession(
                id: sessionID, taskId: taskID, startedAt: day, endedAt: day.addingTimeInterval(1000),
                plannedDurationSeconds: 1500, focusedDurationSeconds: 600 + update * 300,
                outcome: .stopped, updatedAt: day.addingTimeInterval(Double(update))))
    }
    try context.save()
    let page = try await DailyActivityQueryService(context: context).page(filter: dailyFilter(day))
    let entry = try #require(page.records.first?.activityEntries?.first)
    #expect(entry.canOpenTask == false)
    #expect(entry.evidence.focusSeconds == 900)
    #expect(entry.evidence.focusSessionCount == 1)
    #expect(page.records.first?.tasks.isEmpty == true)
}

@Test @MainActor
func dailyActivityFallbackDoesNotDuplicateCapturedActivityOnAnotherDate() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let planned = try activityDate("2026-09-02")
    let actual = try activityDate("2026-09-04")
    let delayed = Task(title: "나중에 완료", status: .done, plannedAt: planned, order: 100)
    delayed.completedDayKey = "2026-09-02"
    let legacy = Task(title: "이전 완료", status: .done, plannedAt: planned, order: 200)
    legacy.completedDayKey = "2026-09-02"
    context.insert(delayed)
    context.insert(legacy)
    try TaskActivityService.recordCapturedCompletion(taskID: delayed.id, occurredAt: actual, in: context)
    try context.save()
    let service = DailyActivityQueryService(context: context)
    let oldDay = try await service.page(filter: dailyFilter(planned))
    let newDay = try await service.page(filter: dailyFilter(actual))
    #expect(oldDay.records.first?.activityEntries?.map(\.id) == [legacy.id])
    #expect(oldDay.records.first?.activityEntries?.first?.evidence.legacyCompletion == true)
    #expect(newDay.records.first?.activityEntries?.map(\.id) == [delayed.id])
}

@Test @MainActor
func dailyActivitySearchAndPaginationIncludeProgressOnlyDays() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let today = try activityDate("2026-09-04")
    for offset in 0..<35 {
        let date = DayKey.addingDays(-offset, to: today)
        let task = Task(title: "진행 \(offset)", plannedAt: date, order: 100)
        context.insert(task)
        context.insert(TaskProgressEvent(taskId: task.id, kind: .started, occurredAt: date))
    }
    try context.save()
    let service = DailyActivityQueryService(context: context)
    let filter = ArchiveFilter(contentMode: .dailyActivity)
    let first = try await service.page(filter: filter, referenceDate: today)
    let second = try await service.page(
        filter: filter, beforeDayKey: first.nextBeforeDayKey, referenceDate: today)
    #expect(first.records.count == 30)
    #expect(first.hasMore)
    #expect(second.records.count == 5)
    #expect(!second.hasMore)
    #expect(Set((first.records + second.records).map(\.dayKey)).count == 35)
    var search = filter
    search.searchText = "진행 34"
    let result = try await service.page(filter: search, referenceDate: today)
    #expect(result.records.count == 1)
    #expect(result.records.first?.activityEntries?.first?.title == "진행 34")
}

@Test @MainActor
func dailyActivityBatchedHistoryPreservesRepresentativesAndChecklistSearch() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    context.autosaveEnabled = false
    let day = try activityDate("2026-09-04")
    var ids = [UUID]()
    for index in 0...304 {
        let task = Task(title: "작업 \(index)", plannedAt: day, order: Double(index), updatedAt: day)
        context.insert(task)
        ids.append(task.id)
        context.insert(TaskProgressEvent(taskId: task.id, kind: .started,
                                         occurredAt: day.addingTimeInterval(index.isMultiple(of: 2) ? -60 : 60)))
        context.insert(TaskProgressEvent(taskId: task.id, kind: .stopped,
                                         occurredAt: day.addingTimeInterval(900)))
        guard index.isMultiple(of: 100) else { continue }
        let older = Task(id: task.id, title: "이전", plannedAt: day, order: 0,
                         updatedAt: day.addingTimeInterval(-1))
        let inactive = Task(id: task.id, title: "비활성", plannedAt: day, order: 0,
                            updatedAt: day.addingTimeInterval(1))
        inactive.supersededAt = day
        context.insert(older)
        context.insert(inactive)
        for order in [2, 1, 0] {
            let item = TaskChecklistItem(taskId: task.id, title: "준비 \(order)", order: Double(order))
            if order == 0 { item.supersededAt = day }
            context.insert(item)
        }
    }
    try context.save()
    let service = DailyActivityQueryService(context: context)
    let first = try await service.page(filter: dailyFilter(day))
    let all = try #require(first.records.first?.activityEntries)
    #expect(all.map(\.id) == ids)
    #expect(all.allSatisfy { $0.matchingChecklistTitles.isEmpty })
    #expect(all.enumerated().allSatisfy { index, entry in
        entry.evidence.progressSeconds == (index.isMultiple(of: 2) ? 900 : 840)
    })
    var filter = dailyFilter(day)
    filter.searchText = "준비"
    let searched = try await service.page(filter: filter)
    let record = try #require(searched.records.first)
    let entries = try #require(record.activityEntries)
    let matches = [ids[0], ids[100], ids[200], ids[300]]
    #expect(record.matchedTaskIDs == Set(matches))
    #expect(entries.prefix(4).map(\.id) == matches)
    #expect(entries.prefix(4).allSatisfy { $0.matchingChecklistTitles == ["준비 1", "준비 2"] })
    #expect(entries.dropFirst(4).map(\.id) == ids.filter { !matches.contains($0) })
    #expect(record.tasks.map(\.id) == entries.map(\.id))
    #expect(!context.hasChanges)
}

@Test @MainActor
func dailyActivityFallbackUsesCompletionDatePrecedenceAcrossMultiplePages() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    context.autosaveEnabled = false
    let day = try activityDate("2026-09-04")
    let other = DayKey.addingDays(-1, to: day)
    let key = DayKey.key(for: day)
    let otherKey = DayKey.key(for: other)
    var expected: Set<UUID> = []
    var captured: Set<UUID> = []
    for index in 0..<512 {
        let task = Task(title: "완료 \(index)", status: .done, plannedAt: day, order: Double(index))
        context.insert(task)
        expected.insert(task.id)
        switch index % 8 {
        case 0:
            task.completedDayKey = key
            task.completedAt = other
            task.archivedDayKey = otherKey
        case 1:
            task.completedAt = day
            task.archivedDayKey = otherKey
        case 2:
            task.archivedDayKey = key
        case 3:
            break  // Only the planned date is known.
        case 4:
            task.completedAt = other
            task.archivedDayKey = key
            expected.remove(task.id)
        case 5:
            task.completedDayKey = otherKey
            task.completedAt = day
            expected.remove(task.id)
        case 6:
            task.archivedDayKey = otherKey
            expected.remove(task.id)
        default:
            try TaskActivityService.recordCapturedCompletion(taskID: task.id, occurredAt: day, in: context)
            captured.insert(task.id)
        }
    }
    try context.save()
    let done = try BoundedQueryService.archiveTasks(from: key, through: key, basis: .completed, in: context)
    #expect(Set(done.map(\.id)) == expected)
    let page = try await DailyActivityQueryService(context: context).page(filter: dailyFilter(day))
    let entries = try #require(page.records.first?.activityEntries)
    #expect(page.records.map(\.dayKey) == [key])
    #expect(entries.count == expected.count)
    #expect(Set(entries.filter(\.evidence.completed).map(\.id)) == captured)
    #expect(Set(entries.filter(\.evidence.legacyCompletion).map(\.id)) == expected.subtracting(captured))
    #expect(!context.hasChanges)
}

@Test @MainActor
func dailyActivityDeletionDuringLegacyScanRejectsStalePageAndCanRetry() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let writer = container.mainContext
    let day = try activityDate("2026-09-04")
    var rows: [Task] = []
    for index in 0..<300 {
        let instanceID = try #require(UUID(uuidString: String(format: "15860010-0000-4000-8000-%012x", index)))
        let task = Task(instanceID: instanceID, title: "완료 \(index)", status: .done,
                        plannedAt: day, order: Double(index))
        task.completedDayKey = DayKey.key(for: day)
        writer.insert(task)
        rows.append(task)
    }
    try writer.save()
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let service = DailyActivityQueryService(context: context)
    let filter = dailyFilter(day)
    let watched = rows[128].persistentModelID
    let removed = rows[128].id
    var finished = false
    let request = Swift.Task { @MainActor in
        defer { finished = true }
        _ = try await service.page(filter: filter)
    }
    defer { request.cancel() }
    var deleted = false
    while !finished {
        // The middle of the first batch is registered during the real scan.
        if let task: Task = context.registeredModel(for: watched) {
            try PersistenceCommandService.perform(in: context) { context.delete(task) }
            deleted = true
            break
        }
        await Swift.Task.yield()
    }
    try #require(deleted)
    await #expect(throws: DailyActivityReadInvalidated.self) { try await request.value }
    let retry = try await service.page(filter: filter)
    let entries = try #require(retry.records.first?.activityEntries)
    #expect(entries.count == 299)
    #expect(!entries.contains { $0.id == removed })
    #expect(!context.hasChanges)
}

@Test @MainActor
func dailyActivityLegacyFallbackUsesLatestTaskVersionAcrossStatuses() async throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let day = try activityDate("2026-09-04")
    let id = UUID()
    let old = Task(id: id, title: "이전 완료", status: .done, plannedAt: day, order: 100)
    old.completedDayKey = "2026-09-04"
    old.updatedAt = day
    let current = Task(id: id, title: "다시 진행", status: .todo, plannedAt: day, order: 100)
    current.updatedAt = day.addingTimeInterval(1)
    context.insert(old)
    context.insert(current)
    try context.save()
    let page = try await DailyActivityQueryService(context: context).page(filter: dailyFilter(day))
    #expect(page.records.isEmpty)
    #expect(try BoundedQueryService.archiveTasks(from: "2026-09-04", through: "2026-09-04", basis: .completed, in: context).isEmpty)
}
