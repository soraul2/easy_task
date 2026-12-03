import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Test
@MainActor
func reviewEditingDeletesOnlyLoadedPhotosAndPreservesReceivedPhotos() throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 2)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let originals = try concurrentReviewAttachments(review, in: context)
    let deletedID = originals[0].id
    let retainedID = originals[1].id
    let localDrafts = [DiaryAttachmentDraft(attachment: originals[1]), concurrentReviewPhoto(4)]

    // Exercise the production writer used by another composer, including its
    // replacement of the legacy text blocks and update of review.updatedAt.
    _ = try DiaryAttachmentService.saveReview(
        review: review, dayKey: review.dayKey, title: review.title, content: review.content,
        attachments: originals.map { DiaryAttachmentDraft(attachment: $0) } + [concurrentReviewPhoto(3)],
        in: context, now: Date(timeIntervalSince1970: 200)
    )
    let received = try #require(concurrentReviewAttachments(review, in: context).last)
    let receivedID = received.id
    let receivedBytes = received.data
    let receivedInstanceID = received.instanceID

    _ = try DiaryAttachmentService.saveEditedReview(
        baseline: baseline, title: "내 제목", content: "내 초안",
        attachments: localDrafts, in: context, now: Date(timeIntervalSince1970: 300)
    )

    let saved = try concurrentReviewAttachments(review, in: context)
    #expect(saved.count == 3)
    #expect(!saved.contains { $0.id == deletedID })
    #expect(saved.first?.id == retainedID)
    #expect(saved.last?.id == receivedID)
    #expect(saved.last?.instanceID == receivedInstanceID)
    #expect(saved.last?.data == receivedBytes)
    #expect(review.title == "내 제목")
    #expect(review.content == "내 초안")
    #expect(localDrafts.count == 2)
    #expect(try BackupPackageCodec.makeContents(context: context).records.attachments.count == 3)
}

@Test(arguments: ["title", "content"])
@MainActor
func reviewEditingRejectsConcurrentTextChangesAndKeepsBothVersions(field: String) throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 1)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let draft = try concurrentReviewAttachments(review, in: context).map { DiaryAttachmentDraft(attachment: $0) }
    _ = try DiaryAttachmentService.saveReview(
        review: review, dayKey: review.dayKey,
        title: field == "title" ? "다른 기기의 제목" : review.title,
        content: field == "content" ? "다른 기기의 본문" : review.content,
        attachments: draft, in: context
    )
    let receivedTitle = review.title
    let receivedContent = review.content
    let localContent = "아직 저장하지 않은 내 초안"

    #expect(throws: DiaryAttachmentServiceError.editingConflict) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, title: "내 제목", content: localContent,
            attachments: draft, in: context
        )
    }

    #expect(review.title == receivedTitle)
    #expect(review.content == receivedContent)
    #expect(localContent == "아직 저장하지 않은 내 초안")
    #expect(draft.count == 1)
    #expect(try concurrentReviewAttachments(review, in: context).count == 1)
}

@Test(arguments: ["bytes", "name", "order", "metadata"])
@MainActor
func reviewEditingDoesNotOverwriteChangesToLoadedPhoto(change: String) throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 1)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let original = try #require(concurrentReviewAttachments(review, in: context).first)
    let draft = [DiaryAttachmentDraft(attachment: original)]
    switch change {
    case "bytes": original.data = concurrentReviewPhoto(8).data
    case "name": original.originalFileName = "received-name.png"
    case "order": original.order = 500
    default: original.sha256 = "received-metadata"
    }
    original.updatedAt = Date(timeIntervalSince1970: 500)
    try context.save()
    let receivedBytes = original.data
    let receivedName = original.originalFileName
    let receivedOrder = original.order
    let receivedDigest = original.sha256

    #expect(throws: DiaryAttachmentServiceError.editingConflict) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, title: "로컬", content: "로컬 수정",
            attachments: draft, in: context
        )
    }

    let remaining = try #require(concurrentReviewAttachments(review, in: context).first)
    #expect(remaining.data == receivedBytes)
    #expect(remaining.originalFileName == receivedName)
    #expect(remaining.order == receivedOrder)
    #expect(remaining.sha256 == receivedDigest)
    #expect(review.content == "처음 본문")
    #expect(draft[0].originalFileName == "photo-1.png")
}

