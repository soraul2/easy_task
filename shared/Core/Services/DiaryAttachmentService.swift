import CryptoKit
import Foundation
import ImageIO
import SwiftData
import Synchronization

@available(watchOS 11, *)
public enum DiaryAttachmentMediaType: String, Codable, CaseIterable, Sendable {
    case jpeg = "image/jpeg"
    case png = "image/png"
    case heic = "image/heic"

    public var preferredFileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .heic: "heic"
        }
    }
}

@available(watchOS 11, *)
public struct DiaryAttachmentDraft: Equatable, Sendable {
    public var id: UUID?
    public var instanceID: UUID?
    public var data: Data
    public var originalFileName: String?

    public init(
        id: UUID? = nil,
        instanceID: UUID? = nil,
        data: Data,
        originalFileName: String? = nil
    ) {
        self.id = id
        self.instanceID = instanceID
        self.data = data
        self.originalFileName = originalFileName
    }

    public init(attachment: DiaryAttachment) {
        id = attachment.id
        instanceID = attachment.instanceID
        data = attachment.data
        originalFileName = attachment.originalFileName
    }
}

/// A value snapshot of what a composer actually loaded. It must not be rebuilt
/// from live models while the user is editing, including after a failed save.
@available(watchOS 11, *)
public struct DiaryReviewEditingBaseline: Equatable, Sendable {
    public let dayKey: String
    fileprivate let reviewID: UUID?
    fileprivate let reviewInstanceID: UUID?
    fileprivate let title: String
    fileprivate let content: String
    fileprivate let imageFileNames: [String]
    fileprivate let blocks: [Block]
    fileprivate let attachments: [Attachment]
    fileprivate let unresolvedLegacyImageFileNames: [String]

    @MainActor
    public init(
        review: DailyReview?,
        dayKey: String,
        blocks: [DiaryBlock] = [],
        attachments: [DiaryAttachment] = []
    ) {
        self.dayKey = dayKey
        reviewID = review?.id
        reviewInstanceID = review?.instanceID
        title = review?.title ?? ""
        content = review?.content ?? ""
        imageFileNames = review?.imageFileNames ?? []
        self.blocks = review.map { Self.blockValues(for: $0.id, in: blocks) } ?? []
        self.attachments = review.map { review in
            DiaryAttachmentService.activeAttachments(for: review.id, in: attachments)
                .map { Attachment($0) }
        } ?? []
        unresolvedLegacyImageFileNames = review.map {
            DiaryAttachmentService.unresolvedLegacyImageFileNames(
                for: $0, blocks: blocks, attachments: attachments
            )
        } ?? []
    }

    fileprivate struct Block: Equatable, Sendable {
        let type: String
        let text: String
        let imageFileName: String?
        let order: Double
    }

    fileprivate struct Attachment: Equatable, Sendable {
        let draft: DiaryAttachmentDraft
        let order: Double
        let mimeType: String
        let byteCount: Int
        let sha256: String

        @MainActor
        init(_ attachment: DiaryAttachment) {
            draft = DiaryAttachmentDraft(attachment: attachment)
            order = attachment.order
            mimeType = attachment.mimeType
            byteCount = attachment.byteCount
            sha256 = attachment.sha256
        }
    }

    @MainActor
    fileprivate static func blockValues(for reviewID: UUID, in blocks: [DiaryBlock]) -> [Block] {
        blocks.filter { $0.reviewId == reviewID && $0.supersededAt == nil }
            .sorted {
                if $0.order != $1.order { return $0.order < $1.order }
                return $0.instanceID.uuidString < $1.instanceID.uuidString
            }
            .map { Block(type: $0.type, text: $0.text, imageFileName: $0.imageFileName, order: $0.order) }
    }
}

@available(watchOS 11, *)
public struct DiaryAttachmentMetadata: Equatable, Sendable {
    public var mediaType: DiaryAttachmentMediaType
    public var byteCount: Int
    public var sha256: String

