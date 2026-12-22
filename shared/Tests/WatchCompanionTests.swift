import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

private func companionTestDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("WatchCompanionTests-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test @MainActor
func watchCompanionCommittedBatchRefreshesOpenBoardOnceWithoutSavingDrafts() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let service = try WatchCompanionService(journalURL: directory.appendingPathComponent("phone.json"))
    let container = try PlanBaseContainerFactory.makeInMemory()
    let screen = ModelContext(container)
    screen.autosaveEnabled = false
    let board = PersistenceViewRevision(context: screen, domains: .tasks)
    let memos = PersistenceViewRevision(context: screen, domains: .memos)
    screen.insert(Memo(content: "미저장 초안"))
    let now = Date()
    let day = DayKey.key(for: now)
    var watch = WatchCompanionState()
    watch.snapshot = try service.snapshot(in: ModelContext(container), now: now)
    let ids = [UUID(), UUID()]
    for id in ids {
        try watch.enqueue(.addTask(id: id, title: "워치에서 추가", dayKey: day), now: now)
    }
    let request = WatchCompanionRequest(commands: watch.pending)
    let response = try service.respond(to: request, in: ModelContext(container), notifying: screen, now: now)
    #expect(response.receipts.map(\.accepted) == [true, true])
    #expect(board.value == 1)
    #expect(memos.value == 0)
    let visible = try screen.fetch(BoundedQueryService.boardTasksDescriptor(selectedDayKey: day))
    #expect(Set(visible.map(\.id)) == Set(ids))
    #expect(screen.hasChanges)
    #expect(try ModelContext(container).fetchCount(FetchDescriptor<Memo>()) == 0)
    _ = try service.respond(to: request, in: ModelContext(container), notifying: screen, now: now)
    _ = try service.respond(to: WatchCompanionRequest(commands: []), in: ModelContext(container),
                            notifying: screen, now: now)
    #expect(board.value == 1)
    #expect(screen.hasChanges)
}

@Test @MainActor
func watchCompanionOfflineCompletionReplaysAcrossRestartAndKeepsReminderHistory() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let journal = directory.appendingPathComponent("journal.json")
    let outbox = directory.appendingPathComponent("watch.json")
    let store = directory.appendingPathComponent("local.store")
    let container = try PlanBaseContainerFactory.makePersistent(storeURL: store, mode: .local)
    let screen = container.mainContext
    let now = DayKey.startOfDay(for: Date()).addingTimeInterval(36_000)
    let reminder = now.addingTimeInterval(3_600)
    let id = UUID()
    let task = EasyTaskCore.Task(id: id, title: "재연결", plannedAt: now, order: 0,
                                 reminderAt: reminder, createdAt: now, updatedAt: now)
    screen.insert(task)
    screen.insert(TaskChecklistItem(taskId: id, title: "보존", order: 100))
    try screen.save()
    let before = try screen.fetch(BoundedQueryService.activeReminderTasksDescriptor())
    #expect(TaskReminderRules.desiredSnapshots(from: before, now: now).count == 1)
    let service = try WatchCompanionService(journalURL: journal)
    let original = try service.snapshot(in: ModelContext(container), now: now)
    let row = try #require(original.tasks.first)
    var watch = WatchCompanionState()
    try watch.receive(WatchCompanionResponse(snapshot: original))
    try watch.enqueue(.setStatus(taskID: row.id, expectedStatus: row.status, expectedUpdatedAt: row.updatedAt,
        status: "done", completionDayKey: original.dayKey, confirmedReminderAt: row.reminderAt),
        now: now.addingTimeInterval(5))
    try WatchCompanionStateStore.write(watch, to: outbox)

    // The phone committed the first message, but the reply was lost.
    let message = try WatchCompanionProtocol.encode(WatchCompanionRequest(commands: watch.pending))
    let request = try WatchCompanionProtocol.decode(WatchCompanionRequest.self, from: message)
    let first = try service.respond(to: request, in: ModelContext(container), now: now.addingTimeInterval(6))
    #expect(first.receipts.map(\.accepted) == [true])
    #expect(task.status == "done")
    let after = try screen.fetch(BoundedQueryService.activeReminderTasksDescriptor())
    #expect(TaskReminderRules.desiredSnapshots(from: after, now: now).isEmpty)
    var resumed = try WatchCompanionStateStore.read(from: outbox)
    #expect(resumed.pending.count == 1)
    #expect(resumed.projectedTasks.map(\.status) == ["done"])

    let restarted = try WatchCompanionService(journalURL: journal)
    let reopened = try PlanBaseContainerFactory.makePersistent(storeURL: store, mode: .local)
    let response = try restarted.respond(to: WatchCompanionRequest(commands: resumed.pending),
        in: ModelContext(reopened), now: now.addingTimeInterval(8))
    let payload = try WatchCompanionProtocol.encode(response)
    try resumed.receive(WatchCompanionProtocol.decode(WatchCompanionResponse.self, from: payload))
    try resumed.receive(first)
    try resumed.receive(WatchCompanionResponse(snapshot: original))
    try WatchCompanionStateStore.write(resumed, to: outbox)
    let restored = try WatchCompanionStateStore.read(from: outbox)
    #expect(restored.pending.isEmpty && restored.failed.isEmpty)
    #expect(restored.snapshot?.revision == response.snapshot.revision)
    #expect(restored.projectedTasks.map(\.status) == ["done"])
    let reader = ModelContext(reopened)
    let rows = try reader.fetch(FetchDescriptor<EasyTaskCore.Task>())
    #expect(rows.map(\.id) == [id])
    #expect(rows.first?.reminderAt == reminder)
    #expect(try reader.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 1)
    #expect(try reader.fetch(FetchDescriptor<TaskChecklistItem>()).map(\.taskId) == [id])
}

