import EasyTaskCore
import Foundation
import SwiftData
import Testing

@MainActor
private final class OverlapProbe {
    var screenTimes: [Double] = []
    var widgetReads: [Swift.Task<Double, Error>] = []

    func refresh(container: ModelContainer, date: Date, directory: URL) throws {
        let start = ImportStudy.time
        let board = try container.mainContext.fetch(
            BoundedQueryService.boardTasksDescriptor(selectedDayKey: DayKey.key(for: date))
        )
        try #require(board.count == 10)
        screenTimes.append(ImportStudy.time - start)
        widgetReads.append(Swift.Task.detached(priority: .utility) {
            let begin = ProcessInfo.processInfo.systemUptime
            let reader = CalendarWidgetSnapshotReader(modelContainer: container)
            let value = try await reader.loadSnapshot(referenceDate: date)
            _ = try CalendarWidgetSnapshotStore.writeIfChanged(value, directoryURL: directory, forceWrite: true)
            return ProcessInfo.processInfo.systemUptime - begin
        })
    }
}

@Test @MainActor
func importWithPhotosBoardAndWidget() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let container = try PlanBaseContainerFactory.makePersistent(
        storeURL: root.appendingPathComponent("overlap.store"), mode: .local
    )
    container.mainContext.autosaveEnabled = false
    try ImportStudy.populate(container, count: 3000)
    let day = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-86400)
    let writer = ModelContext(container)
    writer.autosaveEnabled = false
    var bytes = 0
    for index in 1...36 {
        let data = try benchmarkPNG(UInt64(index), width: 640, height: 480)
        let metadata = try DiaryAttachmentService.inspect(data)
        let review = DailyReview(dayKey: DayKey.key(for: DayKey.addingDays(-index, to: day)), content: "synthetic")
        writer.insert(review)
        writer.insert(DiaryAttachment(reviewId: review.id, order: 0,
                                      mimeType: metadata.mediaType.rawValue, byteCount: data.count,
                                      sha256: metadata.sha256, data: data))
        bytes += data.count
        try writer.save()
    }
    for round in 1...3 {
        let metrics = OverlapProbe()
        let directory = root.appendingPathComponent("widget-\(round)")
        let revision = PersistenceViewRevision(context: container.mainContext, domains: [.tasks, .reviews]) {
            do { try metrics.refresh(container: container, date: day, directory: directory) }
            catch { Issue.record(error) }
        }
        ImportStudy.log("OVERLAP n=3000 photos=36 bytes=\(bytes) round=\(round)")
        try await ImportStudy.schedule(container.mainContext)
        var widgetTimes: [Double] = []
        for read in metrics.widgetReads { widgetTimes.append(try await read.value) }
        try #require(revision.value > 0 && !widgetTimes.isEmpty)
        try #require(CalendarWidgetSnapshotStore.read(directoryURL: directory) != nil)
        try #require(ModelContext(container).fetchCount(FetchDescriptor<DiaryAttachment>()) == 36)
        ImportStudy.log("OVERLAP_END boardSeconds=\(metrics.screenTimes) widgetSeconds=\(widgetTimes)")
    }
}