@Test(arguments: [false, true])
@MainActor
func reviewEditingDoesNotResurrectDeletedOrSupersededPhoto(superseded: Bool) throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 1)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let original = try #require(concurrentReviewAttachments(review, in: context).first)
    let draft = [DiaryAttachmentDraft(attachment: original)]
    if superseded { original.supersededAt = Date() } else { context.delete(original) }
    try context.save()

    #expect(throws: DiaryAttachmentServiceError.editingConflict) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, content: "로컬 수정", attachments: draft, in: context
        )
    }
    #expect(try concurrentReviewAttachments(review, in: context).isEmpty)
    #expect(review.content == "처음 본문")
    #expect(draft.count == 1)
}

@Test
@MainActor
func reviewEditingValidatesMergedAttachmentLimitWithoutDiscardingEitherSide() throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 9)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let originalDrafts = try concurrentReviewAttachments(review, in: context).map { DiaryAttachmentDraft(attachment: $0) }
    let localDrafts = originalDrafts + [concurrentReviewPhoto(11)]
    _ = try DiaryAttachmentService.saveReview(
        review: review, dayKey: review.dayKey, title: review.title, content: review.content,
        attachments: originalDrafts + [concurrentReviewPhoto(10)], in: context
    )
    let receivedIDs = try concurrentReviewAttachments(review, in: context).map(\.id)

    #expect(throws: DiaryAttachmentServiceError.tooManyAttachments(actual: 11, maximum: 10)) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, content: "로컬 수정", attachments: localDrafts, in: context
        )
    }
    #expect(try concurrentReviewAttachments(review, in: context).map(\.id) == receivedIDs)
    #expect(review.content == "처음 본문")
    #expect(localDrafts.count == 10)
}

@Test
@MainActor
func reviewEditingRollsBackTextAndExplicitDeletionWhenNewPhotoIsInvalid() throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 1)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let originalID = try #require(concurrentReviewAttachments(review, in: context).first?.id)
    let localDrafts = [DiaryAttachmentDraft(data: Data("invalid image".utf8))]

    #expect(throws: DiaryAttachmentServiceError.unsupportedImageFormat) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, title: "저장되면 안 됨", content: "저장되면 안 됨",
            attachments: localDrafts, in: context
        )
    }
    #expect(review.title == "처음 제목")
    #expect(review.content == "처음 본문")
    #expect(try concurrentReviewAttachments(review, in: context).map(\.id) == [originalID])
    #expect(try context.fetch(BoundedQueryService.diaryBlocksDescriptor(reviewID: review.id)).first?.text == "처음 본문")
    #expect(localDrafts.first?.data == Data("invalid image".utf8))
}

