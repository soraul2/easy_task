import CryptoKit
import Darwin
import EasyTaskCore
import Foundation
import SwiftData
import Testing

/// Synthetic 1600 x 1200 PNGs only. Keep this large, disk-backed exercise out
/// of the fast default suite. Run the same code on macOS and in iOS Simulator.
@MainActor
enum BackupVolumeStudy {
    struct Expected: Codable {
        let id: UUID
        let instance: UUID
        let review: UUID
        let digest: String
        let order: Double
        let day: String
    }

    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.phys_footprint : 0
    }

    static func log(_ message: String) {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        FileHandle.standardOutput.write(Data("PB_VOLUME \(message) peakRSS=\(usage.ru_maxrss) footprint=\(footprint())\n".utf8))
    }

    static func measure(_ phase: String, work: @MainActor () async throws -> Void) async throws {
        let start = ProcessInfo.processInfo.systemUptime
        var previous = start, maximum = 0.0, beats = 0
        let base = footprint()
        var peak = base
        let heartbeat = Swift.Task { @MainActor in
            while !Swift.Task.isCancelled {
                do { try await Swift.Task.sleep(for: .milliseconds(20)) } catch { return }
                let now = ProcessInfo.processInfo.systemUptime
                maximum = max(maximum, now - previous)
                previous = now
                peak = max(peak, footprint())
                beats += 1
            }
        }
        defer { heartbeat.cancel() }
        try await work()
        let end = ProcessInfo.processInfo.systemUptime
        maximum = max(maximum, end - previous)
        log("phase=\(phase) seconds=\(end-start) maxGap=\(maximum) probes=\(beats) base=\(base) sampledPeak=\(max(peak, footprint()))")
        if end - start > 0.5 { try #require(beats > 1) }
    }

    /// A well-formed, ancillary private PNG chunk permits a one-byte sweep
    /// at the real production limit without changing the decoded pixels.
    static func exactPNG(bytes: Int) throws -> Data {
        let image = try benchmarkPNG(700, width: 8, height: 8)
        let length = bytes - image.count - 12
        try #require(length > 0)
        var chunk = Data("pbAs".utf8)
        chunk.append(Data(repeating: 0x42, count: length))
        let table = (0..<256).map { initial -> UInt32 in
            var n = UInt32(initial)
            for _ in 0..<8 { n = (n & 1) == 0 ? n >> 1 : (n >> 1) ^ 0xedb88320 }
            return n
        }
        var crc = UInt32.max
        for byte in chunk { crc = (crc >> 8) ^ table[Int((crc ^ UInt32(byte)) & 255)] }
        var data = Data(image.dropLast(12))
        withUnsafeBytes(of: UInt32(length).bigEndian) { data.append(contentsOf: $0) }
        data.append(chunk)
        withUnsafeBytes(of: (~crc).bigEndian) { data.append(contentsOf: $0) }
        data.append(image.suffix(12))
        try #require(data.count == bytes)
        return data
    }

    static func insert(_ image: Data, _ index: Int, into container: ModelContainer) throws -> Expected {
        let writer = ModelContext(container)
        writer.autosaveEnabled = false
        let date = DayKey.addingDays(-index, to: Calendar.current.startOfDay(for: Date()))
        let day = DayKey.key(for: date)
        let review = try #require(try DiaryAttachmentService.saveReview(
            review: nil, dayKey: day, title: "Synthetic", content: "record-\(index)",
            attachments: [DiaryAttachmentDraft(data: image, originalFileName: "test-\(index).png")], in: writer
        ))
        let parentID = review.id
        let row = try #require(writer.fetch(FetchDescriptor<DiaryAttachment>(
            predicate: #Predicate { $0.reviewId == parentID }
        )).first)
        let digest = SHA256.hash(data: image).map { String(format: "%02x", $0) }.joined()
        return Expected(id: row.id, instance: row.instanceID, review: parentID, digest: digest,
                        order: row.order, day: day)
    }

    static func verify(_ expected: [Expected], in container: ModelContainer) throws {
        let context = ModelContext(container)
        let reviews = try context.fetch(FetchDescriptor<DailyReview>())
        try #require(reviews.count == expected.count)
        try #require(context.fetchCount(FetchDescriptor<DiaryAttachment>()) == expected.count)
        for value in expected {
            try autoreleasepool {
                let reader = ModelContext(container)
                let key = value.id
                let row = try #require(reader.fetch(FetchDescriptor<DiaryAttachment>(
                    predicate: #Predicate { $0.id == key }
                )).first)
                let digest = SHA256.hash(data: row.data).map { String(format: "%02x", $0) }.joined()
                try #require(row.instanceID == value.instance && row.reviewId == value.review)
                try #require(row.supersededAt == nil && row.order == value.order && row.sha256 == value.digest)
                try #require(digest == value.digest)
                try #require(reviews.contains { $0.id == value.review && $0.dayKey == value.day && $0.supersededAt == nil })
            }
        }
    }

    private static func verifyRestore(
        _ expected: [Expected], from url: URL, root: URL, label: String
    ) async throws {
        let target = try PlanBaseContainerFactory.makePersistent(
            storeURL: root.appendingPathComponent(label + ".store"), mode: .local)
        let result = try await BackupTransferService.restore(from: url, into: target.mainContext)
        try #require(result.report.insertedAttachments == expected.count)
        try #require(result.report.updatedAttachments == 0)
        try verify(expected, in: target)
        log("restored=\(label) count=\(expected.count) sha256=ok links=ok order=ok")
    }

    static func run(at root: URL) async throws {
        let source = try PlanBaseContainerFactory.makePersistent(
            storeURL: root.appendingPathComponent("source.store"), mode: .local)
        let context = source.mainContext
        context.autosaveEnabled = false
        let url = root.appendingPathComponent("all.easytaskbackup")
        let control = root.appendingPathComponent("control.easytaskbackup")
        let maxSize = BackupPackageCodec.maximumTotalAttachmentBytes
        var expected: [Expected] = []
        var total = 0
        for n in 1...37 {
            try autoreleasepool {
                let image = try benchmarkPNG(UInt64(n), width: 1600, height: 1200)
                total += image.count
                expected.append(try insert(image, n, into: source))
            }
            if n < 36 { continue }
            let estimate = try await BackupTransferService.estimate(in: context)
            log("count=\(n) bytes=\(total) estimate=\(estimate.photoBytes) parts=\(estimate.partCount) excess=\(estimate.excessBytes)")
            try #require(estimate.photoBytes == total && estimate.photoCount == n)
            try #require(estimate.partCount == (n == 36 ? 1 : 2))
            try #require(estimate.excessBytes == max(0, total-maxSize))
            try await measure("export\(n)") {
                let actual = try await BackupTransferService.export(from: context, to: url, photos: .originals)
                try #require(actual == estimate)
            }
            if n == 36 {
                // Defer the old, eager reader until all streaming phases have
                // been measured, so it cannot inflate their RSS high-water mark.
                try FileManager.default.moveItem(at: url, to: control)
            }
        }
        try #require(Set(expected.map(\.digest)).count == 37)
        let destination = try PlanBaseContainerFactory.makePersistent(
            storeURL: root.appendingPathComponent("destination.store"), mode: .local)
        for pass in 1...2 {
            try await measure("restore\(pass)") {
                let result = try await BackupTransferService.restore(from: url, into: destination.mainContext)
                try #require(result.report.insertedAttachments == (pass == 1 ? 37 : 0))
                try #require(result.report.updatedAttachments == 0)
            }
            try verify(expected, in: destination)
            log("verified=\(expected.count) pass=\(pass) sha256=ok links=ok order=ok")
        }
        let excluded = root.appendingPathComponent("no-photos.easytaskbackup")
        try await measure("exclude") {
            let text = try await BackupTransferService.export(from: context, to: excluded, photos: .exclude)
            try #require(text.photoCount == 0 && text.photoBytes == 0)
        }
        let text = try BackupPackageCodec.read(from: excluded)
        try #require(text.attachmentData.isEmpty && text.records.payload.dailyReviews?.count == 37)
        try verify(expected, in: source)
        let merged = try await BackupTransferService.restore(from: excluded, into: destination.mainContext)
        try #require(merged.report.insertedAttachments == 0 && merged.report.updatedAttachments == 0)
        try verify(expected, in: destination)
        log("excludedMerge=ok retained=\(expected.count)")
        try await verifyRestore(Array(expected.prefix(36)), from: control, root: root, label: "control")
        let writer = ModelContext(source)
        writer.autosaveEnabled = false
        let last = try #require(expected.last)
        let key = last.id
        let final = try #require(writer.fetch(FetchDescriptor<DiaryAttachment>(
            predicate: #Predicate { $0.id == key }
        )).first)
        let base = total - final.byteCount
        for delta in [-1, 0, 1] {
            let data = try exactPNG(bytes: maxSize - base + delta)
            let metadata = try DiaryAttachmentService.inspect(data)
            final.byteCount = data.count
            final.data = data
            final.sha256 = metadata.sha256
            final.updatedAt = Date()
            try writer.save()
            let estimate = try await BackupTransferService.estimate(in: context)
            try #require(estimate.photoBytes == maxSize + delta && estimate.partCount == (delta > 0 ? 2 : 1))
            try await measure("boundary\(delta)") {
                let actual = try await BackupTransferService.export(from: context, to: url, photos: .originals)
                try #require(actual == estimate)
            }
            log("boundary=\(delta) bytes=\(estimate.photoBytes) parts=\(estimate.partCount) excess=\(estimate.excessBytes)")
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let updated = Expected(id: last.id, instance: last.instance, review: last.review,
                                   digest: digest, order: last.order, day: last.day)
            try await verifyRestore(Array(expected.dropLast()) + [updated], from: url, root: root,
                                    label: "boundary\(delta)")
        }
        try autoreleasepool {
            let imported = try BackupPackageCodec.read(from: control)
            try #require(imported.attachmentData.count == 36)
        }
        log("legacyReader=ok")
    }
}

@Test @MainActor
func backupAcrossOriginalPhotoLimit() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("PlanBase-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    try await BackupVolumeStudy.run(at: root)
}
