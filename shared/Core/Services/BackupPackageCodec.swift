import CryptoKit
import Foundation
import SwiftData


@available(watchOS 11, *)
public enum BackupPackageCodec {
    public static let formatIdentifier = PlanBaseCompatibility.backupFormatIdentifier
    public static let currentVersion = 11
    public static let supportedVersions: ClosedRange<Int> = 2...11
    public static let manifestFileName = "manifest.json"
    public static let recordsFileName = "records.json"
    public static let attachmentsDirectoryName = "attachments"
    public static let maximumMetadataSizeBytes = 200 * 1_024 * 1_024
    public static let maximumTotalAttachmentBytes = 200 * 1_024 * 1_024

    @MainActor
    public static func makeContents(
        context: ModelContext,
        exportedAt: Date = Date()
    ) throws -> BackupPackageContents {
        let stream = try exportSource(context: context, exportedAt: exportedAt,
                                      includePhotos: true, saveRepairs: true)
        var bytes: [UUID: Data] = [:]
        for entry in stream.manifest.attachments {
            bytes[entry.id] = try stream.load(entry.id)
        }
        let contents = BackupPackageContents(
            manifest: stream.manifest, records: stream.records, attachmentData: bytes
        )
        try validate(contents)
        return contents
    }

    /// Synchronous on the owning context's executor. The transfer worker
    /// discards normalization changes after writing its read-only snapshot.
    static func exportSource(
        context: ModelContext, exportedAt: Date, includePhotos: Bool,
        saveRepairs: Bool, isCancelled: () -> Bool = { false }
    ) throws -> BackupPackageSource {
        let photos = !saveRepairs && includePhotos ? SavedBackupPhotos(container: context.container) : nil
        func reconcile() throws {
            try DataIntegrityService.reconcile(
                context: context, saveChanges: saveRepairs,
                scope: includePhotos ? .export : .exportWithoutPhotos,
                inspectDiaryAttachment: DiaryAttachmentService.inspectReusingSuccessfulDecode,
                savedPhotos: photos, isCancelled: isCancelled
            )
        }
        try reconcile()
        if includePhotos { try validateFinalAttachmentCounts(context: context) }
        // Keep the former makePayload reconciliation at the same post-count
        // boundary until single-pass convergence is proven for every repair.
        try reconcile()
        var payload = try BackupCodec.makePayloadAfterReconciliation(context: context)
        payload.exportedAt = exportedAt

        let reviews = try context.fetch(FetchDescriptor<DailyReview>())
            .filter { $0.supersededAt == nil }
        let blocks = try context.fetch(FetchDescriptor<DiaryBlock>())
        let allAttachments = includePhotos
            ? try context.fetch(photos?.metadataDescriptor ?? FetchDescriptor<DiaryAttachment>()) : []
        let attachmentIndex = DiaryAttachmentIndex(attachments: allAttachments, blocks: blocks)
        let unresolvedLegacyCount = reviews.reduce(0) { count, review in
            count + attachmentIndex.unresolvedLegacyImageFileNames(for: review).count
        }
        guard !includePhotos || unresolvedLegacyCount == 0 else {
            throw BackupPackageError.unresolvedLegacyAttachments(unresolvedLegacyCount)
        }

        // Package V2+ stores images as first-class attachment records, not legacy paths.
        if var reviews = payload.dailyReviews {
            for index in reviews.indices {
                reviews[index].imageFileNames = []
            }
            payload.dailyReviews = reviews
        }
        payload.diaryBlocks = (payload.diaryBlocks ?? []).filter {
            $0.type != DiaryBlockType.image.rawValue
        }
        try BackupCodec.validate(payload)

        let attachments = allAttachments
            .filter { $0.supersededAt == nil }
            .sorted {
                if $0.reviewId != $1.reviewId {
                    return $0.reviewId.uuidString < $1.reviewId.uuidString
                }
                if $0.order != $1.order { return $0.order < $1.order }
                return $0.instanceID.uuidString < $1.instanceID.uuidString
            }
        var byID: [UUID: DiaryAttachment] = [:]
        var records: [BackupPackageAttachmentRecord] = []
        var manifestEntries: [BackupPackageAttachmentManifest] = []

        for attachment in attachments {
            if isCancelled() { throw CancellationError() }
            // Reconciliation has just decoded and hashed every active row.
            guard byID.updateValue(attachment, forKey: attachment.id) == nil else {
                throw BackupPackageError.duplicateAttachmentID(attachment.id)
            }
            let record = BackupPackageAttachmentRecord(
                id: attachment.id,
                instanceID: attachment.instanceID,
                reviewId: attachment.reviewId,
                order: attachment.order,
                originalFileName: attachment.originalFileName,
                mimeType: attachment.mimeType,
                byteCount: attachment.byteCount,
                sha256: attachment.sha256,
                createdAt: attachment.createdAt,
                updatedAt: attachment.updatedAt
            )
            records.append(record)
            manifestEntries.append(BackupPackageAttachmentManifest(
                id: record.id,
                fileName: assetFileName(for: record),
                byteCount: record.byteCount,
                sha256: record.sha256
            ))
        }

        let packageRecords = BackupPackageRecords(
            formatVersion: currentVersion,
            exportedAt: exportedAt,
            payload: payload,
            attachments: records
        )
        let recordsData = try encoded(packageRecords)
        let manifest = BackupPackageManifest(
            formatIdentifier: formatIdentifier,
            formatVersion: currentVersion,
            exportedAt: exportedAt,
            recordsFileName: recordsFileName,
            recordsByteCount: recordsData.count,
            recordsSHA256: sha256(recordsData),
            attachmentsDirectoryName: attachmentsDirectoryName,
            totalAttachmentBytes: records.reduce(0) { $0 + $1.byteCount },
            attachments: manifestEntries
        )
        return BackupPackageSource(manifest: manifest, records: packageRecords, ids: Set(byID.keys)) { id in
            guard let row = byID[id] else { throw BackupPackageError.missingAttachmentData(id) }
            if let photos { return try photos.read(row) }
            return row.data
        }
    }