@Test func watchCompanionOutboxSurvivesRestartAndOldSnapshot() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("state.json")
    let now = Date(), phoneID = UUID(), taskID = UUID()
    var state = WatchCompanionState()
    state.snapshot = WatchCompanionSnapshot(phoneID: phoneID, revision: 2, generatedAt: now,
        dayKey: DayKey.key(for: now), tasks: [])
    try state.enqueue(.addTask(id: taskID, title: "오프라인 작업", dayKey: DayKey.key(for: now)), now: now)
    try WatchCompanionStateStore.write(state, to: url)
    var restored = try WatchCompanionStateStore.read(from: url)
    #expect(restored.pending == state.pending)
    #expect(restored.projectedTasks.map(\.id) == [taskID])
    let old = WatchCompanionSnapshot(phoneID: phoneID, revision: 1, generatedAt: now.addingTimeInterval(-1), dayKey: DayKey.key(for: now), tasks: [])
    try restored.receive(WatchCompanionResponse(snapshot: old))
    #expect(restored.snapshot?.revision == 2)
    #expect(restored.pending.count == 1)
}

@Test func watchCompanionAcknowledgementDoesNotDuplicateOptimisticTask() throws {
    let now = Date(), phoneID = UUID(), id = UUID()
    var state = WatchCompanionState()
    let snapshot = WatchCompanionSnapshot(phoneID: phoneID, revision: 1, generatedAt: now,
        dayKey: DayKey.key(for: now), tasks: [])
    state.snapshot = snapshot
    try state.enqueue(.addTask(id: id, title: "한 번만", dayKey: snapshot.dayKey), now: now)
    let commandID = try #require(state.pending.first?.id)
    var next = snapshot
    next.revision = 2
    next.tasks = [WatchCompanionTask(id: id, title: "한 번만", status: "todo", updatedAt: now, plannedDayKey: snapshot.dayKey)]
    try state.receive(WatchCompanionResponse(snapshot: next))
    #expect(state.projectedTasks.count == 1)
    #expect(state.pending.count == 1)
    try state.receive(WatchCompanionResponse(snapshot: next, receipts: [WatchCompanionReceipt(commandID: commandID, accepted: true)]))
    #expect(state.pending.isEmpty)
    #expect(state.projectedTasks.count == 1)
}

@Test func watchCompanionTimerAndTerminalRecordAreSavedTogether() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let now = Date(), id = UUID()
    var state = WatchCompanionState()
    state.snapshot = WatchCompanionSnapshot(phoneID: UUID(), revision: 1, generatedAt: now,
        dayKey: DayKey.key(for: now), tasks: [])
    state.activeFocus = FocusTimerRules.startFocus(taskID: id, taskTitle: "집중", focusSeconds: 300, now: now)
    #expect(try state.finishFocus(outcome: .completed, now: now.addingTimeInterval(320)))
    #expect(try !state.finishFocus(outcome: .completed, now: now.addingTimeInterval(330)))
    let url = directory.appendingPathComponent("state.json")
    try WatchCompanionStateStore.write(state, to: url)
    let restored = try WatchCompanionStateStore.read(from: url)
    #expect(restored.activeFocus == nil)
    #expect(restored.pending.count == 1)
    guard case let .recordFocus(record) = try #require(restored.pending.first?.action) else {
        Issue.record("Missing focus record"); return
    }
    #expect(record.focusedSeconds == 300)
    #expect(record.endedAt == now.addingTimeInterval(300))
}

