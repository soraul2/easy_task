import CryptoKit
import Foundation
import SwiftData

@available(watchOS 11, *)
public struct LegacyJSONMergeReport: Equatable, Sendable {
    public var merge: BackupPackageMergeReport
    public var referencedImageFileNames: [String]

    public init(
        merge: BackupPackageMergeReport,
        referencedImageFileNames: [String]
    ) {
        self.merge = merge
        self.referencedImageFileNames = referencedImageFileNames
    }
}
@available(watchOS 11, *)
public extension BackupPackageCodec {
    @MainActor
    @discardableResult
    static func restoreMerging(
        _ contents: BackupPackageContents,
        into context: ModelContext
    ) throws -> BackupPackageMergeReport {
        try restoreMerging(contents, into: context, beforeFinalSave: {})
    }

    @MainActor
    @discardableResult
    static func restoreLegacyJSONMerging(
        _ source: BackupPayload,
        into context: ModelContext
    ) throws -> LegacyJSONMergeReport {
        let payload = try normalizedLegacyPayload(source)
        try BackupCodec.validate(payload)
        try context.save()
        do {
            let report = try stageMerge(payload: payload, package: nil, in: context)
            try context.save()
            let reviewNames = (payload.dailyReviews ?? []).flatMap { $0.imageFileNames ?? [] }
            let blockNames = (payload.diaryBlocks ?? []).compactMap(\.imageFileName)
            return LegacyJSONMergeReport(
                merge: report,
                referencedImageFileNames: Array(Set(reviewNames + blockNames)).sorted()
            )
        } catch {
            context.rollback()
            throw error
        }
    }
}

@available(watchOS 11, *)
extension BackupPackageCodec {
    @MainActor
    @discardableResult
    static func restoreMerging(
        _ contents: BackupPackageContents,
        into context: ModelContext,
        beforeFinalSave: () throws -> Void
    ) throws -> BackupPackageMergeReport {
        try validate(contents)
        // Persist pending edits as the rollback baseline before package mutations begin.
        try context.save()
        do {
            let source = BackupPackageSource(contents)
            let report = try stageMerge(payload: contents.records.payload, package: source, in: context)
            try beforeFinalSave()
            try context.save()
            return report
        } catch {
            context.rollback()
            throw error
        }
    }

    /// This entire operation is synchronous on the context's executor. Only
    /// the caller can commit after the final cancellation and revision checks.
    static func stageMerge(
        payload: BackupPayload, package: BackupPackageSource?, in context: ModelContext,
        savedPhotos: SavedBackupPhotos? = nil
    ) throws -> BackupPackageMergeReport {
        var report = BackupPackageMergeReport()
        func reconcile() throws {
            try DataIntegrityService.reconcile(
                context: context, saveChanges: false, scope: .live,
                inspectDiaryAttachment: DiaryAttachmentService.inspectReusingSuccessfulDecode,
                savedPhotos: savedPhotos, isCancelled: { Swift.Task.isCancelled }
            )
        }
        try reconcile()
        try mergeEvents(payload.calendarEvents, context: context, report: &report)
        try mergeLibraryCatalog(payload, context: context, report: &report)
        // Do not restore the contents of a deleted private source from an older backup.
        // A shared template can still be used by its routine and keeps its siblings.
        let removed = Set(try context.fetch(FetchDescriptor<SavedTaskRemoval>()).map(\.id))
        let retired = Set(payload.taskTemplates.filter {
            removed.contains($0.id) && $0.libraryRoleRaw == SavedTaskRole.library.rawValue
        }.map(\.id))
        try mergeTemplates(payload.taskTemplates.filter { !retired.contains($0.id) },
                           context: context, report: &report)
        try mergeTemplateItems(payload.taskTemplateItems.filter { !retired.contains($0.templateId) },
                               context: context, report: &report)
        try mergePlacements(payload.templatePlacements ?? [], context: context, report: &report)
        try mergeTasks(payload.tasks, sourceFormatVersion: package?.records.formatVersion,
                       context: context, report: &report)
        try mergeChecklistItems(payload.taskChecklistItems ?? [], context: context, report: &report)
        try mergeReviews(payload.dailyReviews ?? [], context: context, report: &report,
                         preserveLegacyImages: package == nil)
        try mergeDiaryBlocks(payload.diaryBlocks ?? [], context: context, report: &report,
                             preserveLegacyImages: package == nil)
        try Swift.Task.checkCancellation()
        try mergeMemos(payload.memos ?? [], context: context, report: &report)
        try mergeMemoDrawings(payload.memoDrawings ?? [], context: context, report: &report)
        try mergeMemoChecklistItems(payload.memoChecklistItems ?? [], context: context, report: &report)
        try mergeTaskCompletionActivities(payload.taskCompletionActivities ?? [], context: context, report: &report)
        try mergeTaskProgressEvents(payload.taskProgressEvents ?? [], context: context, report: &report)
        try mergeFocusSessions(payload.focusSessions ?? [], context: context, report: &report)
        if payload.taskCompletionActivities == nil {
            _ = try TaskActivityBackfillService.backfillLegacyCompletions(
                in: context, createdAt: payload.exportedAt
            )
        }
        if let package {
            try mergeAttachments(package, context: context, savedPhotos: savedPhotos, report: &report)
        }
        try reconcile()
        if let package {
            try validateImportedAttachmentRelativeOrder(package, context: context, savedPhotos: savedPhotos)
        }
        try validateFinalAttachmentCounts(context: context)
        return report
    }
}