    public static func write(_ contents: BackupPackageContents, to destinationURL: URL) throws {
        try validate(contents)
        let fileManager = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        let stagingURL = parent.appendingPathComponent(
            ".\(destinationURL.lastPathComponent).\(UUID().uuidString).staging",
            isDirectory: true
        )
        defer {
            try? fileManager.removeItem(at: stagingURL)
        }

        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            try fileManager.createDirectory(
                at: stagingURL.appendingPathComponent(attachmentsDirectoryName, isDirectory: true),
                withIntermediateDirectories: true
            )
            try encoded(contents.manifest).write(
                to: stagingURL.appendingPathComponent(manifestFileName),
                options: .atomic
            )
            try encoded(contents.records).write(
                to: stagingURL.appendingPathComponent(recordsFileName),
                options: .atomic
            )
            for entry in contents.manifest.attachments {
                guard let data = contents.attachmentData[entry.id] else {
                    throw BackupPackageError.missingAttachmentData(entry.id)
                }
                try data.write(
                    to: stagingURL
                        .appendingPathComponent(attachmentsDirectoryName, isDirectory: true)
                        .appendingPathComponent(entry.fileName),
                    options: .atomic
                )
            }

            _ = try read(from: stagingURL)
            if fileManager.fileExists(atPath: destinationURL.path) {
                _ = try fileManager.replaceItemAt(destinationURL, withItemAt: stagingURL)
            } else {
                try fileManager.moveItem(at: stagingURL, to: destinationURL)
            }
        } catch let error as BackupPackageError {
            throw error
        } catch {
            throw BackupPackageError.fileSystem(error.localizedDescription)
        }
    }

    public static func read(from packageURL: URL) throws -> BackupPackageContents {
        let values = try packageURL.resourceValues(
            forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        )
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw BackupPackageError.notDirectory
        }

        let rootURLs = try FileManager.default.contentsOfDirectory(
            at: packageURL,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        let expectedRootNames = Set([
            manifestFileName,
            recordsFileName,
            attachmentsDirectoryName
        ])
        for url in rootURLs where !expectedRootNames.contains(url.lastPathComponent) {
            throw BackupPackageError.unexpectedFile(url.lastPathComponent)
        }

        let manifestURL = packageURL.appendingPathComponent(manifestFileName)
        let manifestData = try metadataData(from: manifestURL)
        let manifest: BackupPackageManifest = try decoded(manifestData)
        guard manifest.formatIdentifier == formatIdentifier else {
            throw BackupPackageError.invalidFormatIdentifier(manifest.formatIdentifier)
        }
        guard supportedVersions.contains(manifest.formatVersion) else {
            throw BackupPackageError.unsupportedVersion(manifest.formatVersion)
        }
        guard manifest.recordsFileName == recordsFileName,
              manifest.attachmentsDirectoryName == attachmentsDirectoryName else {
            throw BackupPackageError.invalidFileName(
                "\(manifest.recordsFileName),\(manifest.attachmentsDirectoryName)"
            )
        }
        guard manifest.recordsByteCount > 0,
              manifest.recordsByteCount <= maximumMetadataSizeBytes,
              isSHA256(manifest.recordsSHA256),
              manifest.totalAttachmentBytes >= 0,
              manifest.totalAttachmentBytes <= maximumTotalAttachmentBytes else {
            throw BackupPackageError.invalidRecordMetadata(
                recordType: "Manifest",
                id: zeroUUID
            )
        }
        var earlyAttachmentIDs: Set<UUID> = []
        var earlyFileNames: Set<String> = []
        for entry in manifest.attachments {
            try validateAssetFileName(entry.fileName)
            guard earlyAttachmentIDs.insert(entry.id).inserted else {
                throw BackupPackageError.duplicateAttachmentID(entry.id)
            }
            guard earlyFileNames.insert(entry.fileName).inserted else {
                throw BackupPackageError.duplicateAttachmentFileName(entry.fileName)
            }
            guard entry.byteCount > 0,
                  entry.byteCount <= DiaryAttachmentService.maximumImageSizeBytes,
                  isSHA256(entry.sha256) else {
                throw BackupPackageError.invalidAttachmentMetadata(entry.id)
            }
        }

        let recordsURL = packageURL.appendingPathComponent(recordsFileName)
        let recordsData = try metadataData(from: recordsURL)
        guard recordsData.count == manifest.recordsByteCount else {
            throw BackupPackageError.recordsSizeMismatch
        }
        guard sha256(recordsData) == manifest.recordsSHA256 else {
            throw BackupPackageError.recordsChecksumMismatch
        }
        let records: BackupPackageRecords = try decoded(recordsData)
        let attachmentsURL = packageURL.appendingPathComponent(
            manifest.attachmentsDirectoryName,
            isDirectory: true
        )
        let attachmentsValues = try? attachmentsURL.resourceValues(
            forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        )
        guard attachmentsValues?.isDirectory == true,
              attachmentsValues?.isSymbolicLink != true else {
            throw BackupPackageError.missingFile(manifest.attachmentsDirectoryName)
        }

        let expectedNames = Set(manifest.attachments.map(\.fileName))
        let actualURLs = try FileManager.default.contentsOfDirectory(
            at: attachmentsURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        for url in actualURLs where !expectedNames.contains(url.lastPathComponent) {
            throw BackupPackageError.unexpectedFile(url.lastPathComponent)
        }

        var dataByID: [UUID: Data] = [:]
        var runningTotal = 0
        for entry in manifest.attachments {
            let url = attachmentsURL.appendingPathComponent(entry.fileName)
            let fileValues = try url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
            )
            guard fileValues.isRegularFile == true, fileValues.isSymbolicLink != true else {
                throw BackupPackageError.missingFile(entry.fileName)
            }
            let fileSize = fileValues.fileSize ?? 0
            guard fileSize == entry.byteCount else {
                throw BackupPackageError.attachmentSizeMismatch(entry.id)
            }
            let (nextTotal, didOverflow) = runningTotal.addingReportingOverflow(fileSize)
            guard !didOverflow else {
                throw BackupPackageError.packageTooLarge(
                    actualBytes: Int.max,
                    maximumBytes: maximumTotalAttachmentBytes
                )
            }
            runningTotal = nextTotal
            guard runningTotal <= maximumTotalAttachmentBytes else {
                throw BackupPackageError.packageTooLarge(
                    actualBytes: runningTotal,
                    maximumBytes: maximumTotalAttachmentBytes
                )
            }
            dataByID[entry.id] = try Data(contentsOf: url, options: [.mappedIfSafe])
        }

        let contents = BackupPackageContents(
            manifest: manifest,
            records: records,
            attachmentData: dataByID
        )
        try validate(contents)
        return contents
    }

    public static func validate(_ contents: BackupPackageContents) throws {
        try validateSource(BackupPackageSource(contents), maximumBytes: maximumTotalAttachmentBytes)
    }

    static func validatePhoto(_ data: Data, for record: BackupPackageAttachmentRecord) throws {
        guard data.count == record.byteCount else {
            throw BackupPackageError.attachmentSizeMismatch(record.id)
        }
        let metadata = try DiaryAttachmentService.inspectReusingSuccessfulDecode(data)
        guard metadata.mediaType.rawValue == record.mimeType else {
            throw BackupPackageError.invalidAttachmentMetadata(record.id)
        }
        guard metadata.sha256 == record.sha256 else {
            throw BackupPackageError.attachmentChecksumMismatch(record.id)
        }
    }

    /// Structure, reference, per-photo, order and checksum validation is shared
    /// by the original in-memory codec and the bounded, file-backed reader.
    static func validateSource(_ contents: BackupPackageSource, maximumBytes: Int) throws {
        guard contents.manifest.formatIdentifier == formatIdentifier else {
            throw BackupPackageError.invalidFormatIdentifier(contents.manifest.formatIdentifier)
        }
        guard supportedVersions.contains(contents.manifest.formatVersion) else {
            throw BackupPackageError.unsupportedVersion(contents.manifest.formatVersion)
        }
        guard supportedVersions.contains(contents.records.formatVersion) else {
            throw BackupPackageError.unsupportedVersion(contents.records.formatVersion)
        }
        guard contents.records.formatVersion == contents.manifest.formatVersion else {
            throw BackupPackageError.invalidRecordMetadata(
                recordType: "Manifest",
                id: zeroUUID
            )
        }
        guard contents.manifest.recordsFileName == recordsFileName,
              contents.manifest.attachmentsDirectoryName == attachmentsDirectoryName else {
            throw BackupPackageError.invalidFileName(
                "\(contents.manifest.recordsFileName),\(contents.manifest.attachmentsDirectoryName)"
            )
        }
        guard contents.manifest.recordsByteCount > 0,
              contents.manifest.recordsByteCount <= maximumMetadataSizeBytes,
              isSHA256(contents.manifest.recordsSHA256),
              contents.manifest.totalAttachmentBytes >= 0,
              contents.manifest.exportedAt.timeIntervalSinceReferenceDate.isFinite,
              contents.records.exportedAt.timeIntervalSinceReferenceDate.isFinite,
              contents.manifest.exportedAt == contents.records.exportedAt else {
            throw BackupPackageError.invalidRecordMetadata(
                recordType: "Manifest",
                id: zeroUUID
            )
        }
        if contents.records.formatVersion >= 11, contents.records.payload.backupVersion != 3 {
            throw BackupPackageError.invalidRecordMetadata(recordType: "SavedTaskLibrary", id: zeroUUID)
        }
        try BackupCodec.validate(contents.records.payload)
        if contents.records.formatVersion >= 6,
           contents.records.payload.taskCompletionActivities == nil {
            throw BackupPackageError.invalidRecordMetadata(
                recordType: "TaskCompletionActivity",
                id: zeroUUID
            )
        }
        if contents.records.formatVersion >= 7,
           contents.records.payload.taskProgressEvents == nil {
            throw BackupPackageError.invalidRecordMetadata(
                recordType: "TaskProgressEvent",
                id: zeroUUID
            )
        }
        if contents.records.formatVersion >= 9,
           contents.records.payload.focusSessions == nil {
            throw BackupPackageError.invalidRecordMetadata(
                recordType: "FocusSession",
                id: zeroUUID
            )
        }
        let legacyReferenceCount = (contents.records.payload.dailyReviews ?? []).reduce(0) {
            $0 + ($1.imageFileNames?.count ?? 0)
        } + (contents.records.payload.diaryBlocks ?? []).filter {
            $0.type == DiaryBlockType.image.rawValue || $0.imageFileName != nil
        }.count
        guard legacyReferenceCount == 0 else {
            throw BackupPackageError.unresolvedLegacyAttachments(legacyReferenceCount)
        }
        try validateRecordInstanceIDs(contents.records.payload)
        try validateInstanceIDs(
            contents.records.attachments.map { ($0.id, Optional($0.instanceID)) },
            recordType: "DiaryAttachment"
        )
        let canonicalRecordsData = try encoded(contents.records)
        guard canonicalRecordsData.count == contents.manifest.recordsByteCount else {
            throw BackupPackageError.recordsSizeMismatch
        }
        guard sha256(canonicalRecordsData) == contents.manifest.recordsSHA256 else {
            throw BackupPackageError.recordsChecksumMismatch
        }

        let reviewIDs = Set((contents.records.payload.dailyReviews ?? []).map(\.id))
        var recordIDs: Set<UUID> = []
        var manifestIDs: Set<UUID> = []
        var fileNames: Set<String> = []
        var totalBytes = 0
        for entry in contents.manifest.attachments {
            guard manifestIDs.insert(entry.id).inserted else {
                throw BackupPackageError.duplicateAttachmentID(entry.id)
            }
            guard fileNames.insert(entry.fileName).inserted else {
                throw BackupPackageError.duplicateAttachmentFileName(entry.fileName)
            }
            try validateAssetFileName(entry.fileName)
        }
        let manifestByID = Dictionary(
            uniqueKeysWithValues: contents.manifest.attachments.map { ($0.id, $0) }
        )

        var attachmentCountsByReview: [UUID: Int] = [:]
        for record in contents.records.attachments {
            guard recordIDs.insert(record.id).inserted else {
                throw BackupPackageError.duplicateAttachmentID(record.id)
            }
            guard reviewIDs.contains(record.reviewId) else {
                throw BackupPackageError.danglingReviewReference(record.reviewId)
            }
            guard record.order.isFinite,
                  record.byteCount > 0, record.byteCount <= DiaryAttachmentService.maximumImageSizeBytes,
                  isSHA256(record.sha256),
                  record.createdAt.timeIntervalSinceReferenceDate.isFinite,
                  record.updatedAt.timeIntervalSinceReferenceDate.isFinite,
                  DiaryAttachmentMediaType(rawValue: record.mimeType) != nil else {
                throw BackupPackageError.invalidAttachmentMetadata(record.id)
            }
            attachmentCountsByReview[record.reviewId, default: 0] += 1
            guard attachmentCountsByReview[record.reviewId, default: 0] <=
                    DiaryAttachmentService.maximumAttachmentCount else {
                throw BackupPackageError.invalidAttachmentMetadata(record.id)
            }
            try autoreleasepool {
                let data = try contents.load(record.id)
                try validatePhoto(data, for: record)
            }
            guard let entry = manifestByID[record.id],
                  entry.fileName == assetFileName(for: record),
                  entry.byteCount == record.byteCount else {
                throw BackupPackageError.invalidAttachmentMetadata(record.id)
            }
            guard entry.sha256 == record.sha256 else {
                throw BackupPackageError.attachmentChecksumMismatch(record.id)
            }
            let (nextTotal, didOverflow) = totalBytes.addingReportingOverflow(record.byteCount)
            guard !didOverflow else {
                throw BackupPackageError.packageTooLarge(
                    actualBytes: Int.max,
                    maximumBytes: maximumBytes
                )
            }
            totalBytes = nextTotal
        }

        for reviewAttachments in Dictionary(
            grouping: contents.records.attachments,
            by: \.reviewId
        ).values {
            let ordered = reviewAttachments.sorted {
                if $0.order != $1.order { return $0.order < $1.order }
                return $0.instanceID.uuidString < $1.instanceID.uuidString
            }
            for (index, record) in ordered.enumerated()
            where record.order != Double(index) * 100 {
                throw BackupPackageError.invalidAttachmentMetadata(record.id)
            }
        }

        guard recordIDs == manifestIDs,
              recordIDs == contents.ids else {
            let missingID = recordIDs.symmetricDifference(manifestIDs)
                .union(recordIDs.symmetricDifference(contents.ids))
                .sorted { $0.uuidString < $1.uuidString }
                .first ?? UUID()
            throw BackupPackageError.missingAttachmentData(missingID)
        }
        guard totalBytes == contents.manifest.totalAttachmentBytes else {
            throw BackupPackageError.packageTooLarge(
                actualBytes: totalBytes,
                maximumBytes: contents.manifest.totalAttachmentBytes
            )
        }
        guard totalBytes <= maximumBytes else {
            throw BackupPackageError.packageTooLarge(
                actualBytes: totalBytes,
                maximumBytes: maximumBytes
            )
        }
    }
}