@Test @MainActor func watchCompanionDuplicateCreationAndCompletionAreIdempotent() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let url = directory.appendingPathComponent("journal.json")
    let service = try WatchCompanionService(journalURL: url)
    let now = Date(), id = UUID()
    let initial = try service.snapshot(in: context, now: now)
    let add = WatchCompanionCommand(phoneID: initial.phoneID, createdAt: now,
        action: .addTask(id: id, title: "Watch 추가", dayKey: initial.dayKey))
    _ = try service.respond(to: WatchCompanionRequest(commands: [add, add]), in: context, now: now)
    #expect(try context.fetchCount(FetchDescriptor<EasyTaskCore.Task>()) == 1)
    let task = try #require(context.fetch(FetchDescriptor<EasyTaskCore.Task>()).first)
    let complete = WatchCompanionCommand(phoneID: initial.phoneID, createdAt: now.addingTimeInterval(1),
        action: .setStatus(taskID: id, expectedStatus: "todo", expectedUpdatedAt: task.updatedAt,
            status: "done", completionDayKey: initial.dayKey, confirmedReminderAt: nil))
    _ = try service.respond(to: WatchCompanionRequest(commands: [complete]), in: context, now: now.addingTimeInterval(1))
    let restarted = try WatchCompanionService(journalURL: url)
    _ = try restarted.respond(to: WatchCompanionRequest(commands: [add, complete]), in: context, now: now.addingTimeInterval(2))
    #expect(task.status == "done")
    #expect(try context.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 1)
    #expect(try context.fetchCount(FetchDescriptor<EasyTaskCore.Task>()) == 1)
}

@Test @MainActor func watchCompanionRejectsStaleStatusAndChangedReminder() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let service = try WatchCompanionService(journalURL: directory.appendingPathComponent("journal.json"))
    let now = Date()
    let task = EasyTaskCore.Task(title: "수정된 작업", plannedAt: now, order: 0, createdAt: now, updatedAt: now)
    context.insert(task); try context.save()
    let snapshot = try service.snapshot(in: context, now: now)
    task.title = "iPhone에서 수정"; task.updatedAt = now.addingTimeInterval(1); try context.save()
    let stale = WatchCompanionCommand(phoneID: snapshot.phoneID, createdAt: now.addingTimeInterval(2),
        action: .setStatus(taskID: task.id, expectedStatus: "todo", expectedUpdatedAt: now,
            status: "done", completionDayKey: snapshot.dayKey, confirmedReminderAt: nil))
    let result = try service.respond(to: WatchCompanionRequest(commands: [stale]), in: context, now: now.addingTimeInterval(2))
    #expect(result.receipts.first?.accepted == false)
    #expect(task.status == "todo")
    task.reminderAt = now.addingTimeInterval(3600); try context.save()
    let unconfirmed = WatchCompanionCommand(phoneID: snapshot.phoneID, createdAt: now.addingTimeInterval(3),
        action: .setStatus(taskID: task.id, expectedStatus: "todo", expectedUpdatedAt: task.updatedAt,
            status: "done", completionDayKey: snapshot.dayKey, confirmedReminderAt: nil))
    let rejected = try service.respond(to: WatchCompanionRequest(commands: [unconfirmed]), in: context, now: now.addingTimeInterval(3))
    #expect(rejected.receipts.first?.accepted == false)
    #expect(task.status == "todo")
}

@Test @MainActor func watchCompanionInterruptedCommandDoesNotRecreateDeletedTask() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("journal.json")
    let container = try PlanBaseContainerFactory.makeInMemory()
    let now = Date(), phoneID = UUID(), commandID = UUID()
    // Simulate interruption after marking a command prepared: its commit outcome is unknown.
    let json: [String: Any] = ["version": 1, "phoneID": phoneID.uuidString, "revision": 1,
                             "prepared": [commandID.uuidString], "receipts": []]
    try JSONSerialization.data(withJSONObject: json).write(to: url)
    let service = try WatchCompanionService(journalURL: url)
    let command = WatchCompanionCommand(id: commandID, phoneID: phoneID, createdAt: now,
        action: .addTask(id: UUID(), title: "복구 확인", dayKey: DayKey.key(for: now)))
    let response = try service.respond(to: WatchCompanionRequest(commands: [command]), in: container.mainContext, now: now)
    #expect(response.receipts.first?.accepted == false)
    #expect(try container.mainContext.fetchCount(FetchDescriptor<EasyTaskCore.Task>()) == 0)
}

