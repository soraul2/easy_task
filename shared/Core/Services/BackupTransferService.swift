import Darwin
import Foundation
import SwiftData

@available(watchOS 11, *)
public enum BackupPhotoChoice: Sendable, Hashable {
    case originals
    case exclude
}

/// User consent belongs to one specific timer revision. The terminal record is
/// part of the import transaction. The timer file is cleared only after commit.
@available(watchOS 11, *)
public struct BackupFocusAuthorization: Sendable {
    fileprivate let snapshot: FocusActiveSessionSnapshot?
    private let directoryURL: URL?

    public init(confirmed snapshot: FocusActiveSessionSnapshot?, directoryURL: URL? = nil) {
        self.snapshot = snapshot
        self.directoryURL = directoryURL
    }

    fileprivate func validate() throws {
        guard let snapshot else {
            try FocusSessionService.requireNoActiveSessionForBackupImport(directoryURL: directoryURL)
            return
        }
        let current = try FocusSessionService.activeSnapshot(directoryURL: directoryURL)
        guard current?.sessionID == snapshot.sessionID, current?.revision == snapshot.revision else {
            throw FocusSessionServiceError.staleCommand
        }
    }

    @MainActor
    fileprivate func finish() throws {
        guard snapshot != nil else { return }
        try validate()
        try FocusActiveSessionStore.clear(directoryURL: directoryURL)
    }
}

@available(watchOS 11, *)
public struct BackupTransferResult: Sendable {
    public let report: BackupPackageMergeReport
    public let legacyImageNames: [String]?
    public private(set) var needsRefresh = false
    public fileprivate(set) var needsFocusReview = false

    fileprivate mutating func failedToReload() { needsRefresh = true }

    public var message: String {
        let records = report.insertedRecords + report.updatedRecords
        if needsFocusReview {
            return "백업을 병합했지만 타이머가 변경되었거나 종료하지 못했습니다. 진행 중인 타이머를 확인해 주세요."
        }
        if needsRefresh {
            return "백업을 저장했지만 화면을 갱신하지 못했습니다. 앱을 다시 열어 확인해 주세요."
        }
        if let legacyImageNames {
            return "JSON 백업을 병합했습니다. 데이터 \(records)건 반영 · 이미지 원본 미포함 \(legacyImageNames.count)개"
        }
        let images = report.insertedAttachments + report.updatedAttachments
        return "백업을 병합했습니다. 데이터 \(records)건, 이미지 \(images)건 반영"
    }
}

@MainActor
@available(watchOS 11, *)
public enum BackupTransferService {
    public static func estimate(in context: ModelContext) async throws -> BackupSizeEstimate {
        try await perform(in: context) { worker, _ in
            try await worker.estimate()
        }
    }

    @discardableResult
    public static func export(
        from context: ModelContext, to url: URL, photos: BackupPhotoChoice,
        password: BackupPassword? = nil
    ) async throws -> BackupSizeEstimate {
        try await export(from: context, to: url, photos: photos, password: password, policy: .init())
    }

    @discardableResult
    static func export(
        from context: ModelContext, to url: URL, photos: BackupPhotoChoice,
        password: BackupPassword? = nil, policy: BackupTransferPolicy
    ) async throws -> BackupSizeEstimate {
        try await perform(in: context) { worker, check in
            try await worker.write(to: url, photos: photos, password: password, policy: policy, check: check)
        }
    }

    public static func restore(
        from url: URL, into context: ModelContext, password: BackupPassword? = nil,
        focus: BackupFocusAuthorization? = nil,
        beforeCommit: @escaping @MainActor @Sendable () throws -> Void = {}
    ) async throws -> BackupTransferResult {
        try await restore(from: url, into: context, password: password, focus: focus,
                          policy: .init(), beforeCommit: beforeCommit)
    }