@Test
@MainActor
func reviewEditingPreservesCanonicalPhotosWhileExplicitlyRemovingLegacyReferences() throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 1)
    let context = container.mainContext
    review.imageFileNames = ["missing-array.png"]
    context.insert(DiaryBlock(
        reviewId: review.id, dayKey: review.dayKey, type: .image,
        imageFileName: "missing-block.png", order: 300
    ))
    try context.save()
    let baseline = try concurrentReviewBaseline(review, in: context)
    let originalDrafts = try concurrentReviewAttachments(review, in: context).map { DiaryAttachmentDraft(attachment: $0) }
    let metadata = try DiaryAttachmentService.inspect(concurrentReviewPhoto(2).data)
    let received = DiaryAttachment(
        reviewId: review.id, order: 800, originalFileName: "received.png",
        mimeType: metadata.mediaType.rawValue, byteCount: metadata.byteCount,
        sha256: metadata.sha256, data: concurrentReviewPhoto(2).data
    )
    context.insert(received)
    try context.save()
    let receivedID = received.id
    let receivedBytes = received.data

    _ = try DiaryAttachmentService.saveEditedReview(
        baseline: baseline, title: review.title, content: "레거시 정리 중",
        attachments: originalDrafts, legacyImageFileNames: ["missing-block.png"], in: context
    )
    #expect(review.imageFileNames == ["missing-block.png"])
    #expect(try concurrentReviewAttachments(review, in: context).count == 2)
    #expect(received.order == 800) // No canonical replacement while legacy references remain.
    #expect(received.data == receivedBytes)

    let secondBaseline = try concurrentReviewBaseline(review, in: context)
    let secondDrafts = try concurrentReviewAttachments(review, in: context).map { DiaryAttachmentDraft(attachment: $0) }
    _ = try DiaryAttachmentService.saveEditedReview(
        baseline: secondBaseline, title: review.title, content: review.content,
        attachments: secondDrafts, legacyImageFileNames: [], in: context
    )
    #expect(review.imageFileNames.isEmpty)
    #expect(try concurrentReviewAttachments(review, in: context).contains { $0.id == receivedID && $0.data == receivedBytes })
    #expect(try context.fetch(BoundedQueryService.diaryBlocksDescriptor(reviewID: review.id))
        .allSatisfy { $0.type != DiaryBlockType.image.rawValue })
    #expect(try BackupPackageCodec.makeContents(context: context).records.attachments.count == 2)
}

@Test(arguments: ["array", "block"])
@MainActor
func reviewEditingDoesNotEraseReceivedLegacyImageReferences(source: String) throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 0)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    if source == "array" {
        review.imageFileNames = ["received.png"]
    } else {
        context.insert(DiaryBlock(
            reviewId: review.id, dayKey: review.dayKey, type: .image,
            imageFileName: "received.png", order: 300
        ))
    }
    try context.save()

    #expect(throws: DiaryAttachmentServiceError.editingConflict) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, content: "내 초안", attachments: [], in: context
        )
    }
    let blocks = try context.fetch(BoundedQueryService.diaryBlocksDescriptor(reviewID: review.id))
    #expect(DiaryAttachmentService.unresolvedLegacyImageFileNames(
        for: review, blocks: blocks, attachments: []
    ) == ["received.png"])
    #expect(review.content == "처음 본문")
}

@Test(arguments: ["deleted", "superseded", "replacement", "new"])
@MainActor
func reviewEditingDoesNotRecreateOrOverwriteChangedReviewIdentity(change: String) throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 0)
    let context = container.mainContext
    let baseline: DiaryReviewEditingBaseline
    if change == "new" {
        baseline = DiaryReviewEditingBaseline(review: nil, dayKey: review.dayKey)
    } else {
        baseline = try concurrentReviewBaseline(review, in: context)
    }
    let dayKey = review.dayKey
    switch change {
    case "deleted": context.delete(review)
    case "superseded": review.supersededAt = Date()
    case "replacement":
        context.insert(DailyReview(dayKey: dayKey, content: "새 대표 회고", updatedAt: .distantFuture))
    default: break
    }
    try context.save()

    #expect(throws: DiaryAttachmentServiceError.editingConflict) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, content: "내 초안", attachments: [], in: context
        )
    }
    let active = try context.fetch(BoundedQueryService.dailyReviewsDescriptor(dayKey: dayKey))
    #expect(!active.contains { $0.content == "내 초안" })
    if change == "deleted" || change == "superseded" { #expect(active.isEmpty) }
}

