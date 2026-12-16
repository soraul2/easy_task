import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Test @MainActor
func startupDayKeyNormalizationPreservesMixedGraphAndActualCompletionTimes() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let sharedKey = "2026-07-10"
    let sharedDay = try #require(DayKey.date(from: sharedKey))
    let createdAt = sharedDay.addingTimeInterval(3_600)
    let updatedAt = sharedDay.addingTimeInterval(20 * 3_600)
    let mismatchedDay = DayKey.addingDays(2, to: sharedDay)
    let review = DailyReview(
        dayKey: sharedKey, content: "Repeated day graph",
        createdAt: createdAt, updatedAt: updatedAt
    )
    context.insert(review)

    var events: [CalendarEvent] = []
    var placements: [TemplatePlacement] = []
    for index in 0..<2 {
        let event = CalendarEvent(
            title: "Shared day event \(index)",
            startAt: mismatchedDay.addingTimeInterval(12 * 3_600),
            endAt: mismatchedDay.addingTimeInterval(16 * 3_600),
            createdAt: createdAt, updatedAt: updatedAt
        )
        // A valid stored day key remains authoritative over a mismatching Date.
        event.startDayKey = sharedKey
        event.endDayKey = sharedKey
        let placement = TemplatePlacement(
            sourceTemplateId: nil, templateName: "Shared day placement \(index)",
            dayKey: sharedKey, createdAt: createdAt, updatedAt: updatedAt
        )
        context.insert(event)
        context.insert(placement)
        events.append(event)
        placements.append(placement)
    }

    var tasks: [Task] = []
    var expectedCompletionTimes: [UUID: Date] = [:]
    var expectedArchiveTimes: [UUID: Date] = [:]
    for index in 0..<24 {
        let isCompleted = index.isMultiple(of: 3)
        let task = Task(
            title: "Shared day task \(index)", status: isCompleted ? .done : .todo,
            plannedAt: mismatchedDay.addingTimeInterval(14 * 3_600),
            order: Double(index + 1) * 100,
            eventId: events[index % events.count].id,
            templatePlacementId: placements[index % placements.count].id,
            createdAt: createdAt, updatedAt: updatedAt
        )
        task.plannedDayKey = sharedKey
        if isCompleted {
            let completedAt = sharedDay.addingTimeInterval(10 * 3_600 + Double(index * 37))
            let archivedAt = completedAt.addingTimeInterval(1_817)
            task.completedAt = completedAt
            task.completedDayKey = sharedKey
            task.archivedAt = archivedAt
            task.archivedDayKey = sharedKey
            expectedCompletionTimes[task.id] = completedAt
            expectedArchiveTimes[task.id] = archivedAt
        }
        context.insert(task)
        tasks.append(task)
    }

    var blocks: [DiaryBlock] = []
    for index in 0..<4 {
        let block = DiaryBlock(
            reviewId: review.id, dayKey: sharedKey, type: .text,
            text: "Retained text \(index)", order: Double(index + 1) * 100,
            createdAt: createdAt, updatedAt: updatedAt
        )
        context.insert(block)
        blocks.append(block)
    }
    try context.save()

    // Exercise the actual public reconciliation path, without unrelated legacy
    // completion backfill. No fixture-side copy of normalization rules is used.
    let first = try DataIntegrityService.reconcile(
        context: context, saveChanges: false, backfillLegacyTaskActivity: false
    )
    #expect(first.normalizedFields > 0)
    #expect(first.mergedRecords == 0)
    #expect(first.supersededRecords == 0)
    #expect(first.rewiredReferences == 0)
    #expect(context.hasChanges)
    for event in events {
        #expect(event.startAt == sharedDay)
        #expect(event.endAt == sharedDay)
        #expect(event.startDayKey == sharedKey)
        #expect(event.endDayKey == sharedKey)
        #expect(event.supersededAt == nil)
    }
    for (index, task) in tasks.enumerated() {
        #expect(task.plannedAt == sharedDay)
        #expect(task.plannedDayKey == sharedKey)
        #expect(task.completedAt == expectedCompletionTimes[task.id])
        #expect(task.archivedAt == expectedArchiveTimes[task.id])
        #expect(task.completedDayKey == (expectedCompletionTimes[task.id] == nil ? nil : sharedKey))
        #expect(task.archivedDayKey == (expectedArchiveTimes[task.id] == nil ? nil : sharedKey))
        #expect(task.updatedAt == updatedAt)
        #expect(task.eventId == events[index % events.count].id)
        #expect(task.templatePlacementId == placements[index % placements.count].id)
        #expect(task.supersededAt == nil)
    }
    for placement in placements {
        #expect(placement.dayKey == sharedKey)
        #expect(placement.supersededAt == nil)
    }
    #expect(review.dayKey == sharedKey)
    #expect(review.supersededAt == nil)
    for block in blocks {
        #expect(block.dayKey == sharedKey)
        #expect(block.reviewId == review.id)
        #expect(block.supersededAt == nil)
    }

    try context.save()
    let persistedContext = ModelContext(container)
    let persistedTasks = try persistedContext.fetch(FetchDescriptor<Task>())
    #expect(persistedTasks.count == tasks.count)
    for task in persistedTasks {
        #expect(task.plannedAt == sharedDay)
        #expect(task.completedAt == expectedCompletionTimes[task.id])
        #expect(task.archivedAt == expectedArchiveTimes[task.id])
    }
    let second = try DataIntegrityService.reconcile(
        context: context, saveChanges: false, backfillLegacyTaskActivity: false
    )
    #expect(second == .noChanges)
    #expect(!context.hasChanges)
}