    public init(mediaType: DiaryAttachmentMediaType, byteCount: Int, sha256: String) {
        self.mediaType = mediaType
        self.byteCount = byteCount
        self.sha256 = sha256
    }
}

@available(watchOS 11, *)
public enum DiaryAttachmentServiceError: LocalizedError, Equatable {
    case emptyData
    case fileTooLarge(actualBytes: Int, maximumBytes: Int)
    case unsupportedImageFormat
    case tooManyAttachments(actual: Int, maximum: Int)
    case invalidReviewID(UUID)
    case invalidAttachmentIdentity(UUID)
    case duplicateAttachmentIdentity(UUID)
    case editingConflict
    case saveFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyData:
            return "빈 이미지는 첨부할 수 없습니다."
        case .fileTooLarge(let actualBytes, let maximumBytes):
            return "이미지 파일이 너무 큽니다. size=\(actualBytes), max=\(maximumBytes)"
        case .unsupportedImageFormat:
            return "JPEG, PNG, HEIC 이미지만 첨부할 수 있습니다."
        case .tooManyAttachments(let actual, let maximum):
            return "이미지는 최대 \(maximum)개까지 첨부할 수 있습니다. count=\(actual)"
        case .invalidReviewID(let reviewID):
            return "첨부 대상 회고를 찾을 수 없습니다. reviewID=\(reviewID)"
        case .invalidAttachmentIdentity(let id):
            return "기존 첨부의 식별자가 올바르지 않습니다. id=\(id)"
        case .duplicateAttachmentIdentity(let id):
            return "같은 첨부가 초안에 두 번 포함됐습니다. id=\(id)"
        case .editingConflict:
            return "다른 곳에서 회고가 변경되어 저장을 멈췄어요. 입력한 내용과 사진은 이 화면에 그대로 남아 있어요."
        case .saveFailed(let description):
            return "이미지 첨부를 저장하지 못했습니다. \(description)"
        }
    }
}

@available(watchOS 11, *)
public enum DiaryAttachmentService {
    public static let maximumAttachmentCount = 10
    public static let maximumImageSizeBytes = DiaryImageFileStore.maximumImageSizeBytes
    static let validationThumbnailMaxPixelSize = 32

    private static let decodedDigests = Mutex(Set<SHA256.Digest>())
    private static let decodedDigestLimit = 1_024

    public static func inspect(_ data: Data) throws -> DiaryAttachmentMetadata {
        try inspect(data, reusingSuccessfulDecode: false)
    }

    static func inspectReusingSuccessfulDecode(_ data: Data) throws -> DiaryAttachmentMetadata {
        try inspect(data, reusingSuccessfulDecode: true)
    }

    private static func inspect(
        _ data: Data, reusingSuccessfulDecode: Bool
    ) throws -> DiaryAttachmentMetadata {
        guard !data.isEmpty else {
            throw DiaryAttachmentServiceError.emptyData
        }
        guard data.count <= maximumImageSizeBytes else {
            throw DiaryAttachmentServiceError.fileTooLarge(
                actualBytes: data.count,
                maximumBytes: maximumImageSizeBytes
            )
        }
        guard let mediaType = detectedMediaType(in: data) else {
            throw DiaryAttachmentServiceError.unsupportedImageFormat
        }
        // Only a digest computed from the current bytes can match a positive
        // result. Imported file metadata is not evidence of a successful decode.
        let digest = reusingSuccessfulDecode ? SHA256.hash(data: data) : nil
        let alreadyDecoded = digest.map { value in
            decodedDigests.withLock { $0.contains(value) }
        } ?? false
        if !alreadyDecoded {
            guard isDecodableImage(data) else {
                throw DiaryAttachmentServiceError.unsupportedImageFormat
            }
            if let digest {
                decodedDigests.withLock { values in
                    guard !values.contains(digest) else { return }
                    if values.count == decodedDigestLimit { values.removeFirst() }
                    values.insert(digest)
                }
            }
        }

        return DiaryAttachmentMetadata(
            mediaType: mediaType,
            byteCount: data.count,
            sha256: (digest ?? SHA256.hash(data: data)).map { String(format: "%02x", $0) }.joined()
        )
    }