@Test func watchCompanionRejectsFutureProtocolWithoutDroppingQueue() throws {
    let now = Date()
    var state = WatchCompanionState()
    state.snapshot = WatchCompanionSnapshot(phoneID: UUID(), revision: 1, generatedAt: now,
        dayKey: DayKey.key(for: now), tasks: [])
    try state.enqueue(.addTask(id: UUID(), title: "보존", dayKey: DayKey.key(for: now)))
    var response = WatchCompanionResponse(snapshot: try #require(state.snapshot))
    response.version = 999
    #expect(throws: WatchCompanionError.self) { try state.receive(response) }
    #expect(state.pending.count == 1)
}

@Test @MainActor func watchCompanionOrderedTransitionsPreserveCompletionDayAndFocusRecord() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let service = try WatchCompanionService(journalURL: directory.appendingPathComponent("journal.json"))
    let start = DayKey.startOfDay(for: Date()).addingTimeInterval(-600)
    var state = WatchCompanionState()
    state.snapshot = try service.snapshot(in: context, now: start)
    let id = UUID(), dayKey = DayKey.key(for: start)
    try state.enqueue(.addTask(id: id, title: "연결 전 작업", dayKey: dayKey), now: start)
    let todo = try #require(state.projectedTasks.first)
    try state.enqueue(.setStatus(taskID: id, expectedStatus: todo.status, expectedUpdatedAt: todo.updatedAt,
        status: "doing", completionDayKey: dayKey, confirmedReminderAt: nil), now: start.addingTimeInterval(1))
    state.activeFocus = FocusTimerRules.startFocus(taskID: id, taskTitle: todo.title, focusSeconds: 300, now: start.addingTimeInterval(1))
    try state.finishFocus(outcome: .completed, now: start.addingTimeInterval(301))
    let doing = try #require(state.projectedTasks.first)
    try state.enqueue(.setStatus(taskID: id, expectedStatus: doing.status, expectedUpdatedAt: doing.updatedAt,
        status: "done", completionDayKey: dayKey, confirmedReminderAt: nil), now: start.addingTimeInterval(302))
    let request = WatchCompanionRequest(commands: state.pending)
    let response = try service.respond(to: request, in: context, now: start.addingTimeInterval(1000))
    #expect(response.receipts.allSatisfy { $0.accepted })
    _ = try service.respond(to: request, in: context, now: start.addingTimeInterval(1100))
    let task = try #require(context.fetch(FetchDescriptor<EasyTaskCore.Task>()).first)
    #expect(task.status == "done")
    #expect(task.completedDayKey == dayKey)
    #expect(try context.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == 1)
    #expect(try context.fetchCount(FetchDescriptor<TaskProgressEvent>()) == 2)
    let focus = try #require(context.fetch(FetchDescriptor<FocusSession>()).first)
    #expect(focus.focusedDurationSeconds == 300)
    #expect(try context.fetchCount(FetchDescriptor<FocusSession>()) == 1)
}

@Test @MainActor func watchCompanionLegacyFocusRetryVerifiesBothIDsAndDoesNotCreateEmptyRecords() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let container = try PlanBaseContainerFactory.makeInMemory()
    let db = container.mainContext
    let service = try WatchCompanionService(journalURL: directory.appendingPathComponent("journal.json"))
    let now = Date()
    let task = Task(title: "이전 기록", plannedAt: now, order: 100)
    db.insert(task)
    try db.save()
    let snapshot = try service.snapshot(in: db, now: now)
    let active = FocusTimerRules.startFocus(taskID: task.id, taskTitle: task.title, focusSeconds: 300,
                                           now: now.addingTimeInterval(-30))
    let original = try WatchCompanionFocusRecord(FocusTimerRules.terminalDraft(
        for: active, requestedOutcome: .interrupted, now: now))
    var conflict = original
    conflict.focusedSeconds -= 1
    var wrongID = original
    wrongID.id = UUID()
    var empty = original
    empty.id = UUID()
    empty.instanceID = UUID()
    empty.focusedSeconds = 0
    let records = [original, original, conflict, wrongID, empty]
    let commands = records.map { WatchCompanionCommand(phoneID: snapshot.phoneID, createdAt: now,
                                                        action: .recordFocus($0)) }
    let response = try service.respond(to: .init(commands: commands), in: db, now: now)
    #expect(response.receipts.map(\.accepted) == [true, true, false, false, true])
    let saved = try db.fetch(FetchDescriptor<FocusSession>())
    #expect(saved.count == 1 && saved.first?.focusedDurationSeconds == 30)
}