@available(watchOS 11, *)
extension BackupPackageCodec {
    static func validateFinalAttachmentCounts(context: ModelContext) throws {
        do {
            try DiaryAttachmentService.validateActiveAttachmentCounts(in: context)
        } catch DiaryAttachmentServiceError.tooManyAttachments(let actual, let maximum) {
            throw BackupPackageError.tooManyAttachments(actual: actual, maximum: maximum)
        }
    }
}

@available(watchOS 11, *)
extension BackupPackageCodec {
    static let zeroUUID = UUID(
        uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    )

    static func isSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (97...102).contains(byte)
        }
    }

    static func validateRecordInstanceIDs(_ payload: BackupPayload) throws {
        try validateInstanceIDs(
            payload.tasks.map { ($0.id, $0.instanceID) },
            recordType: "Task"
        )
        try validateInstanceIDs(
            (payload.taskChecklistItems ?? []).map { ($0.id, $0.instanceID) },
            recordType: "TaskChecklistItem"
        )
        try validateInstanceIDs(
            payload.calendarEvents.map { ($0.id, $0.instanceID) },
            recordType: "CalendarEvent"
        )
        try validateInstanceIDs(
            payload.taskTemplates.map { ($0.id, $0.instanceID) },
            recordType: "TaskTemplate"
        )
        try validateInstanceIDs(
            payload.taskTemplateItems.map { ($0.id, $0.instanceID) },
            recordType: "TaskTemplateItem"
        )
        try validateInstanceIDs(
            (payload.templatePlacements ?? []).map { ($0.id, $0.instanceID) },
            recordType: "TemplatePlacement"
        )
        try validateInstanceIDs(
            (payload.dailyReviews ?? []).map { ($0.id, $0.instanceID) },
            recordType: "DailyReview"
        )
        try validateInstanceIDs(
            (payload.diaryBlocks ?? []).map { ($0.id, $0.instanceID) },
            recordType: "DiaryBlock"
        )
        try validateInstanceIDs(
            (payload.memos ?? []).map { ($0.id, $0.instanceID) },
            recordType: "Memo"
        )
        try validateInstanceIDs(
            (payload.memoDrawings ?? []).map { ($0.id, $0.instanceID) },
            recordType: "MemoDrawing"
        )
        try validateInstanceIDs(
            (payload.memoChecklistItems ?? []).map { ($0.id, $0.instanceID) },
            recordType: "MemoChecklistItem"
        )
        try validateInstanceIDs(
            (payload.taskCompletionActivities ?? []).map {
                ($0.id, Optional($0.instanceID))
            },
            recordType: "TaskCompletionActivity"
        )
        try validateInstanceIDs(
            (payload.taskProgressEvents ?? []).map {
                ($0.id, Optional($0.instanceID))
            },
            recordType: "TaskProgressEvent"
        )
        try validateInstanceIDs(
            (payload.focusSessions ?? []).map {
                ($0.id, Optional($0.instanceID))
            },
            recordType: "FocusSession"
        )

        for item in payload.taskTemplateItems {
            guard let createdAt = item.createdAt,
                  let updatedAt = item.updatedAt,
                  createdAt.timeIntervalSinceReferenceDate.isFinite,
                  updatedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw BackupPackageError.invalidRecordMetadata(
                    recordType: "TaskTemplateItem",
                    id: item.id
                )
            }
        }
    }

    static func validateInstanceIDs(
        _ records: [(id: UUID, instanceID: UUID?)],
        recordType: String
    ) throws {
        var seen: Set<UUID> = []
        for record in records {
            guard let instanceID = record.instanceID else {
                throw BackupPackageError.invalidRecordMetadata(
                    recordType: recordType,
                    id: record.id
                )
            }
            guard seen.insert(instanceID).inserted else {
                throw BackupPackageError.duplicateInstanceID(
                    recordType: recordType,
                    instanceID: instanceID
                )
            }
        }
    }

    static func assetFileName(for record: BackupPackageAttachmentRecord) -> String {
        let fileExtension = DiaryAttachmentMediaType(rawValue: record.mimeType)?
            .preferredFileExtension ?? "bin"
        return "\(record.id.uuidString.lowercased()).\(fileExtension)"
    }

    static func validateAssetFileName(_ fileName: String) throws {
        guard fileName == URL(fileURLWithPath: fileName).lastPathComponent,
              !fileName.hasPrefix("."),
              !fileName.contains("/"),
              !fileName.contains("\\"),
              fileName.utf8.count <= 255 else {
            throw BackupPackageError.invalidFileName(fileName)
        }
    }

    static func encoded<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    static func metadataData(from url: URL, maximumBytes: Int = maximumMetadataSizeBytes) throws -> Data {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw BackupPackageError.missingFile(url.lastPathComponent)
        }
        let values = try url.resourceValues(
            forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        )
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw BackupPackageError.missingFile(url.lastPathComponent)
        }
        let size = values.fileSize ?? 0
        guard size <= maximumBytes else {
            throw BackupPackageError.metadataTooLarge(
                fileName: url.lastPathComponent,
                actualBytes: size,
                maximumBytes: maximumBytes
            )
        }
        return try Data(contentsOf: url)
    }

    static func decoded<Value: Decodable>(_ data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(Value.self, from: data)
        } catch {
            throw BackupPackageError.invalidMetadataEncoding
        }
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Non-Sendable by design. File handles and live SwiftData models stay on the
/// current executor. At most one photo is requested per validation/write step.
@available(watchOS 11, *)
struct BackupPackageSource {
    let manifest: BackupPackageManifest
    let records: BackupPackageRecords
    let ids: Set<UUID>
    let load: (UUID) throws -> Data
    let mapDecryptedPhotos: Bool