    public static func activeAttachments(
        for reviewID: UUID,
        in attachments: [DiaryAttachment]
    ) -> [DiaryAttachment] {
        attachments
            .filter { $0.reviewId == reviewID && $0.supersededAt == nil }
            .sorted {
                if $0.order != $1.order { return $0.order < $1.order }
                return $0.instanceID.uuidString < $1.instanceID.uuidString
            }
    }

    public static func unresolvedLegacyImageFileNames(
        for review: DailyReview,
        blocks: [DiaryBlock],
        attachments: [DiaryAttachment]
    ) -> [String] {
        let imageBlocks = blocks
            .filter {
                $0.reviewId == review.id &&
                    $0.supersededAt == nil &&
                    $0.type == DiaryBlockType.image.rawValue &&
                    $0.imageFileName != nil
            }
            .sorted {
                if $0.order != $1.order { return $0.order < $1.order }
                return $0.instanceID.uuidString < $1.instanceID.uuidString
            }
        let activeAttachmentIDs = Set(
            activeAttachments(for: review.id, in: attachments).map(\.id)
        )
        return legacyCandidates(
            reviewFileNames: review.imageFileNames,
            imageBlocks: imageBlocks
        ).compactMap { candidate in
            let attachmentID = stableLegacyAttachmentID(
                reviewID: review.id,
                fileName: candidate.fileName,
                occurrence: candidate.occurrence
            )
            return activeAttachmentIDs.contains(attachmentID) ? nil : candidate.fileName
        }
    }

    public static func validateActiveAttachmentCounts(in context: ModelContext) throws {
        var descriptor = FetchDescriptor<DiaryAttachment>()
        descriptor.propertiesToFetch = [\.reviewId, \.supersededAt]
        let activeAttachments = try context.fetch(descriptor).filter { $0.supersededAt == nil }
        let countsByReview = Dictionary(grouping: activeAttachments, by: \.reviewId)
        if let overflow = countsByReview.values.first(where: {
            $0.count > maximumAttachmentCount
        }) {
            throw DiaryAttachmentServiceError.tooManyAttachments(
                actual: overflow.count,
                maximum: maximumAttachmentCount
            )
        }
    }

    @MainActor
    @discardableResult
    public static func replaceAttachments(
        for review: DailyReview,
        with drafts: [DiaryAttachmentDraft],
        in context: ModelContext,
        now: Date = Date()
    ) throws -> [DiaryAttachment] {
        guard drafts.count <= maximumAttachmentCount else {
            throw DiaryAttachmentServiceError.tooManyAttachments(
                actual: drafts.count,
                maximum: maximumAttachmentCount
            )
        }

        let prepared = try drafts.map { draft in
            (draft, try inspect(draft.data))
        }
        let activeReviewExists = try context.fetch(
            BoundedQueryService.dailyReviewDescriptor(id: review.id)
        ).first != nil
        guard activeReviewExists else {
            throw DiaryAttachmentServiceError.invalidReviewID(review.id)
        }

        let existing = try context.fetch(
            BoundedQueryService.diaryAttachmentsDescriptor(reviewID: review.id)
        )
        var existingByID: [UUID: DiaryAttachment] = [:]
        for attachment in existing {
            guard existingByID[attachment.id] == nil else {
                throw DiaryAttachmentServiceError.duplicateAttachmentIdentity(attachment.id)
            }
            existingByID[attachment.id] = attachment
        }
        var retainedIDs: Set<UUID> = []
        for draft in drafts {
            guard let id = draft.id else {
                if let instanceID = draft.instanceID {
                    throw DiaryAttachmentServiceError.invalidAttachmentIdentity(instanceID)
                }
                continue
            }
            guard retainedIDs.insert(id).inserted else {
                throw DiaryAttachmentServiceError.duplicateAttachmentIdentity(id)
            }
            guard let attachment = existingByID[id],
                  let instanceID = draft.instanceID,
                  attachment.instanceID == instanceID else {
                throw DiaryAttachmentServiceError.invalidAttachmentIdentity(id)
            }
        }

        let removed = existing.filter { !retainedIDs.contains($0.id) }
        if !removed.isEmpty {
            let reviewID = review.id
            let removedIDs = removed.map(\.id)
            let hidden = try context.fetch(FetchDescriptor<DiaryAttachment>(
                predicate: #Predicate {
                    $0.reviewId == reviewID && $0.supersededAt != nil && removedIDs.contains($0.id)
                }
            ))
            DataIntegrityService.markRemovedDuplicates(of: removed, among: hidden, at: now)
        }