@Test func watchCompanionRejectedChangesRemainAvailableForUserReview() throws {
    let now = Date()
    var state = WatchCompanionState()
    state.snapshot = WatchCompanionSnapshot(phoneID: UUID(), revision: 1, generatedAt: now,
        dayKey: DayKey.key(for: now), tasks: [])
    try state.enqueue(.addTask(id: UUID(), title: "제목 보존", dayKey: DayKey.key(for: now)))
    let command = try #require(state.pending.first)
    let response = WatchCompanionResponse(snapshot: try #require(state.snapshot), receipts: [
        WatchCompanionReceipt(commandID: command.id, accepted: false, message: "다시 확인")])
    try state.receive(response)
    #expect(state.pending.isEmpty)
    #expect(state.failed == [command])
    #expect(state.lastFailure == "다시 확인")
}

@Test @MainActor func watchCompanionCapsTransferredRowsWithoutUndercountingToday() throws {
    let directory = try companionTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let now = Date()
    for index in 0..<110 {
        context.insert(EasyTaskCore.Task(title: String(repeating: "긴 제목 ", count: 100),
            plannedAt: now, order: Double(index)))
    }
    try context.save()
    let service = try WatchCompanionService(journalURL: directory.appendingPathComponent("journal.json"))
    let response = try service.respond(to: WatchCompanionRequest(), in: context, now: now)
    #expect(response.snapshot.tasks.count <= 100)
    #expect(response.snapshot.hasMoreTasks)
    #expect(response.snapshot.todoCount == 110)
    #expect(try WatchCompanionProtocol.encode(response).count <= WatchCompanionProtocol.maximumPayloadBytes)
}

@Test @MainActor
func watchCompanionBookmarkRequiresCapabilityAndReplaysReceiptOnce() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let container = try PlanBaseContainerFactory.makeInMemory()
    let db = container.mainContext
    let card = Task(title: "Watch 저장", plannedAt: Date(), order: 100)
    db.insert(card)
    try db.save()
    let journal = folder.appendingPathComponent("watch.json")
    let service = try WatchCompanionService(journalURL: journal)
    var watch = WatchCompanionState()
    let snapshot = try service.snapshot(in: db)
    watch.snapshot = snapshot
    let expected = try #require(snapshot.tasks.first?.bookmark)
    #expect(expected.state == .unsaved)
    let command = WatchCompanionAction.setSaved(taskID: card.id, desired: true, expected: expected)
    watch.snapshot?.supportsBookmarks = nil
    #expect(throws: WatchCompanionError.self) { try watch.enqueue(command) }
    watch.snapshot = snapshot
    try watch.enqueue(command)
    #expect(watch.awaitingBookmark(for: card.id))
    #expect(throws: WatchCompanionError.self) { try watch.enqueue(command) }
    watch.snapshot?.supportsBookmarks = nil
    #expect(watch.transferableCommands.isEmpty && watch.pending.count == 1)
    watch.snapshot = snapshot
    let envelope = try WatchCompanionProtocol.encode(WatchCompanionRequest(commands: watch.transferableCommands))
    let request = try WatchCompanionProtocol.decode(WatchCompanionRequest.self, from: envelope)
    let response = try service.respond(to: request, in: ModelContext(container), notifying: db)
    try watch.receive(response)
    #expect(!watch.awaitingBookmark(for: card.id))
    let state = try #require(watch.snapshot?.tasks.first?.bookmark)
    #expect(state.isSaved)
    let service2 = try WatchCompanionService(journalURL: journal)
    let replay = try service2.respond(to: request, in: db)
    #expect(response.receipts == replay.receipts)
    #expect(try SavedTaskLibraryService.load(in: db).count == 1)
    try watch.enqueue(.setSaved(taskID: card.id, desired: false, expected: state))
    let result = try service2.respond(to: WatchCompanionRequest(commands: watch.transferableCommands), in: db)
    try watch.receive(result)
    #expect(watch.snapshot?.tasks.first?.bookmark?.state == .hidden)
    #expect(try SavedTaskLibraryService.load(in: db).isEmpty)
    let deletedID = try #require(state.sourceID)
    try SavedTaskLibraryService.delete(id: deletedID, in: db)
    watch.snapshot = try service2.snapshot(in: db)
    let deleted = try #require(watch.snapshot?.tasks.first?.bookmark)
    #expect(deleted.state == .removed)
    try watch.enqueue(.setSaved(taskID: card.id, desired: true, expected: deleted))
    let replacement = WatchCompanionRequest(commands: watch.transferableCommands)
    try watch.receive(service2.respond(to: replacement, in: db))
    let final = try #require(watch.snapshot?.tasks.first?.bookmark)
    #expect(final.isSaved && final.sourceID == SavedTaskMetadata.sourceID(for: card.id, replacing: deletedID))
    let reloaded = try WatchCompanionService(journalURL: journal)
    let again = try reloaded.respond(to: replacement, in: db)
    #expect(again.snapshot.tasks.first?.bookmark == final)
    #expect(try SavedTaskLibraryService.load(in: db).count == 1)
    #expect(try db.fetchCount(FetchDescriptor<Task>()) == 1)
}