    static func restore(
        from url: URL, into context: ModelContext, password: BackupPassword? = nil,
        focus: BackupFocusAuthorization? = nil, policy: BackupTransferPolicy,
        beforeCommit: @escaping @MainActor @Sendable () throws -> Void = {}
    ) async throws -> BackupTransferResult {
        let saved = try await perform(in: context) { worker, check in
            try await worker.restore(from: url, password: password, focus: focus, policy: policy, check: {
                try beforeCommit()
                try check()
            })
        }
        // An already committed import must never be reported as cancelled.
        // Registered rows are refreshed on a best-effort basis, then all
        // queries are notified, including those with newly inserted rows.
        var result = saved.result
        do { try focus?.finish() }
        catch { result.needsFocusReview = true }
        do { try saved.refresh.reload(in: context) }
        catch { result.failedToReload() }
        PersistenceCommandService.publishExternalSave(in: context)
        return result
    }

    private static func perform<Result: Sendable>(
        in context: ModelContext,
        operation: @escaping @Sendable (BackupTransferWorker, @escaping BackupOwnerCheck) async throws -> Result
    ) async throws -> Result {
        try Swift.Task.checkCancellation()
        guard !context.hasChanges else { throw BackupTransferError.unsaved }
        let owner: BackupOwnerCheck = {
            guard !context.hasChanges else { throw BackupTransferError.changed }
        }
        let container = context.container
        let job = Swift.Task.detached(priority: .userInitiated) {
            let worker = BackupTransferWorker(modelContainer: container)
            return try await operation(worker, owner)
        }
        do {
            return try await withTaskCancellationHandler {
                try await job.value
            } onCancel: {
                job.cancel()
            }
        } catch {
            let cause = error as NSError
            if cause.domain == NSCocoaErrorDomain && cause.code == NSFileWriteOutOfSpaceError ||
                cause.domain == NSPOSIXErrorDomain && cause.code == ENOSPC {
                throw BackupTransferError.outOfSpace
            }
            throw error
        }
    }
}

private typealias BackupOwnerCheck = @MainActor @Sendable () throws -> Void