    func storageBytes(_ bytes: Data) throws -> Data {
        try mapDecryptedPhotos ? BackupPhotoStorage.mappedCopy(bytes) : bytes
    }

    init(manifest: BackupPackageManifest, records: BackupPackageRecords, ids: Set<UUID>,
         mapDecryptedPhotos: Bool = false, load: @escaping (UUID) throws -> Data) {
        self.manifest = manifest
        self.records = records
        self.ids = ids
        self.mapDecryptedPhotos = mapDecryptedPhotos
        self.load = load
    }

    init(_ contents: BackupPackageContents) {
        self.init(manifest: contents.manifest, records: contents.records,
                  ids: Set(contents.attachmentData.keys)) { id in
            guard let data = contents.attachmentData[id] else {
                throw BackupPackageError.missingAttachmentData(id)
            }
            return data
        }
    }
}

/// The in-memory codec may contain pending edits. Only a fresh transfer
/// worker uses this saved-data path. Avoid pinning every external blob in the
/// long-lived reconciliation context; each short-lived reader owns one photo.
/// Inserts and updates in the current merge always use their staged bytes.
@available(watchOS 11, *)
final class SavedBackupPhotos {
    private let container: ModelContainer
    private var verified: [PersistentIdentifier: DiaryAttachmentMetadata] = [:]
    private var changed: Set<PersistentIdentifier> = []