@Test
func watchCompanionRetirementRetriesFullOutboxWithoutCountingWait() throws {
    var watch = WatchCompanionState()
    let now = Date()
    let id = UUID()
    watch.snapshot = WatchCompanionSnapshot(phoneID: UUID(), revision: 1, generatedAt: now, dayKey: DayKey.today, tasks: [])
    watch.activeFocus = FocusTimerRules.startFocus(taskID: id, taskTitle: "기록", now: now)
    try watch.finishFocus(outcome: .interrupted, now: now)
    #expect(watch.pending.isEmpty && watch.completedFocus == nil)
    for _ in 1...500 { try watch.enqueue(.addTask(id: UUID(), title: "1", dayKey: DayKey.today)) }
    watch.activeFocus = FocusTimerRules.startFocus(taskID: id, taskTitle: "기록", now: now)
    #expect(throws: WatchCompanionError.self) {
        _ = try watch.finishFocus(outcome: .interrupted, now: now.addingTimeInterval(12))
    }
    #expect(watch.activeFocus != nil && watch.retirementDraft?.focusedDurationSeconds == 12)
    watch = try JSONDecoder().decode(WatchCompanionState.self, from: JSONEncoder().encode(watch))
    watch.pending.removeFirst()
    try watch.finishFocus(outcome: .interrupted, now: now.addingTimeInterval(2400))
    #expect(watch.activeFocus == nil && watch.retirementDraft == nil)
    guard case let .recordFocus(record) = watch.pending.last?.action else { Issue.record("종료 기록 없음"); return }
    #expect(record.focusedSeconds == 12)
}

@Test
func watchCompanionBookmarkWaitsBySourceAndResumesAfterOlderPhone() throws {
    var watch = WatchCompanionState()
    let now = Date()
    let saved = SavedTaskBookmark(.saved, sourceID: UUID(), version: now, itemID: UUID())
    let cards = ["어제", "오늘"].map {
        WatchCompanionTask(id: UUID(), title: $0, status: "todo", updatedAt: now,
                           plannedDayKey: DayKey.today, bookmark: saved)
    }
    var phone = WatchCompanionSnapshot(phoneID: UUID(), revision: 1, generatedAt: now, dayKey: DayKey.today, tasks: cards)
    phone.supportsBookmarks = true
    watch.snapshot = phone
    try watch.enqueue(.setSaved(taskID: cards[0].id, desired: false, expected: saved))
    #expect(watch.awaitingBookmark(for: cards[1].id))
    #expect(throws: WatchCompanionError.self) {
        try watch.enqueue(.setSaved(taskID: cards[1].id, desired: false, expected: saved))
    }
    phone.supportsBookmarks = nil
    phone.revision += 1
    try watch.receive(WatchCompanionResponse(snapshot: phone))
    try watch.enqueue(.addTask(id: UUID(), title: "유지", dayKey: DayKey.today))
    #expect(watch.pending.count == 2 && watch.transferableCommands.count == 1)
    phone.supportsBookmarks = true
    phone.revision += 1
    try watch.receive(WatchCompanionResponse(snapshot: phone))
    #expect(watch.transferableCommands == watch.pending)
    let first = try #require(watch.pending.first)
    phone.phoneID = UUID()
    phone.generatedAt = now.addingTimeInterval(5)
    try watch.receive(WatchCompanionResponse(snapshot: phone))
    #expect(watch.failed == [first])
    #expect(watch.pending.count == 1 && watch.lastFailure != nil)
    #expect(!watch.awaitingBookmark(for: cards[0].id))
}