        let resolved = prepared.enumerated().map { index, value in
            let (draft, metadata) = value
            if let id = draft.id, let attachment = existingByID[id] {
                let order = Double(index) * 100
                let originalFileName = normalizedFileName(draft.originalFileName)
                let changed = attachment.order != order ||
                    attachment.originalFileName != originalFileName ||
                    attachment.mimeType != metadata.mediaType.rawValue ||
                    attachment.byteCount != metadata.byteCount ||
                    attachment.sha256 != metadata.sha256 ||
                    attachment.data != draft.data
                attachment.order = order
                attachment.originalFileName = originalFileName
                attachment.mimeType = metadata.mediaType.rawValue
                attachment.byteCount = metadata.byteCount
                attachment.sha256 = metadata.sha256
                attachment.data = draft.data
                if changed {
                    attachment.updatedAt = now
                }
                return attachment
            }
            let attachment = DiaryAttachment(
                reviewId: review.id,
                order: Double(index) * 100,
                originalFileName: normalizedFileName(draft.originalFileName),
                mimeType: metadata.mediaType.rawValue,
                byteCount: metadata.byteCount,
                sha256: metadata.sha256,
                data: draft.data,
                createdAt: now,
                updatedAt: now
            )
            context.insert(attachment)
            return attachment
        }
        for attachment in removed {
            context.delete(attachment)
        }
        review.updatedAt = now
        return resolved
    }

    @MainActor
    @discardableResult
    public static func saveReview(
        review existingReview: DailyReview?,
        dayKey: String,
        title: String = "",
        content: String,
        attachments drafts: [DiaryAttachmentDraft],
        in context: ModelContext,
        forceCreate: Bool = false,
        now: Date = Date()
    ) throws -> DailyReview? {
        guard drafts.count <= maximumAttachmentCount else {
            throw DiaryAttachmentServiceError.tooManyAttachments(
                actual: drafts.count,
                maximum: maximumAttachmentCount
            )
        }
        _ = try drafts.map { try inspect($0.data) }

        // Save pending edits as a rollback point before this review transaction starts.
        try context.save()
        do {
            guard let review = DailyReviewService.save(
                review: existingReview,
                dayKey: dayKey,
                title: title,
                content: content,
                imageFileNames: [],
                in: context,
                forceCreate: forceCreate || !drafts.isEmpty,
                now: now
            ) else {
                return nil
            }
            _ = try replaceAttachments(
                for: review,
                with: drafts,
                in: context,
                now: now
            )
            try context.save()
            return review
        } catch {
            context.rollback()
            if let serviceError = error as? DiaryAttachmentServiceError {
                throw serviceError
            }
            throw DiaryAttachmentServiceError.saveFailed(error.localizedDescription)
        }
    }

    /// Saves a composer without treating its original attachment list as the
    /// complete current collection. Only omissions from that baseline delete
    /// photos; photos received since loading are retained. Conflicting changes
    /// to a loaded record stop the whole command before any draft is applied.
    @MainActor
    @discardableResult
    public static func saveEditedReview(
        baseline: DiaryReviewEditingBaseline,
        title: String = "",
        content: String,
        attachments drafts: [DiaryAttachmentDraft],
        legacyImageFileNames: [String] = [],
        in context: ModelContext,
        now: Date = Date()
    ) throws -> DailyReview? {
        guard let date = DayKey.date(from: baseline.dayKey),
              DayKey.key(for: date) == baseline.dayKey else { return nil }
        do {
            return try PersistenceCommandService.perform(in: context) {
                let currentReview = try context.fetch(
                    BoundedQueryService.dailyReviewsDescriptor(dayKey: baseline.dayKey)
                ).max {
                    if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
                    return $0.instanceID.uuidString < $1.instanceID.uuidString
                }
                guard currentReview?.id == baseline.reviewID,
                      currentReview?.instanceID == baseline.reviewInstanceID,
                      (currentReview?.title ?? "") == baseline.title,
                      (currentReview?.content ?? "") == baseline.content,
                      (currentReview?.imageFileNames ?? []) == baseline.imageFileNames else {
                    throw DiaryAttachmentServiceError.editingConflict
                }

                let currentBlocks = try currentReview.map {
                    try context.fetch(BoundedQueryService.diaryBlocksDescriptor(reviewID: $0.id))
                } ?? []
                guard (currentReview.map({
                    DiaryReviewEditingBaseline.blockValues(for: $0.id, in: currentBlocks)
                }) ?? []) == baseline.blocks else {
                    throw DiaryAttachmentServiceError.editingConflict
                }
                // Legacy references can only be explicitly removed, never
                // resurrected from a stale editor or invented by this API.
                var remainingLegacy = baseline.unresolvedLegacyImageFileNames
                for fileName in legacyImageFileNames {
                    guard let index = remainingLegacy.firstIndex(of: fileName) else {
                        throw DiaryAttachmentServiceError.editingConflict
                    }
                    remainingLegacy.remove(at: index)
                }

                let currentAttachments = try currentReview.map {
                    try context.fetch(BoundedQueryService.diaryAttachmentsDescriptor(reviewID: $0.id))
                } ?? []
                let mergedDrafts = try mergeEditingAttachments(
                    baseline: baseline, drafts: drafts, current: currentAttachments
                )
                guard mergedDrafts.count <= maximumAttachmentCount else {
                    throw DiaryAttachmentServiceError.tooManyAttachments(
                        actual: mergedDrafts.count, maximum: maximumAttachmentCount
                    )
                }
                // While unresolved legacy images remain, canonical editing is
                // locked in both composers. Preserve those records byte for byte.
                if !legacyImageFileNames.isEmpty,
                   drafts != baseline.attachments.map(\.draft) {
                    throw DiaryAttachmentServiceError.editingConflict
                }
                guard let review = DailyReviewService.save(
                    review: currentReview, dayKey: baseline.dayKey, title: title,
                    content: content, imageFileNames: legacyImageFileNames,
                    in: context,
                    forceCreate: !mergedDrafts.isEmpty || !legacyImageFileNames.isEmpty,
                    now: now
                ) else { return nil }
                if legacyImageFileNames.isEmpty {
                    _ = try replaceAttachments(for: review, with: mergedDrafts, in: context, now: now)
                }
                return review
            }
        } catch let error as DiaryAttachmentServiceError {
            throw error
        } catch {
            throw DiaryAttachmentServiceError.saveFailed(error.localizedDescription)
        }
    }

    @MainActor
    private static func mergeEditingAttachments(
        baseline: DiaryReviewEditingBaseline,
        drafts: [DiaryAttachmentDraft],
        current: [DiaryAttachment]
    ) throws -> [DiaryAttachmentDraft] {
        var currentByID: [UUID: DiaryAttachment] = [:]
        for attachment in current {
            guard currentByID.updateValue(attachment, forKey: attachment.id) == nil else {
                throw DiaryAttachmentServiceError.duplicateAttachmentIdentity(attachment.id)
            }
        }
        var originalIDs = Set<UUID>()
        for original in baseline.attachments {
            guard let id = original.draft.id, originalIDs.insert(id).inserted,
                  let attachment = currentByID[id],
                  DiaryReviewEditingBaseline.Attachment(attachment) == original else {
                throw DiaryAttachmentServiceError.editingConflict
            }
        }
        for draft in drafts {
            if let id = draft.id {
                guard originalIDs.contains(id) else {
                    throw DiaryAttachmentServiceError.invalidAttachmentIdentity(id)
                }
            } else if let instanceID = draft.instanceID {
                throw DiaryAttachmentServiceError.invalidAttachmentIdentity(instanceID)
            }
        }
        let received = current.sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.instanceID.uuidString < $1.instanceID.uuidString
        }
            .filter { !originalIDs.contains($0.id) }
            .map { DiaryAttachmentDraft(attachment: $0) }
        return drafts + received
    }
}

