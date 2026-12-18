import Darwin
import EasyTaskCore
import Foundation
import SwiftData
import Testing

/// Run in an isolated Release simulator package with three independent orders.
/// The 20ms probe runs on MainActor alongside both real import coordinators.
@MainActor
enum ImportStudy {
    static var onMainThread: Bool { Thread.isMainThread }
    static var cpu: Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
    static var time: Double { ProcessInfo.processInfo.systemUptime }

    static func log(_ message: String) {
        FileHandle.standardOutput.write(Data(("PB_STUDY " + message + "\n").utf8))
    }

    static func schedule(_ context: ModelContext) async throws {
        let summary = CloudKitSyncEventSummary(kind: .import, isCompleted: true, succeeded: true)
        var completions = 0, failures = 0
        var firstEnd = 0.0, firstCPU = 0.0, longest = 0.0, last = 0.0
        let cpuStart = cpu
        let start = time
        let activity = TaskActivityImportCoordinator(context: context, onFailure: { _ in failures += 1 })
        let imports = CloudKitImportReconciliationCoordinator(
            context: context, activityCoordinator: activity, onCompletion: { _ in
                completions += 1
                firstEnd = time - start
                firstCPU = cpu - cpuStart
            }, onFailure: { _ in failures += 1 }
        )
        activity.schedule(after: summary)
        imports.schedule(after: summary)
        repeat {
            try await Swift.Task.sleep(for: .milliseconds(20))
            let now = time - start
            longest = max(longest, now - last)
            last = now
            if last >= 180 { throw CocoaError(.userCancelled) }
        } while imports.isPending || activity.isPending || imports.isRunning || activity.isRunning
        let inserted = activity.lastReport?.insertedActivities ?? -1
        log("SCHEDULE firstCPU=\(firstCPU) secondCPU=\(cpu - cpuStart - firstCPU) firstEnd=\(firstEnd) " +
            "secondEnd=\(last) maxMainGap=\(longest) inserted=\(inserted) errors=\(failures != 0) completion=\(completions)")
        try #require(failures == 0 && completions == 1 && inserted == 0)
    }

    static func populate(_ container: ModelContainer, count: Int) throws {
        let writer = ModelContext(container)
        writer.autosaveEnabled = false
        let anchor = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-86400)
        for index in 0..<count {
            let day = anchor.addingTimeInterval(-Double(index / 10) * 86400)
            let stamp = day.addingTimeInterval(36000 + Double(index % 10) * 3600)
            let key = DayKey.key(for: stamp)
            let task = EasyTaskCore.Task(title: "review-\(index)", status: .done, plannedAt: day,
                                         order: Double(index % 10), createdAt: day, updatedAt: stamp)
            task.completedAt = stamp
            task.completedDayKey = key
            task.archivedAt = stamp
            task.archivedDayKey = key
            writer.insert(task)
            let id = TaskActivityRules.logicalID(taskID: task.id, activityDayKey: key)
            writer.insert(TaskCompletionActivity(id: id, taskId: task.id, activityDayKey: key,
                                                  occurredAt: stamp, origin: .captured,
                                                  createdAt: stamp, updatedAt: stamp))
            if index % 200 == 199 { try writer.save() }
        }
        try writer.save()
    }

    static func run(_ count: Int) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = try PlanBaseContainerFactory.makePersistent(
            storeURL: directory.appendingPathComponent("local.store"), mode: .local
        )
        let context = container.mainContext
        context.autosaveEnabled = false
        try populate(container, count: count)
        for round in 1...4 {
            try #require(context.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == count)
            log("SAMPLE n=\(count) round=\(round) main=\(onMainThread) thermal=\(ProcessInfo.processInfo.thermalState.rawValue)")
            try await schedule(context)
            let reader = ModelContext(container)
            let active = FetchDescriptor<TaskCompletionActivity>(predicate: #Predicate { $0.supersededAt == nil })
            try #require(reader.fetchCount(active) == count)
            try #require(reader.fetchCount(FetchDescriptor<TaskCompletionActivity>()) == count)
            try #require(reader.fetchCount(FetchDescriptor<EasyTaskCore.Task>()) == count)
            try #require(!context.hasChanges)
        }
        let report = try DataIntegrityService.reconcile(context: ModelContext(container))
        log("END n=\(count) unchanged=\(!report.hasChanges)")
        try #require(!report.hasChanges)
    }
}

@Test @MainActor
func offlineActiveCompletionLoad() async throws {
    ImportStudy.log("OS=\(ProcessInfo.processInfo.operatingSystemVersionString) offset=\(TimeZone.current.secondsFromGMT())")
    for count in studyOrder { try await ImportStudy.run(count) }
}