@ModelActor
@available(watchOS 11, *)
private actor BackupTransferWorker {
    struct Saved: Sendable {
        let result: BackupTransferResult
        let refresh: ImportRegisteredChanges
    }

    func estimate() throws -> BackupSizeEstimate {
        modelContext.autosaveEnabled = false
        let revision = ImportStoreRevision(container: modelContainer)
        var descriptor = FetchDescriptor<DiaryAttachment>(
            predicate: #Predicate { $0.supersededAt == nil },
            sortBy: [SortDescriptor(\.reviewId), SortDescriptor(\.order), SortDescriptor(\.instanceID)]
        )
        descriptor.propertiesToFetch = [\.byteCount, \.id, \.reviewId, \.order, \.instanceID]
        descriptor.fetchLimit = 100
        var sizes: [Int] = []
        while true {
            try Swift.Task.checkCancellation()
            descriptor.fetchOffset = sizes.count
            let batch = try modelContext.fetch(descriptor)
            for row in batch {
                sizes.append(row.byteCount > 0 ? row.byteCount : row.data.count)
            }
            if batch.count < 100 { break }
        }
        guard revision.isCurrent else { throw BackupTransferError.changed }
        return try BackupSizeEstimate(sizes: sizes)
    }

    func write(
        to url: URL, photos: BackupPhotoChoice, password: BackupPassword?,
        policy: BackupTransferPolicy, check: BackupOwnerCheck
    ) async throws -> BackupSizeEstimate {
        try Swift.Task.checkCancellation()
        modelContext.autosaveEnabled = false
        let revision = ImportStoreRevision(container: modelContainer)
        defer { modelContext.rollback() }
        let source = try BackupPackageCodec.exportSource(
            context: modelContext, exportedAt: Date(), includePhotos: photos == .originals,
            saveRepairs: false, isCancelled: { Swift.Task.isCancelled }
        )
        let destination = try BackupDestination(url: url)
        defer { destination.cleanup() }
        let protection = try password.map { try BackupProtection(password: $0) }
        let archive = BackupArchive(root: destination.staging, policy: policy, protection: protection)
        let estimate = try archive.write(source)
        try await check()
        try policy.check(.publishing)
        guard revision.isCurrent else { throw BackupTransferError.changed }
        try destination.publish()
        return estimate
    }

    func restore(
        from url: URL, password: BackupPassword?, focus: BackupFocusAuthorization?,
        policy: BackupTransferPolicy, check: BackupOwnerCheck
    ) async throws -> Saved {
        try Swift.Task.checkCancellation()
        modelContext.autosaveEnabled = false
        let revision = ImportStoreRevision(container: modelContainer, excluding: modelContext)
        let source: BackupPackageSource?
        let payload: BackupPayload
        let legacyNames: [String]?
        if url.pathExtension.lowercased() == "json" {
            guard password == nil else { throw BackupProtectionError.invalidEnvelope }
            let data = try BackupPackageCodec.metadataData(from: url)
            payload = try BackupPackageCodec.normalizedLegacyPayload(BackupCodec.decode(data))
            try BackupCodec.validate(payload)
            let names = (payload.dailyReviews ?? []).flatMap { $0.imageFileNames ?? [] }
            legacyNames = Array(Set(names + (payload.diaryBlocks ?? []).compactMap(\.imageFileName))).sorted()
            source = nil
        } else {
            let package = try BackupArchive.open(root: url, policy: policy, password: password).read()
            payload = package.records.payload
            source = package
            legacyNames = nil
        }
        try Swift.Task.checkCancellation()
        guard revision.isCurrent else { throw BackupTransferError.changed }
        do {
            let report = try BackupPackageCodec.stageMerge(
                payload: payload, package: source, in: modelContext,
                savedPhotos: SavedBackupPhotos(container: modelContainer)
            )
            if let snapshot = focus?.snapshot, snapshot.phase == .focus {
                try FocusSessionService.stageInterruption(snapshot, in: modelContext)
            }
            let refresh = ImportRegisteredChanges(changed: modelContext.changedModelsArray)
            try await check()
            try policy.check(.saving)
            try focus?.validate()
            try Swift.Task.checkCancellation()
            guard revision.isCurrent else { throw BackupTransferError.changed }
            if modelContext.hasChanges { try modelContext.save() }
            return Saved(result: .init(report: report, legacyImageNames: legacyNames), refresh: refresh)
        } catch {
            modelContext.rollback()
            throw error
        }
    }
}

/// Stage on the destination volume. A single atomic rename publishes the
/// verified package. An interrupted write never unlinks an earlier backup.
@available(watchOS 11, *)
private struct BackupDestination {
    let url: URL
    let staging: URL
    private let workspace: URL

    init(url: URL) throws {
        let files = FileManager.default
        self.url = url
        guard url.isFileURL, url.pathExtension.lowercased() == "easytaskbackup" else {
            throw BackupTransferError.invalidDestination
        }
        workspace = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                  appropriateFor: url, create: true)
        staging = workspace.appendingPathComponent("new.easytaskbackup", isDirectory: true)
        do {
            try files.createDirectory(at: staging, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
        } catch {
            try? files.removeItem(at: workspace)
            throw error
        }
    }

    func publish() throws {
        let exists = FileManager.default.fileExists(atPath: url.path)
        if exists {
            let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else {
                throw BackupTransferError.invalidDestination
            }
        }
        let flags = exists ? UInt32(RENAME_SWAP) : UInt32(RENAME_EXCL)
        try Swift.Task.checkCancellation()
        try staging.withUnsafeFileSystemRepresentation { from in
            try url.withUnsafeFileSystemRepresentation { to in
                guard let from, let to else { throw BackupTransferError.invalidDestination }
                guard renamex_np(from, to, flags) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
        }
    }

    func cleanup() { try? FileManager.default.removeItem(at: workspace) }
}
