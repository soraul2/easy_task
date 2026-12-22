import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Test
func focusEstimateSuggestionHandlesBoundsWithoutOverflow() {
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: nil) == 25)
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: 0) == 25)
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: -10) == 25)
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: 3) == 5)
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: 45) == 45)
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: 180) == 120)
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: Int.max) == 120)
}

@Test @MainActor
func legacyFocusRetainsItsPlannedDurationWhenTaskEstimateChanges() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let task = Task(title: "예상 시간 반영", plannedAt: now, order: 100, estimatedMinutes: 90)
    context.insert(task)
    try context.save()
    let first = FocusTimerRules.startFocus(taskID: task.id, taskTitle: task.title, focusSeconds: 45 * 60, now: now)
    try FocusActiveSessionStore.write(first, directoryURL: directory)
    try FocusSessionService.retireLegacy(in: context, now: now.addingTimeInterval(60), directoryURL: directory)
    let session = try #require(context.fetch(FetchDescriptor<FocusSession>()).first)
    #expect(session.plannedDurationSeconds == 45 * 60 && session.focusedDurationSeconds == 60)
    #expect(task.estimatedMinutes == 90 && task.status == "todo")
}