@Test
@MainActor
func reviewEditingCreatesPhotoOnlyReviewFromAnEmptyBaseline() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    context.autosaveEnabled = false
    let baseline = DiaryReviewEditingBaseline(review: nil, dayKey: "2026-12-03")
    let review = try #require(try DiaryAttachmentService.saveEditedReview(
        baseline: baseline, content: "", attachments: [concurrentReviewPhoto(1)], in: context
    ))
    #expect(review.content.isEmpty)
    #expect(try concurrentReviewAttachments(review, in: context).count == 1)
}

@Test
@MainActor
func reviewEditingPreservesUneditedLegacyFieldsAndUnchangedPhotoVersion() throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 1)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let original = try #require(concurrentReviewAttachments(review, in: context).first)
    let originalUpdatedAt = original.updatedAt
    let originalInstanceID = original.instanceID
    let draft = [DiaryAttachmentDraft(attachment: original)]
    // These fields are not editable in the composers and the writer preserves
    // their latest values. A timestamp alone is not a conflicting text edit.
    review.weather = "맑음"
    review.mood = "차분함"
    review.updatedAt = Date(timeIntervalSince1970: 900)
    try context.save()

    _ = try DiaryAttachmentService.saveEditedReview(
        baseline: baseline, title: "내 제목", content: "내 본문", attachments: draft, in: context
    )
    #expect(review.weather == "맑음")
    #expect(review.mood == "차분함")
    let saved = try #require(concurrentReviewAttachments(review, in: context).first)
    #expect(saved.updatedAt == originalUpdatedAt)
    #expect(saved.instanceID == originalInstanceID)
}

@Test
@MainActor
func reviewEditingFailurePreservesUnrelatedPendingChanges() throws {
    let (container, review) = try makeConcurrentReviewFixture(attachmentCount: 1)
    let context = container.mainContext
    let baseline = try concurrentReviewBaseline(review, in: context)
    let pending = Task(title: "별도 대기 작업", plannedAt: Date(), order: 100)
    context.insert(pending)
    let pendingID = pending.id

    #expect(throws: DiaryAttachmentServiceError.unsupportedImageFormat) {
        try DiaryAttachmentService.saveEditedReview(
            baseline: baseline, content: "저장되면 안 됨",
            attachments: [DiaryAttachmentDraft(data: Data("invalid".utf8))], in: context
        )
    }
    #expect(try context.fetch(FetchDescriptor<Task>()).contains { $0.id == pendingID })
    #expect(review.content == "처음 본문")
    #expect(!context.hasChanges)
}

@MainActor
private func makeConcurrentReviewFixture(attachmentCount: Int) throws -> (ModelContainer, DailyReview) {
    let container = try PlanBaseContainerFactory.makeInMemory()
    container.mainContext.autosaveEnabled = false
    let review = try #require(try DiaryAttachmentService.saveReview(
        review: nil, dayKey: "2026-12-03", title: "처음 제목", content: "처음 본문",
        attachments: (0..<attachmentCount).map { concurrentReviewPhoto(UInt8($0 + 1)) },
        in: container.mainContext, now: Date(timeIntervalSince1970: 100)
    ))
    return (container, review)
}

@MainActor
private func concurrentReviewBaseline(_ review: DailyReview, in context: ModelContext) throws -> DiaryReviewEditingBaseline {
    DiaryReviewEditingBaseline(
        review: review, dayKey: review.dayKey,
        blocks: try context.fetch(BoundedQueryService.diaryBlocksDescriptor(reviewID: review.id)),
        attachments: try concurrentReviewAttachments(review, in: context)
    )
}

@MainActor
private func concurrentReviewAttachments(_ review: DailyReview, in context: ModelContext) throws -> [DiaryAttachment] {
    DiaryAttachmentService.activeAttachments(
        for: review.id,
        in: try context.fetch(BoundedQueryService.diaryAttachmentsDescriptor(reviewID: review.id))
    )
}

private func concurrentReviewPhoto(_ marker: UInt8) -> DiaryAttachmentDraft {
    var data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    data.append(marker)
    return DiaryAttachmentDraft(data: data, originalFileName: "photo-\(marker).png")
}
