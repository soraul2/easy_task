import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

// The six arrival windows share the app's main actor. Give each its own
// observation interval, including when other suites are run in parallel.
@Suite(.serialized)
@MainActor
struct DeferredRelationshipTests {
    enum Arrival: String, CaseIterable {
        case close, spaced, deferred, parentsFirst, repeated, restarted
    }

    private let taskID = UUID(), reviewID = UUID(), memoID = UUID(), eventID = UUID(), linkedTaskID = UUID()
    private let day = Calendar.current.startOfDay(for: Date())
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private let event = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)

    private func store(_ name: String) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let container = try PlanBaseContainerFactory.makePersistent(
            storeURL: root.appendingPathComponent(name + ".store"), mode: .local
        )
        container.mainContext.autosaveEnabled = false
        return container
    }

    private func children(_ container: ModelContainer) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let meta = try DiaryAttachmentService.inspect(png)
        context.insert(TaskChecklistItem(taskId: taskID, title: "check", order: 100))
        context.insert(MemoChecklistItem(memoId: memoID, title: "draft", order: 100))
        context.insert(DiaryAttachment(
            reviewId: reviewID, order: 100, originalFileName: "fixture.png", mimeType: meta.mediaType.rawValue,
            byteCount: meta.byteCount, sha256: meta.sha256, data: png
        ))
        context.insert(EasyTaskCore.Task(
            id: linkedTaskID, title: "linked", plannedAt: day, order: 200, eventId: eventID
        ))
        try context.save()
    }

    private func parents(_ container: ModelContainer) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        context.insert(EasyTaskCore.Task(id: taskID, title: "with checklist", plannedAt: day, order: 100))
        context.insert(Memo(id: memoID, content: "memo", preferredMode: .checklist))
        context.insert(DailyReview(id: reviewID, dayKey: DayKey.key(for: day), content: "review"))
        context.insert(CalendarEvent(id: eventID, title: "day", startAt: day, endAt: day))
        try context.save()
    }

    private func check(_ container: ModelContainer) throws {
        let reader = ModelContext(container)
        reader.autosaveEnabled = false
        let photos = try reader.fetch(FetchDescriptor<DiaryAttachment>())
        let task = try #require(reader.fetch(FetchDescriptor<EasyTaskCore.Task>()).first { $0.id == linkedTaskID })
        let items = try TaskChecklistService.drafts(from: TaskChecklistService.items(for: taskID, in: reader))
        let memoItems = try MemoChecklistService.drafts(for: memoID, in: reader)
        let active = DiaryAttachmentService.activeAttachments(for: reviewID, in: photos)
        #expect([items.count, memoItems.count, active.count] == [Int](repeating: 1, count: 3))
        #expect(task.eventId == eventID)
        #expect(try active.first?.sha256 == DiaryAttachmentService.inspect(png).sha256)
        #expect(active.first?.data == png)
    }

    private func roundTrip(_ container: ModelContainer) throws {
        try check(container)
        let contents = try BackupPackageCodec.makeContents(context: ModelContext(container))
        let file = root.appendingPathComponent("test.easytaskbackup")
        try BackupPackageCodec.write(contents, to: file)
        let parsed = try BackupPackageCodec.read(from: file)
        let restored = try store("restored")
        for _ in 0..<2 {
            _ = try BackupPackageCodec.restoreMerging(parsed, into: restored.mainContext)
            try check(restored)
        }
    }

    @Test func pendingExportAndMergeNeverRetireLiveRows() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("pending")
        let other = try store("other")
        other.mainContext.insert(Memo(content: "unrelated"))
        try other.mainContext.save()
        let package = try BackupPackageCodec.makeContents(context: other.mainContext)
        try children(container)
        #expect(throws: BackupPackageError.pendingReferences) { try BackupPackageCodec.makeContents(context: container.mainContext) }
        #expect(throws: BackupPackageError.pendingReferences) { try BackupCodec.makePayload(context: container.mainContext) }
        #expect(!container.mainContext.hasChanges)
        try check(container)
        let draft = Memo(content: "uncommitted")
        container.mainContext.insert(draft)
        #expect(throws: BackupPackageError.pendingReferences) {
            try BackupPackageCodec.makeContents(context: container.mainContext)
        }
        #expect(container.mainContext.hasChanges && draft.content == "uncommitted")
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Memo>()) == 0)
        container.mainContext.rollback()
        _ = try BackupPackageCodec.restoreLegacyJSONMerging(package.records.payload, into: container.mainContext)
        try check(container)
        _ = try BackupPackageCodec.restoreMerging(package, into: container.mainContext)
        try parents(container)
        try CloudKitSyncService.reconcileIfNeeded(after: event, context: container.mainContext)
        try roundTrip(container)
    }

    @Test func repeatedCopiesOfAllChildrenConvergeOnlyOnce() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("repeated-copies")
        try children(container)
        let writer = ModelContext(container)
        let item = try #require(writer.fetch(FetchDescriptor<TaskChecklistItem>()).first)
        let memo = try #require(writer.fetch(FetchDescriptor<MemoChecklistItem>()).first)
        let photo = try #require(writer.fetch(FetchDescriptor<DiaryAttachment>()).first)
        writer.insert(TaskChecklistItem(id: item.id, taskId: item.taskId, title: item.title, order: item.order))
        writer.insert(MemoChecklistItem(id: memo.id, memoId: memo.memoId, title: memo.title, order: memo.order))
        writer.insert(DiaryAttachment(id: photo.id, reviewId: photo.reviewId, order: photo.order,
                                       mimeType: photo.mimeType, byteCount: photo.byteCount,
                                       sha256: photo.sha256, data: photo.data))
        try writer.save()
        try CloudKitSyncService.reconcileIfNeeded(after: event, context: container.mainContext)
        try parents(container)
        for _ in 0..<2 { try CloudKitSyncService.reconcileIfNeeded(after: event, context: container.mainContext) }
        let exclusions = try await RelatedDataRecovery.inspect(in: container)
        #expect(exclusions.count == 3 && exclusions.allSatisfy { $0.exclusion == .duplicate })
        try roundTrip(container)
    }

    @Test func editingVisibleMemoItemsKeepsUnselectedRecoveryRows() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("editing")
        try parents(container)
        let context = container.mainContext
        let stamp = Date(timeIntervalSince1970: 100)
        let hidden = MemoChecklistItem(memoId: memoID, title: "hidden", order: 100,
                                       updatedAt: stamp, supersededAt: stamp)
        context.insert(hidden)
        try context.save()
        try MemoChecklistService.replace(for: memoID, with: [.init(title: "new", order: 100)], in: context, now: Date())
        try context.save()
        let remaining = try await RelatedDataRecovery.inspect(in: container)
        #expect(remaining.count == 1 && remaining.first?.instanceID == hidden.instanceID)
        #expect(try MemoChecklistService.drafts(for: memoID, in: context).count == 1)
    }

    @Test func explicitDeletesAndDuplicateImportsStayDeleted() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("deletes")
        try parents(container)
        try children(container)
        let context = container.mainContext
        let first = try #require(context.fetch(FetchDescriptor<TaskChecklistItem>()).first)
        context.insert(TaskChecklistItem(id: first.id, taskId: taskID, title: "copy", order: 100))
        try context.save()
        for _ in 0..<2 { try CloudKitSyncService.reconcileIfNeeded(after: event, context: context) }
        try check(container)
        let hidden = try await RelatedDataRecovery.inspect(in: container)
        #expect(hidden.count == 1 && hidden.first?.exclusion == .duplicate)
        let task = try #require(context.fetch(FetchDescriptor<Task>()).first { $0.id == taskID })
        let memo = try #require(context.fetch(FetchDescriptor<Memo>()).first)
        let review = try #require(context.fetch(FetchDescriptor<DailyReview>()).first)
        let calendar = try #require(context.fetch(FetchDescriptor<CalendarEvent>()).first)
        try TaskRules.delete(task, from: context)
        try MemoService.delete(memo, in: context)
        _ = try DiaryAttachmentService.saveReview(
            review: review, dayKey: review.dayKey, content: review.content, attachments: [], in: context
        )
        CalendarEventRules.detachTasks(from: calendar, in: try context.fetch(FetchDescriptor<Task>()))
        context.delete(calendar)
        try context.save()
        _ = try await PlanBaseBootstrapService.prepare(container: container)
        try CloudKitSyncService.reconcileIfNeeded(after: event, context: context)
        let fresh = ModelContext(container)
        #expect(try fresh.fetchCount(FetchDescriptor<TaskChecklistItem>()) == 0)
        #expect(try fresh.fetchCount(FetchDescriptor<MemoChecklistItem>()) == 0)
        #expect(try fresh.fetchCount(FetchDescriptor<DiaryAttachment>()) == 0)
        #expect(try fresh.fetch(FetchDescriptor<Task>()).first?.eventId == nil)
        #expect(try await RelatedDataRecovery.inspect(in: container).isEmpty)
    }

    @Test func deletingLastVisibleCopyCannotTurnAnEqualTimestampDuplicateIntoARecoveryCandidate() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("delete-children")
        try parents(container)
        let context = container.mainContext
        let stamp = Date(timeIntervalSince1970: 500)
        let taskItemID = UUID(), memoItemID = UUID(), photoID = UUID()
        let metadata = try DiaryAttachmentService.inspect(png)
        for _ in 0..<2 {
            context.insert(TaskChecklistItem(id: taskItemID, taskId: taskID, title: "check", order: 100,
                                             updatedAt: stamp))
            context.insert(MemoChecklistItem(id: memoItemID, memoId: memoID, title: "draft", order: 100,
                                             updatedAt: stamp))
            context.insert(DiaryAttachment(id: photoID, reviewId: reviewID, order: 100,
                                           mimeType: metadata.mediaType.rawValue, byteCount: metadata.byteCount,
                                           sha256: metadata.sha256, data: png, updatedAt: stamp))
        }
        try context.save()
        try CloudKitSyncService.reconcileIfNeeded(after: event, context: context)
        let before = try await RelatedDataRecovery.inspect(in: container)
        #expect(before.count == 3 && before.allSatisfy { $0.exclusion == .duplicate })

        let other = TaskChecklistItem(taskId: taskID, title: "check", order: 100,
                                      updatedAt: stamp, supersededAt: stamp)
        context.insert(other)
        try context.save()
        // Keep all three parents. Only the children were deliberately removed.
        let task = try #require(context.fetch(FetchDescriptor<EasyTaskCore.Task>()).first)
        let checklist = try TaskChecklistService.items(for: taskID, in: context)
        let original = TaskEditingSnapshot(task: task).includingChecklist(checklist)
        #expect(throws: CancellationError.self) {
            try TaskEditingService.save(original: original, draft: TaskEditorDraftSnapshot(task: task),
                                        in: context, beforeSave: { throw CancellationError() })
        }
        let rolledBack = try await RelatedDataRecovery.inspect(in: container)
        #expect(rolledBack.filter { $0.exclusion == .duplicate }.count == 3)
        #expect(try TaskChecklistService.items(for: taskID, in: ModelContext(container)).count == 1)

        try TaskEditingService.save(original: original, draft: TaskEditorDraftSnapshot(task: task), in: context)
        try MemoChecklistService.replace(for: memoID, with: [], in: context, now: stamp)
        try context.save()
        let review = try #require(context.fetch(FetchDescriptor<DailyReview>()).first)
        _ = try DiaryAttachmentService.saveReview(review: review, dayKey: review.dayKey,
                                                  content: review.content, attachments: [], in: context)
        try context.save()
        try CloudKitSyncService.reconcileIfNeeded(after: event, context: context)
        _ = try await PlanBaseBootstrapService.prepare(container: container)
        let after = try await RelatedDataRecovery.inspect(in: container)
        let removed = after.filter { $0.logicalID != other.id }
        #expect(removed.filter { $0.exclusion == nil }.map(\.kind).isEmpty)
        #expect(Set(removed.map(\.instanceID)) == Set(before.map(\.instanceID)))
        #expect(removed.allSatisfy { $0.exclusion == .retired && $0.updatedAt == stamp })
        #expect(after.filter { $0.exclusion == nil }.map(\.logicalID) == [other.id])
        #expect(throws: RelatedDataRecovery.Failure.changed) {
            try RelatedDataRecovery.restore(removed, in: context)
        }
        let reader = ModelContext(container)
        let exported = try BackupPackageCodec.makeContents(context: reader)
        #expect(exported.records.attachments.isEmpty)
        #expect((exported.records.payload.taskChecklistItems ?? []).isEmpty)
        #expect((exported.records.payload.memoChecklistItems ?? []).isEmpty)
        let retainedPhoto = try #require(reader.fetch(FetchDescriptor<DiaryAttachment>()).first)
        #expect(retainedPhoto.data == png && retainedPhoto.sha256 == metadata.sha256)
    }

    @Test func readOnlyInspectionThenSelectiveRecoveryChecksForChanges() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("restore")
        try children(container)
        let context = container.mainContext
        // Simulate the exact pre-fix retirement rule. A cleared event UUID
        // cannot be inferred from an unrelated event arriving later.
        try DataIntegrityService.reconcile(context: context, scope: .closedSnapshot)
        let pending = try await RelatedDataRecovery.inspect(in: container)
        #expect(pending.count == 3 && pending.allSatisfy { $0.exclusion == .missing })
        try parents(container)
        let candidates = try await RelatedDataRecovery.inspect(in: container)
        #expect(candidates.count == 3 && candidates.allSatisfy { $0.exclusion == nil })
        #expect(!context.hasChanges)
        #expect(try TaskChecklistService.items(for: taskID, in: ModelContext(container)).isEmpty)
        let chosen = candidates.filter { $0.kind != .memo }
        try RelatedDataRecovery.restore(chosen, in: context)
        #expect(throws: RelatedDataRecovery.Failure.changed) {
            try RelatedDataRecovery.restore(chosen, in: context)
        }
        let second = try await RelatedDataRecovery.inspect(in: container)
        #expect(second.count == 1 && second.first?.kind == .memo)
        let writer = ModelContext(container)
        let memoItem = try #require(writer.fetch(FetchDescriptor<MemoChecklistItem>()).first)
        memoItem.title = "edited elsewhere"
        try writer.save()
        #expect(throws: RelatedDataRecovery.Failure.changed) {
            try RelatedDataRecovery.restore(second, in: context)
        }
        let fresh = ModelContext(container)
        #expect(try MemoChecklistService.drafts(for: memoID, in: fresh).isEmpty)
        #expect(try TaskChecklistService.items(for: taskID, in: fresh).count == 1)
        #expect(try fresh.fetch(FetchDescriptor<DiaryAttachment>()).first?.data == png)
        #expect(try fresh.fetch(FetchDescriptor<Task>()).allSatisfy { $0.eventId == nil })
        try RelatedDataRecovery.restore(try await RelatedDataRecovery.inspect(in: container), in: context)
        #expect(try await RelatedDataRecovery.inspect(in: container).isEmpty)
        let package = try BackupPackageCodec.makeContents(context: ModelContext(container))
        #expect(package.records.attachments.count == 1)
        #expect(package.records.payload.taskChecklistItems?.count == 1)
        #expect(package.records.payload.memoChecklistItems?.count == 1)
    }

    @Test func ambiguousAndCorruptRecoveryCandidatesCannotBeApplied() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("excluded")
        try parents(container)
        let context = container.mainContext
        let stamp = Date(timeIntervalSince1970: 500)
        context.insert(TaskChecklistItem(taskId: taskID, title: "unknown", order: 100, updatedAt: stamp,
                                         supersededAt: stamp.addingTimeInterval(1)))
        let meta = try DiaryAttachmentService.inspect(png)
        context.insert(DiaryAttachment(reviewId: reviewID, order: 0, mimeType: meta.mediaType.rawValue,
                                       byteCount: meta.byteCount, sha256: "incorrect", data: png,
                                       updatedAt: stamp, supersededAt: stamp))
        context.insert(MemoChecklistItem(memoId: memoID, title: "safe", order: 100,
                                         updatedAt: stamp, supersededAt: stamp))
        try context.save()
        let candidates = try await RelatedDataRecovery.inspect(in: container)
        #expect(candidates.first { $0.kind == .photo }?.exclusion == .damaged)
        #expect(candidates.first { $0.kind == .task }?.exclusion == .retired)
        #expect(throws: RelatedDataRecovery.Failure.changed) {
            try RelatedDataRecovery.restore(candidates, in: context)
        }
        #expect(try MemoChecklistService.drafts(for: memoID, in: ModelContext(container)).isEmpty)
        let writer = ModelContext(container)
        let active = try #require(writer.fetch(FetchDescriptor<Memo>()).first)
        writer.insert(Memo(id: active.id, content: "duplicate"))
        try writer.save()
        let result = try await RelatedDataRecovery.inspect(in: container)
        #expect(result.first { $0.kind == .memo }?.exclusion == .duplicate)
        #expect(throws: RelatedDataRecovery.Failure.changed) {
            try RelatedDataRecovery.restore(candidates.filter { $0.kind == .memo }, in: context)
        }
    }

    @Test func combinedPhotoRecoveryFailureRollsBackOtherSelectedChildren() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try store("capacity")
        try parents(container)
        let context = container.mainContext
        let stamp = Date(timeIntervalSince1970: 500)
        let meta = try DiaryAttachmentService.inspect(png)
        for index in 0...10 {
            // Use distinguishable bytes validated with the normal image inspector.
            var bytes = png
            bytes.append(UInt8(index))
            let digest = try DiaryAttachmentService.inspect(bytes).sha256
            context.insert(DiaryAttachment(reviewId: reviewID, order: Double(index) * 100,
                                           mimeType: meta.mediaType.rawValue, byteCount: bytes.count,
                                           sha256: digest, data: bytes, updatedAt: stamp,
                                           supersededAt: index >= 9 ? stamp : nil))
        }
        context.insert(MemoChecklistItem(memoId: memoID, title: "safe", order: 100,
                                         updatedAt: stamp, supersededAt: stamp))
        try context.save()
        let choices = try await RelatedDataRecovery.inspect(in: container)
        #expect(choices.count == 3 && choices.allSatisfy { $0.exclusion == nil })
        #expect(throws: RelatedDataRecovery.Failure.capacity) {
            try RelatedDataRecovery.restore(choices, in: context)
        }
        let after = try await RelatedDataRecovery.inspect(in: container)
        #expect(after.count == 3)
        let photo = try #require(choices.first { $0.kind == .photo })
        try RelatedDataRecovery.restore([photo], in: context)
        let remaining = try await RelatedDataRecovery.inspect(in: container)
        #expect(remaining.first { $0.kind == .photo }?.exclusion == .capacity)
        #expect(try MemoChecklistService.drafts(for: memoID, in: ModelContext(container)).isEmpty)
    }

    @Test(arguments: Arrival.allCases)
    func actualImportOrder(_ arrival: Arrival) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        if arrival == .restarted { try children(store("source")) }
        let container = try store("source")
        if arrival == .restarted { _ = try await PlanBaseBootstrapService.prepare(container: container) }
        let context = container.mainContext
        var passes = 0, failures = 0
        let clock = ContinuousClock()
        var firstPass: ContinuousClock.Instant?
        let activity = TaskActivityImportCoordinator(context: context, onFailure: { _ in failures += 1 })
        let general = CloudKitImportReconciliationCoordinator(
            context: context, activityCoordinator: activity, onCompletion: { _ in
                if firstPass == nil { firstPass = clock.now }
                passes += 1
            },
            onFailure: { _ in failures += 1 }
        )
        func notify() {
            activity.schedule(after: event)
            general.schedule(after: event)
        }
        if arrival == .deferred {
            general.setDefersProcessing(true)
            activity.setDefersProcessing(true)
        }
        if arrival == .parentsFirst {
            try parents(container)
        } else if arrival != .restarted {
            try children(container)
        }
        let started = clock.now
        notify()
        try await Swift.Task.sleep(for: .milliseconds(arrival == .close ? 50 : 800))
        let elapsed = started.duration(to: clock.now)
        if arrival == .deferred { #expect(passes == 0) }
        if arrival == .spaced { #expect(passes > 0, "No first pass before parent arrival after \(elapsed)") }
        if arrival == .parentsFirst {
            try children(container)
        } else {
            try parents(container)
        }
        notify()
        if arrival == .repeated { notify() }
        general.setDefersProcessing(false)
        activity.setDefersProcessing(false)
        let timeout = ContinuousClock.now + .seconds(15)
        while (general.isPending || general.isRunning || activity.isPending || activity.isRunning) && ContinuousClock.now < timeout {
            try await Swift.Task.sleep(for: .milliseconds(25))
        }
        #expect(!general.isPending && !general.isRunning && !activity.isPending && !activity.isRunning)
        #expect(passes > 0 && failures == 0)
        if ProcessInfo.processInfo.environment["PLANBASE_MEASURE_DELIVERY"] == "1", let firstPass {
            print("PB_ARRIVAL \(arrival.rawValue) interval=\(elapsed) first=\(started.duration(to: firstPass)) passes=\(passes)")
        }
        try DataIntegrityService.reconcile(context: context)
        try roundTrip(container)
    }
}
