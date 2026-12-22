import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@MainActor
struct BackupTransferTests {
    private let files = FileManager.default
    private let small = BackupTransferPolicy(partLimit: 140)

    private func directory() throws -> URL {
        let path = files.temporaryDirectory.appendingPathComponent("PB-volume-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: path, withIntermediateDirectories: false)
        return path
    }

    private func png(_ index: Int) throws -> Data {
        var data = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        ))
        data.append(UInt8(index))
        return data
    }

    private func fixture(withPhotos: Bool = true) throws -> ModelContainer {
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        context.autosaveEnabled = false
        if withPhotos {
            let drafts = try (1...5).map { try DiaryAttachmentDraft(data: png($0), originalFileName: "image-\($0).png") }
            let review = try DiaryAttachmentService.saveReview(
                review: nil, dayKey: "2026-12-10", title: "bounded", content: "preserve",
                attachments: drafts, in: context
            )
            try #require(review != nil)
        } else {
            context.insert(Task(title: "untouched", plannedAt: Date(), order: 0))
            try context.save()
        }
        return container
    }

    private func unchanged(_ container: ModelContainer) throws {
        let reader = ModelContext(container)
        let tasks = try reader.fetch(FetchDescriptor<Task>())
        #expect(tasks.map(\.title) == ["untouched"])
        #expect(try reader.fetchCount(FetchDescriptor<DailyReview>()) == 0)
        #expect(try reader.fetchCount(FetchDescriptor<DiaryAttachment>()) == 0)
    }

    @Test func productionBoundaryAndRejectedPhotoSizes() throws {
        let mib = 1024 * 1024
        let prefix = Array(repeating: 10 * mib, count: 19)
        for delta in [-1, 0, 1] {
            let estimate = try BackupSizeEstimate(sizes: prefix + [10 * mib + delta])
            #expect(estimate.partCount == (delta == 1 ? 2 : 1))
            #expect(estimate.photoBytes == 200 * mib + delta)
            #expect(estimate.excessBytes == max(0, delta))
        }
        #expect(try BackupSizeEstimate(sizes: []).partCount == 1)
        for invalid in [0, -1, 20 * mib + 1, Int.max] {
            #expect(throws: BackupTransferError.incompleteSet) { try BackupSizeEstimate(sizes: [invalid]) }
        }
    }

    @Test func fullSetPreservesLinksOrderOriginalsAndIsIdempotent() async throws {
        let directory = try directory()
        defer { try? files.removeItem(at: directory) }
        let url = directory.appendingPathComponent("complete.easytaskbackup")
        let source = try fixture()
        let estimate = try await BackupTransferService.estimate(in: source.mainContext)
        #expect(estimate.photoCount == 5 && estimate.photoBytes == 345 && !estimate.isSplit)
        let exported = try await BackupTransferService.export(from: source.mainContext, to: url,
                                                               photos: .originals, policy: small)
        #expect(exported.partCount == 3 && exported.photoBytes == 345)
        #expect(throws: (any Error).self) { try BackupPackageCodec.read(from: url) }
        let destination = try fixture(withPhotos: false)
        let revision = PersistenceViewRevision(context: destination.mainContext, domains: .all)
        let result = try await BackupTransferService.restore(from: url, into: destination.mainContext, policy: small)
        #expect(result.report.insertedAttachments == 5 && revision.value == 1)
        let repeated = try await BackupTransferService.restore(from: url, into: destination.mainContext, policy: small)
        #expect(repeated.report.insertedAttachments == 0 && repeated.report.updatedAttachments == 0)
        let saved = ModelContext(destination)
        let sourceReview = try #require(source.mainContext.fetch(FetchDescriptor<DailyReview>()).first)
        #expect(try saved.fetch(FetchDescriptor<DailyReview>()).map(\.id) == [sourceReview.id])
        let rows = try saved.fetch(FetchDescriptor<DiaryAttachment>(sortBy: [SortDescriptor(\.order)]))
        #expect(rows.count == 5)
        for (i, row) in rows.enumerated() {
            let data = try png(i + 1)
            #expect(row.reviewId == sourceReview.id && row.order == Double(100 * i))
            #expect(row.data == data && row.sha256 == BackupPackageCodec.sha256(data))
            #expect(row.supersededAt == nil)
        }
        #expect(try saved.fetchCount(FetchDescriptor<Task>()) == 1)
    }

    @Test func sameInstancePhotoUpdateInvalidatesEarlierInspectionAndRollsBackOnFailure() async throws {
        let folder = try directory()
        defer { try? files.removeItem(at: folder) }
        let url = folder.appendingPathComponent("revised.easytaskbackup")
        let source = try fixture()
        let target = try fixture(withPhotos: false)
        let context = target.mainContext
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals, policy: small)
        _ = try await BackupTransferService.restore(from: url, into: context, policy: small)
        let descriptor = FetchDescriptor<DiaryAttachment>(sortBy: [SortDescriptor(\.order)])
        let held = try #require(context.fetch(descriptor).first)
        let oldDigest = held.sha256
        let row = try #require(source.mainContext.fetch(descriptor).first)
        let nextBytes = try png(91)
        let digest = BackupPackageCodec.sha256(nextBytes)
        row.data = nextBytes
        row.sha256 = digest
        row.updatedAt = row.updatedAt.addingTimeInterval(60)
        try source.mainContext.save()
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals, policy: small)
        var failing = small
        failing.checkpoint = { if $0 == .saving { throw CocoaError(.fileWriteOutOfSpace) } }
        do {
            _ = try await BackupTransferService.restore(from: url, into: context, policy: failing)
            Issue.record("Failed update committed")
        } catch BackupTransferError.outOfSpace {}
        #expect(try ModelContext(target).fetch(descriptor).first?.sha256 == oldDigest)
        let saved = try await BackupTransferService.restore(from: url, into: context, policy: small)
        #expect(saved.report.updatedAttachments == 1 && saved.report.insertedAttachments == 0)
        let reader = ModelContext(target)
        let persisted = try #require(reader.fetch(descriptor).first)
        #expect(persisted.sha256 == digest && persisted.data == nextBytes)
        #expect(held.sha256 == digest && held.data == nextBytes)
        #expect(try reader.fetchCount(descriptor) == 5)
    }

    @Test func optOutAndOriginalPackageRemainCompatibleWithoutMutatingSource() async throws {
        let folder = try directory()
        defer { try? files.removeItem(at: folder) }
        let url = folder.appendingPathComponent("backup.easytaskbackup")
        let source = try fixture()
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals)
        #expect(try BackupPackageCodec.read(from: url).attachmentData.count == 5)
        let result = try await BackupTransferService.export(from: source.mainContext, to: url, photos: .exclude)
        #expect(!result.isSplit && result.photoCount == 0)
        let decoded = try BackupPackageCodec.read(from: url)
        #expect(decoded.manifest.totalAttachmentBytes == 0 && decoded.attachmentData.isEmpty)
        let target = try fixture(withPhotos: false)
        _ = try await BackupTransferService.restore(from: url, into: target.mainContext)
        let reader = ModelContext(target)
        #expect(try reader.fetch(FetchDescriptor<DailyReview>()).map(\.content) == ["preserve"])
        #expect(try reader.fetchCount(FetchDescriptor<DiaryAttachment>()) == 0)
        #expect(try ModelContext(source).fetchCount(FetchDescriptor<DiaryAttachment>()) == 5)
        let original = try BackupPackageCodec.makeContents(context: source.mainContext)
        try BackupPackageCodec.write(original, to: url)
        _ = try await BackupTransferService.restore(from: url, into: target.mainContext)
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<DiaryAttachment>()) == 5)
    }

    @Test(arguments: Array(2...11))
    func previouslySupportedPackagesRemainImportable(_ version: Int) async throws {
        let folder = try directory()
        defer { try? files.removeItem(at: folder) }
        let url = folder.appendingPathComponent("old.easytaskbackup")
        let source = try fixture()
        var prior = try BackupPackageCodec.makeContents(context: source.mainContext)
        prior.manifest.formatVersion = version
        prior.records.formatVersion = version
        if version < 6 { prior.records.payload.taskCompletionActivities = nil }
        if version < 7 { prior.records.payload.taskProgressEvents = nil }
        if version < 9 { prior.records.payload.focusSessions = nil }
        let encoded = try BackupPackageCodec.encoded(prior.records)
        prior.manifest.recordsByteCount = encoded.count
        prior.manifest.recordsSHA256 = BackupPackageCodec.sha256(encoded)
        try BackupPackageCodec.write(prior, to: url)
        let target = try fixture(withPhotos: false)
        let result = try await BackupTransferService.restore(from: url, into: target.mainContext)
        #expect(result.report.insertedAttachments == 5)
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<DailyReview>()) == 1)
    }

    @Test(arguments: [1, 2])
    func legacyJSONInNewFileFlow(_ version: Int) async throws {
        let folder = try directory()
        defer { try? files.removeItem(at: folder) }
        let url = folder.appendingPathComponent("legacy.json")
        let source = try fixture(withPhotos: false)
        var old = try BackupCodec.makePayload(context: source.mainContext)
        old.backupVersion = version
        try BackupCodec.encode(old).write(to: url)
        let target = try PlanBaseContainerFactory.makeInMemory()
        let result = try await BackupTransferService.restore(from: url, into: target.mainContext)
        #expect(result.legacyImageNames == [])
        #expect(try ModelContext(target).fetch(FetchDescriptor<Task>()).map(\.title) == ["untouched"])
    }

    @Test(arguments: ["missing", "duplicate", "damaged", "mixed", "swapped", "symlink", "photo", "manifest", "records"])
    func brokenSetNeverMerges(_ fault: String) async throws {
        let root = try directory()
        defer { try? files.removeItem(at: root) }
        let url = root.appendingPathComponent("a.easytaskbackup")
        let source = try fixture()
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals, policy: small)
        let part = url.appendingPathComponent("part-000002")
        let marker = part.appendingPathComponent("volumes.json")
        switch fault {
        case "missing": try files.removeItem(at: part)
        case "duplicate": try files.copyItem(at: part, to: url.appendingPathComponent("part-000004"))
        case "damaged": try Data("{}".utf8).write(to: marker)
        case "mixed":
            let other = root.appendingPathComponent("b.easytaskbackup")
            try await BackupTransferService.export(from: source.mainContext, to: other, photos: .originals, policy: small)
            try files.removeItem(at: part)
            try files.moveItem(at: other.appendingPathComponent("part-000002"), to: part)
        case "swapped":
            try files.removeItem(at: part)
            try files.copyItem(at: url.appendingPathComponent("part-000001"), to: part)
        case "symlink":
            let other = root.appendingPathComponent("moved")
            try files.moveItem(at: part, to: other)
            try files.createSymbolicLink(at: part, withDestinationURL: other)
        case "photo":
            let file = try #require(files.contentsOfDirectory(at: part, includingPropertiesForKeys: nil)
                .first { $0.pathExtension != "json" })
            try png(80).write(to: file)
        case "manifest": try Data("{}".utf8).write(to: url.appendingPathComponent("manifest.json"))
        default: try Data("{}".utf8).write(to: url.appendingPathComponent("records.json"))
        }
        let target = try fixture(withPhotos: false)
        let revision = PersistenceViewRevision(context: target.mainContext, domains: .all)
        do {
            _ = try await BackupTransferService.restore(from: url, into: target.mainContext, policy: small)
            Issue.record("Incomplete set accepted: \(fault)")
        } catch {}
        #expect(revision.value == 0)
        try unchanged(target)
    }

    @Test(arguments: ["writeFull", "verifyCancel", "publishCancel", "saveFull", "saveCancel", "edit", "otherSave"])
    func lateFailureLeavesPreviousPackageAndStoreIntact(_ fault: String) async throws {
        let root = try directory()
        defer { try? files.removeItem(at: root) }
        let url = root.appendingPathComponent("backup.easytaskbackup")
        let source = try fixture()
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals, policy: small)
        let catalog = url.appendingPathComponent("volumes.json")
        let original = try Data(contentsOf: catalog)
        let target = try fixture(withPhotos: false)
        let revision = PersistenceViewRevision(context: target.mainContext, domains: .all)
        var policy = small
        policy.checkpoint = { step in
            if fault == "writeFull" && step == .writingPart(2) || fault == "saveFull" && step == .saving {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            if fault == "verifyCancel" && step == .validatingPart(2) ||
                fault == "publishCancel" && step == .publishing || fault == "saveCancel" && step == .saving {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            if ["writeFull", "verifyCancel", "publishCancel"].contains(fault) {
                try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals, policy: policy)
            } else {
                _ = try await BackupTransferService.restore(from: url, into: target.mainContext, policy: policy) {
                    if fault == "edit" {
                        let task = try #require(target.mainContext.fetch(FetchDescriptor<Task>()).first)
                        task.title = "draft"
                    } else if fault == "otherSave" {
                        let writer = ModelContext(target)
                        writer.insert(Memo(content: "newer"))
                        try writer.save()
                    }
                }
            }
            Issue.record("Expected failure: \(fault)")
        } catch is CancellationError {
            #expect(fault.hasSuffix("Cancel"))
        } catch let error as BackupTransferError {
            #expect(error == (fault.hasSuffix("Full") ? .outOfSpace : .changed))
        }
        #expect(try Data(contentsOf: catalog) == original)
        #expect(try BackupArchive(root: url, policy: small).read().ids.count == 5)
        #expect(revision.value == 0)
        try unchanged(target)
        if fault == "edit" { #expect(target.mainContext.hasChanges) }
        if fault == "otherSave" { #expect(try ModelContext(target).fetchCount(FetchDescriptor<Memo>()) == 1) }
    }

    @Test func corruptOriginalAndPendingEditCannotBeSilentlyOmitted() async throws {
        let root = try directory()
        defer { try? files.removeItem(at: root) }
        let url = root.appendingPathComponent("old.easytaskbackup")
        let source = try fixture()
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals)
        let row = try #require(source.mainContext.fetch(FetchDescriptor<DiaryAttachment>()).first)
        row.data = Data([0])
        do {
            try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals)
            Issue.record("Exported despite an edit")
        } catch BackupTransferError.unsaved {}
        #expect(source.mainContext.hasChanges)
        try source.mainContext.save()
        do {
            try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals)
            Issue.record("Invalid photo silently omitted")
        } catch BackupPackageError.invalidAttachmentMetadata(let id) {
            #expect(id == row.id)
        }
        let alternative = root.appendingPathComponent("text.easytaskbackup")
        let text = try await BackupTransferService.export(from: source.mainContext, to: alternative, photos: .exclude)
        #expect(text.photoCount == 0)
        #expect(try BackupPackageCodec.read(from: alternative).records.payload.dailyReviews?.count == 1)
        let reader = ModelContext(source)
        #expect(try reader.fetch(FetchDescriptor<DiaryAttachment>()).allSatisfy { $0.supersededAt == nil })
        #expect(try BackupPackageCodec.read(from: url).attachmentData.count == 5)
    }
}