@available(watchOS 11, *)
private extension DiaryAttachmentService {
    static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    static let heicBrands: Set<String> = ["heic", "heix", "hevc", "hevx", "mif1", "msf1"]

    static func detectedMediaType(in data: Data) -> DiaryAttachmentMediaType? {
        let prefix = Array(data.prefix(64))
        if prefix.count >= 3, prefix[0] == 0xFF, prefix[1] == 0xD8, prefix[2] == 0xFF {
            return .jpeg
        }
        if prefix.count >= pngSignature.count,
           Array(prefix.prefix(pngSignature.count)) == pngSignature {
            return .png
        }
        guard prefix.count >= 12,
              String(bytes: prefix[4..<8], encoding: .ascii) == "ftyp" else {
            return nil
        }

        let brandBytes = prefix.dropFirst(8)
        for offset in stride(from: 0, through: max(brandBytes.count - 4, 0), by: 4) {
            let start = brandBytes.index(brandBytes.startIndex, offsetBy: offset)
            guard let end = brandBytes.index(start, offsetBy: 4, limitedBy: brandBytes.endIndex),
                  let brand = String(bytes: brandBytes[start..<end], encoding: .ascii) else {
                continue
            }
            if heicBrands.contains(brand) {
                return .heic
            }
        }
        return nil
    }