@Test @MainActor
func startupDayKeyNormalizationDoesNotShareFallbackDatesForRepeatedInvalidKeys() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let invalidKey = "2026-02-30"
    let firstDay = try #require(DayKey.date(from: "2026-07-10"))
    var graphs: [(task: Task, event: CalendarEvent, placement: TemplatePlacement,
                  review: DailyReview, block: DiaryBlock, day: Date,
                  completedAt: Date, archivedAt: Date)] = []

    for index in 0..<4 {
        let day = DayKey.addingDays(index * 3, to: firstDay)
        let createdAt = day.addingTimeInterval(8 * 3_600 + 611)
        let updatedAt = day.addingTimeInterval(17 * 3_600 + 1_323)
        let event = CalendarEvent(
            title: "Invalid-key event \(index)",
            startAt: createdAt.addingTimeInterval(3_600),
            endAt: updatedAt.addingTimeInterval(-3_600),
            createdAt: createdAt, updatedAt: updatedAt
        )
        event.startDayKey = invalidKey
        event.endDayKey = invalidKey
        let placement = TemplatePlacement(
            sourceTemplateId: nil, templateName: "Invalid-key placement \(index)",
            dayKey: invalidKey, createdAt: createdAt, updatedAt: updatedAt
        )
        let review = DailyReview(
            dayKey: invalidKey, content: "Distinct review fallback \(index)",
            createdAt: createdAt, updatedAt: updatedAt
        )
        let block = DiaryBlock(
            reviewId: review.id, dayKey: invalidKey, type: .text,
            text: "Distinct block fallback \(index)", order: 100,
            createdAt: createdAt, updatedAt: updatedAt
        )
        let task = Task(
            title: "Invalid-key task \(index)", status: .done,
            plannedAt: createdAt.addingTimeInterval(7_200), order: 100,
            eventId: event.id, templatePlacementId: placement.id,
            createdAt: createdAt, updatedAt: updatedAt
        )
        task.plannedDayKey = invalidKey
        task.completedDayKey = invalidKey
        task.archivedDayKey = invalidKey
        let completedAt = index.isMultiple(of: 2)
            ? updatedAt : day.addingTimeInterval(12 * 3_600 + 421)
        let archivedAt = index == 3 ? completedAt.addingTimeInterval(1_801) : completedAt
        if !index.isMultiple(of: 2) { task.completedAt = completedAt }
        if index == 1 { task.archivedAt = completedAt.addingTimeInterval(-1_800) }
        if index == 3 { task.archivedAt = archivedAt }
        context.insert(event)
        context.insert(placement)
        context.insert(review)
        context.insert(block)
        context.insert(task)
        graphs.append((task, event, placement, review, block, day, completedAt, archivedAt))
    }
    try context.save()

    // Corrupt nonfinite Date values only after saving the valid fixture. The
    // service must repair them before any subsequent save touches the store.
    for (index, graph) in graphs.enumerated() {
        if !index.isMultiple(of: 2) {
            graph.task.plannedAt = Date(timeIntervalSince1970: .nan)
            graph.event.startAt = Date(timeIntervalSince1970: .infinity)
            graph.event.endAt = Date(timeIntervalSince1970: -.infinity)
        }
        if index == 2 {
            graph.task.completedAt = Date(timeIntervalSince1970: .nan)
            graph.task.archivedAt = Date(timeIntervalSince1970: .infinity)
        }
    }

    let first = try DataIntegrityService.reconcile(
        context: context, saveChanges: false, backfillLegacyTaskActivity: false
    )
    #expect(first.normalizedFields > 0)
    #expect(first.mergedRecords == 0)
    #expect(first.supersededRecords == 0)
    #expect(first.rewiredReferences == 0)
    var repairedKeys: Set<String> = []
    for graph in graphs {
        let expectedKey = DayKey.key(for: graph.day)
        repairedKeys.insert(expectedKey)
        #expect(graph.task.plannedDayKey == expectedKey)
        #expect(graph.task.plannedAt == graph.day)
        #expect(graph.task.completedAt == graph.completedAt)
        #expect(graph.task.completedDayKey == expectedKey)
        #expect(graph.task.archivedAt == graph.archivedAt)
        #expect(graph.task.archivedDayKey == expectedKey)
        #expect(graph.event.startAt == graph.day)
        #expect(graph.event.endAt == graph.day)
        #expect(graph.event.startDayKey == expectedKey)
        #expect(graph.event.endDayKey == expectedKey)
        #expect(graph.placement.dayKey == expectedKey)
        #expect(graph.review.dayKey == expectedKey)
        #expect(graph.block.dayKey == expectedKey)
        #expect(graph.block.reviewId == graph.review.id)
        #expect(graph.task.eventId == graph.event.id)
        #expect(graph.task.templatePlacementId == graph.placement.id)
        #expect(graph.task.supersededAt == nil)
        #expect(graph.review.supersededAt == nil)
        #expect(graph.block.supersededAt == nil)
    }
    #expect(repairedKeys.count == graphs.count)

    try context.save()
    let second = try DataIntegrityService.reconcile(
        context: context, saveChanges: false, backfillLegacyTaskActivity: false
    )
    #expect(second == .noChanges)
    #expect(!context.hasChanges)
}