    func markStaged(_ row: DiaryAttachment) {
        let key = row.persistentModelID
        changed.insert(key)
        verified.removeValue(forKey: key)
    }

    init(container: ModelContainer) { self.container = container }

    var metadataDescriptor: FetchDescriptor<DiaryAttachment> {
        var descriptor = FetchDescriptor<DiaryAttachment>()
        descriptor.propertiesToFetch = [
            \.id, \.instanceID, \.reviewId, \.order, \.originalFileName, \.mimeType,
            \.byteCount, \.sha256, \.createdAt, \.updatedAt, \.supersededAt
        ]
        return descriptor
    }

    func read(_ row: DiaryAttachment) throws -> Data {
        try Swift.Task.checkCancellation()
        let key = row.persistentModelID
        if changed.contains(key) { return row.data }
        let reader = ModelContext(container)
        reader.autosaveEnabled = false
        var descriptor = FetchDescriptor<DiaryAttachment>(predicate: #Predicate { $0.persistentModelID == key })
        descriptor.fetchLimit = 1
        guard let saved = try reader.fetch(descriptor).first, saved.id == row.id, saved.instanceID == row.instanceID else {
            throw BackupTransferError.changed
        }
        return saved.data
    }

    func inspect(_ row: DiaryAttachment) throws -> DiaryAttachmentMetadata {
        if let cached = verified[row.persistentModelID] { return cached }
        let metadata = try DiaryAttachmentService.inspectReusingSuccessfulDecode(read(row))
        verified[row.persistentModelID] = metadata
        return metadata
    }
}