    static func isDecodableImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, [
            kCGImageSourceShouldCache: false
        ] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            return false
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // Some valid camera JPEGs fail when ImageIO is asked for a 1 px thumbnail.
            kCGImageSourceThumbnailMaxPixelSize: validationThumbnailMaxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) != nil
    }

    static func normalizedFileName(_ fileName: String?) -> String? {
        guard let value = fileName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return String(value.prefix(255))
    }

    struct LegacyCandidate {
        var fileName: String
        var occurrence: Int
    }

    static func legacyCandidates(
        reviewFileNames: [String],
        imageBlocks: [DiaryBlock]
    ) -> [LegacyCandidate] {
        var candidates: [LegacyCandidate] = []
        var reviewCounts: [String: Int] = [:]
        for fileName in reviewFileNames {
            let occurrence = reviewCounts[fileName, default: 0]
            candidates.append(LegacyCandidate(fileName: fileName, occurrence: occurrence))
            reviewCounts[fileName] = occurrence + 1
        }

        var blockCounts: [String: Int] = [:]
        for block in imageBlocks {
            guard let fileName = block.imageFileName else { continue }
            let occurrence = blockCounts[fileName, default: 0]
            blockCounts[fileName] = occurrence + 1
            guard occurrence >= reviewCounts[fileName, default: 0] else { continue }
            candidates.append(LegacyCandidate(fileName: fileName, occurrence: occurrence))
        }
        return candidates
    }

    static func stableLegacyAttachmentID(
        reviewID: UUID,
        fileName: String,
        occurrence: Int
    ) -> UUID {
        let digest = SHA256.hash(
            data: Data("DiaryAttachment|\(reviewID.uuidString)|\(fileName)|\(occurrence)".utf8)
        )
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

@available(watchOS 11, *)
public struct DiaryAttachmentIndex {
    private let attachmentsByReviewID: [UUID: [DiaryAttachment]]
    private let imageBlocksByReviewID: [UUID: [DiaryBlock]]

    public init(
        attachments: [DiaryAttachment],
        blocks: [DiaryBlock]
    ) {
        attachmentsByReviewID = Dictionary(
            grouping: attachments.filter { $0.supersededAt == nil },
            by: \.reviewId
        )
        imageBlocksByReviewID = Dictionary(
            grouping: blocks.filter {
                $0.supersededAt == nil &&
                    $0.type == DiaryBlockType.image.rawValue &&
                    $0.imageFileName != nil
            },
            by: \.reviewId
        )
    }

    public func activeAttachments(for reviewID: UUID) -> [DiaryAttachment] {
        DiaryAttachmentService.activeAttachments(
            for: reviewID,
            in: attachmentsByReviewID[reviewID] ?? []
        )
    }

    public func unresolvedLegacyImageFileNames(for review: DailyReview) -> [String] {
        DiaryAttachmentService.unresolvedLegacyImageFileNames(
            for: review,
            blocks: imageBlocksByReviewID[review.id] ?? [],
            attachments: attachmentsByReviewID[review.id] ?? []
        )
    }
}

@available(watchOS 11, *)
public struct LegacyDiaryAttachmentMigrationReport: Equatable, Sendable {
    public var importedCount: Int
    public var missingFileNames: [String]
    public var rejectedFileNames: [String]
    public var deferredFileNames: [String]

    public init(
        importedCount: Int = 0,
        missingFileNames: [String] = [],
        rejectedFileNames: [String] = [],
        deferredFileNames: [String] = []
    ) {
        self.importedCount = importedCount
        self.missingFileNames = missingFileNames
        self.rejectedFileNames = rejectedFileNames
        self.deferredFileNames = deferredFileNames
    }
}

@available(watchOS 11, *)
public enum LegacyDiaryAttachmentMigrationService {
    @MainActor
    @discardableResult
    public static func migrateIfNeeded(
        context: ModelContext,
        appSupportFolder: String,
        now: Date = Date(),
        imageDirectoryURL: URL? = nil
    ) throws -> LegacyDiaryAttachmentMigrationReport {
        try migrateInCallerContext(
            context: context, appSupportFolder: appSupportFolder,
            now: now, imageDirectoryURL: imageDirectoryURL, saveChanges: true
        )
    }

    /// Synchronous access confined to the caller's context executor. The public
    /// UI path checkpoints pending edits and commits each review as before.
    /// Only the quiescent bootstrap worker uses false: it owns all pending
    /// models and rolls back this migration together with integrity repairs.
    static func migrateInCallerContext(
        context: ModelContext,
        appSupportFolder: String,
        now: Date,
        imageDirectoryURL: URL?,
        saveChanges: Bool,
        beforeImageRead: @Sendable () throws -> Void = {}
    ) throws -> LegacyDiaryAttachmentMigrationReport {
        let interval = PlanBasePerformanceTrace.begin("LegacyImageMigration")
        defer { PlanBasePerformanceTrace.end("LegacyImageMigration", interval) }
        let reviews = try context.fetch(FetchDescriptor<DailyReview>())
            .filter { $0.supersededAt == nil }
        let blocks = try context.fetch(FetchDescriptor<DiaryBlock>())
            .filter {
                $0.supersededAt == nil &&
                    $0.type == DiaryBlockType.image.rawValue &&
                    $0.imageFileName != nil
            }
        let existing = try context.fetch(FetchDescriptor<DiaryAttachment>())
            .filter { $0.supersededAt == nil }
        let blocksByReview = Dictionary(grouping: blocks, by: \.reviewId)
        var attachmentByID: [UUID: DiaryAttachment] = [:]
        var attachmentCountByReview: [UUID: Int] = [:]
        for attachment in existing {
            // Preserve first-match selection and physical counts even before
            // duplicate CloudKit records have converged.
            if attachmentByID[attachment.id] == nil {
                attachmentByID[attachment.id] = attachment
            }
            attachmentCountByReview[attachment.reviewId, default: 0] += 1
        }
        var report = LegacyDiaryAttachmentMigrationReport()
        var knownIDs = Set(existing.map(\.id))

        // Keep already-saved user edits as the rollback point for each review migration.
        if saveChanges { try context.save() }

        for review in reviews.sorted(by: { $0.dayKey < $1.dayKey }) {
            if !saveChanges { try Swift.Task.checkCancellation() }
            let reviewBlocks = (blocksByReview[review.id] ?? [])
                .sorted {
                    if $0.order != $1.order { return $0.order < $1.order }
                    return $0.instanceID.uuidString < $1.instanceID.uuidString
                }
            let candidates = DiaryAttachmentService.legacyCandidates(
                reviewFileNames: review.imageFileNames,
                imageBlocks: reviewBlocks
            )
            guard !candidates.isEmpty else { continue }

            var didResolveAllCandidates = true
            var activeAttachmentCount = attachmentCountByReview[review.id, default: 0]
            for (index, candidate) in candidates.enumerated() {
                if !saveChanges { try Swift.Task.checkCancellation() }
                let fileName = candidate.fileName
                let attachmentID = DiaryAttachmentService.stableLegacyAttachmentID(
                    reviewID: review.id,
                    fileName: fileName,
                    occurrence: candidate.occurrence
                )
                if knownIDs.contains(attachmentID) {
                    if let attachment = attachmentByID[attachmentID] {
                        attachment.order = Double(index) * 100
                    }
                    continue
                }
                guard activeAttachmentCount < DiaryAttachmentService.maximumAttachmentCount else {
                    report.deferredFileNames.append(fileName)
                    didResolveAllCandidates = false
                    continue
                }
                let url: URL
                do {
                    url = try DiaryImageFileStore.validatedImageURL(
                        for: fileName,
                        appSupportFolder: appSupportFolder,
                        imageDirectoryURL: imageDirectoryURL
                    )
                } catch {
                    report.rejectedFileNames.append(fileName)
                    didResolveAllCandidates = false
                    continue
                }
                guard FileManager.default.fileExists(atPath: url.path) else {
                    report.missingFileNames.append(fileName)
                    didResolveAllCandidates = false
                    continue
                }

                try beforeImageRead()
                let data: Data
                let metadata: DiaryAttachmentMetadata
                do {
                    data = try Data(contentsOf: url, options: [.mappedIfSafe])
                    metadata = try DiaryAttachmentService.inspect(data)
                } catch {
                    report.rejectedFileNames.append(fileName)
                    didResolveAllCandidates = false
                    continue
                }
                // The hook is also sampled after inspect, outside the rejection
                // catch. Cancellation/test failures must abort the transaction.
                try beforeImageRead()
                if !saveChanges { try Swift.Task.checkCancellation() }
                context.insert(DiaryAttachment(
                    id: attachmentID,
                    reviewId: review.id,
                    order: Double(index) * 100,
                    originalFileName: fileName,
                    mimeType: metadata.mediaType.rawValue,
                    byteCount: metadata.byteCount,
                    sha256: metadata.sha256,
                    data: data,
                    createdAt: review.createdAt,
                    updatedAt: now
                ))
                knownIDs.insert(attachmentID)
                activeAttachmentCount += 1
                report.importedCount += 1
            }

            guard didResolveAllCandidates else {
                // Persist valid candidates, but retain legacy references so missing files stay retryable.
                if saveChanges {
                    do {
                        try context.save()
                    } catch {
                        context.rollback()
                        throw DiaryAttachmentServiceError.saveFailed(error.localizedDescription)
                    }
                }
                continue
            }

            review.imageFileNames = []
            review.updatedAt = now
            for block in reviewBlocks {
                block.supersededAt = now
                block.updatedAt = now
            }
            if saveChanges {
                do {
                    try context.save()
                } catch {
                    context.rollback()
                    throw DiaryAttachmentServiceError.saveFailed(error.localizedDescription)
                }
            }
        }
        report.missingFileNames.sort()
        report.rejectedFileNames.sort()
        report.deferredFileNames.sort()
        return report
    }

}
