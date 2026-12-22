import Foundation
import SwiftData

/// Synchronous work on caller-owned models and context. The caller must remain
/// on that context's executor; contexts and persistent models must not cross actors.
@available(watchOS 11, *)
public enum DataIntegrityService {
    public struct Report: Equatable, Sendable {
        public internal(set) var insertedRecords: Int
        public internal(set) var mergedRecords: Int
        public internal(set) var normalizedFields: Int
        public internal(set) var rewiredReferences: Int
        public internal(set) var supersededRecords: Int

        public init(
            insertedRecords: Int = 0,
            mergedRecords: Int = 0,
            normalizedFields: Int = 0,
            rewiredReferences: Int = 0,
            supersededRecords: Int = 0
        ) {
            self.insertedRecords = insertedRecords
            self.mergedRecords = mergedRecords
            self.normalizedFields = normalizedFields
            self.rewiredReferences = rewiredReferences
            self.supersededRecords = supersededRecords
        }

        public static let noChanges = Report()

        public var hasChanges: Bool {
            insertedRecords > 0 ||
                mergedRecords > 0 ||
                normalizedFields > 0 ||
                rewiredReferences > 0 ||
                supersededRecords > 0
        }
    }

    @discardableResult
    public static func reconcile(
        context: ModelContext,
        saveChanges: Bool = true,
        backfillLegacyTaskActivity: Bool = true
    ) throws -> Report {
        try reconcile(
            context: context,
            saveChanges: saveChanges,
            backfillLegacyTaskActivity: backfillLegacyTaskActivity,
            scope: .live
        )
    }

    // A completed import describes one batch, never the entire remote database.
    // Only a fully validated replacement snapshot can establish absence.
    enum ReferenceScope {
        case live, export, exportWithoutPhotos, closedSnapshot
    }

    @discardableResult
    static func reconcile(
        context: ModelContext,
        saveChanges: Bool = true,
        backfillLegacyTaskActivity: Bool = true,
        scope: ReferenceScope,
        inspectDiaryAttachment: (Data) throws -> DiaryAttachmentMetadata = DiaryAttachmentService.inspect,
        savedPhotos: SavedBackupPhotos? = nil,
        isCancelled: () -> Bool = { false }
    ) throws -> Report {
        let interval = PlanBasePerformanceTrace.begin("DataIntegrity")
        defer { PlanBasePerformanceTrace.end("DataIntegrity", interval) }
        if isCancelled() { throw CancellationError() }
        let events = try context.fetch(FetchDescriptor<CalendarEvent>())
        let templates = try context.fetch(FetchDescriptor<TaskTemplate>())
        let categories = try context.fetch(FetchDescriptor<SavedTaskCategory>())
        let removals = try context.fetch(FetchDescriptor<SavedTaskRemoval>())
        let templateItems = try context.fetch(FetchDescriptor<TaskTemplateItem>())
        let placements = try context.fetch(FetchDescriptor<TemplatePlacement>())
        let tasks = try context.fetch(FetchDescriptor<Task>())
        let checklistItems = try context.fetch(FetchDescriptor<TaskChecklistItem>())
        let reviews = try context.fetch(FetchDescriptor<DailyReview>())
        let diaryBlocks = try context.fetch(FetchDescriptor<DiaryBlock>())
        // An explicitly photo-free export should still be possible when
        // an image is damaged. It never mutates or decodes any photo row.
        let diaryAttachments = scope == .exportWithoutPhotos
            ? [] : try context.fetch(savedPhotos?.metadataDescriptor ?? FetchDescriptor<DiaryAttachment>())
        let memos = try context.fetch(FetchDescriptor<Memo>())
        let memoDrawings = try context.fetch(FetchDescriptor<MemoDrawing>())
        let memoChecklistItems = try context.fetch(FetchDescriptor<MemoChecklistItem>())

        // Refuse an incomplete export before normalization, merging or saving
        // anything (including unrelated pending edits on the caller's context).
        if scope == .export || scope == .exportWithoutPhotos {
            let eventIDs = Set(events.lazy.filter(isActive).map(\.id))
            let placementIDs = Set(placements.lazy.filter(isActive).map(\.id))
            let taskIDs = Set(tasks.lazy.filter(isActive).map(\.id))
            let memoIDs = Set(memos.lazy.filter(isActive).map(\.id))
            let days = Set(reviews.lazy.filter(isActive).compactMap { validDayKey($0.dayKey) })
            let reviewIDs = Set(reviews.lazy.filter {
                isActive($0) || validDayKey($0.dayKey).map(days.contains) == true
            }.map(\.id))
            let seeds = Set(templates.lazy.filter(isActive).compactMap { normalizedNaturalKey($0.seedKey) })
            let templateIDs = Set(templates.lazy.filter {
                isActive($0) || normalizedNaturalKey($0.seedKey).map(seeds.contains) == true
            }.map(\.id))
            try validateLibraryReferencesBeforeExport(tasks: tasks, templates: templates,
                templateIDs: templateIDs, items: templateItems, categories: categories, removals: removals)
            if tasks.contains(where: { task in
                isActive(task) && (task.eventId.map(eventIDs.contains) == false ||
                    task.templatePlacementId.map(placementIDs.contains) == false)
            }) || checklistItems.contains(where: { isActive($0) && !taskIDs.contains($0.taskId) })
                || memoChecklistItems.contains(where: { isActive($0) && !memoIDs.contains($0.memoId) })
                || memoDrawings.contains(where: { isActive($0) && !memoIDs.contains($0.memoId) })
                || diaryBlocks.contains(where: { isActive($0) && !reviewIDs.contains($0.reviewId) })
                || diaryAttachments.contains(where: { isActive($0) && !reviewIDs.contains($0.reviewId) })
                || templateItems.contains(where: { isActive($0) && !templateIDs.contains($0.templateId) }) {
                throw BackupPackageError.pendingReferences
            }
        }

        if isCancelled() { throw CancellationError() }
        var report = Report()
        let dayKeys = IntegrityDayKeyLookup()

        _ = mergeActive(
            events,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(categories, groupedBy: { $0.id }, report: &report, mergeFields: keepCategoryRemoval)
        _ = mergeActive(removals, groupedBy: { $0.id }, report: &report)
        _ = mergeActive(
            templates,
            groupedBy: { $0.id },
            report: &report, mergeFields: mergeLibraryFields
        )
        _ = mergeActive(
            templateItems,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(
            placements,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(
            tasks,
            groupedBy: { $0.id },
            report: &report, mergeFields: mergeSavedLinks
        )
        _ = mergeActive(
            checklistItems,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(
            reviews,
            groupedBy: { $0.id },
            report: &report,
            mergingSupplemental: mergeReviewLegacyFileNames
        )
        _ = mergeActive(
            diaryBlocks,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(
            diaryAttachments,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(
            memos,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(
            memoDrawings,
            groupedBy: { $0.id },
            report: &report
        )
        _ = mergeActive(
            memoChecklistItems,
            groupedBy: { $0.id },
            report: &report
        )

        if isCancelled() { throw CancellationError() }
        normalizeActive(events, with: { normalizeEvent($0, dayKeys: dayKeys) }, report: &report)
        normalizeActive(templates, with: normalizeTemplate, report: &report)
        normalizeActive(templateItems, with: normalizeTemplateItem, report: &report)
        normalizeActive(placements, with: { normalizePlacement($0, dayKeys: dayKeys) }, report: &report)
        normalizeActive(tasks, with: { normalizeTask($0, dayKeys: dayKeys) }, report: &report)
        normalizeActive(checklistItems, with: normalizeChecklistItem, report: &report)
        normalizeActive(reviews, with: { normalizeReview($0, dayKeys: dayKeys) }, report: &report)
        normalizeActive(diaryBlocks, with: { normalizeDiaryBlock($0, dayKeys: dayKeys) }, report: &report)
        // Attachment normalization runs in the reference loop so the same
        // actual inspection result can be used locally without retaining N Data.
        normalizeActive(memos, with: normalizeMemo, report: &report)
        normalizeActive(memoDrawings, with: normalizeMemoDrawing, report: &report)
        normalizeActive(
            memoChecklistItems,
            with: normalizeMemoChecklistItem,
            report: &report
        )

        if isCancelled() { throw CancellationError() }
        let templateRewrites = mergeActive(
            templates,
            groupedBy: { normalizedNaturalKey($0.seedKey) },
            report: &report, mergeFields: mergeLibraryFields
        )
        let sourceRewrites = reconcileTemplateReferences(
            scope: scope,
            templates: templates,
            items: templateItems,
            placements: placements,
            directRewrites: templateRewrites,
            report: &report
        )

        let activeTemplateIDs = Set(
            templates.lazy.filter(isActive).map(\.id)
        )
        for item in templateItems where isActive(item) {
            guard scope != .closedSnapshot || activeTemplateIDs.contains(item.templateId), !isBlank(item.title) else {
                supersede(item, report: &report)
                continue
            }
        }

        let itemRewrites = mergeActive(
            templateItems,
            groupedBy: { item -> SeededItemKey? in
                guard let seedKey = normalizedNaturalKey(item.seedKey) else { return nil }
                return SeededItemKey(templateID: item.templateId, seedKey: seedKey)
            },
            report: &report
        )

        try reconcileLibrary(
            scope: scope, tasks: tasks, templates: templates, items: templateItems,
            categories: categories, removals: removals, sourceRewrites: sourceRewrites,
            itemRewrites: itemRewrites, report: &report
        )

        let reviewRewrites = mergeActive(
            reviews,
            groupedBy: { validDayKey($0.dayKey) },
            report: &report,
            mergingSupplemental: mergeReviewLegacyFileNames
        )
        try reconcileDiaryBlockReferences(
            scope: scope,
            isCancelled: isCancelled,
            reviews: reviews,
            blocks: diaryBlocks,
            attachments: diaryAttachments,
            directRewrites: reviewRewrites,
            inspectAttachment: { attachment in
                if let savedPhotos { return try savedPhotos.inspect(attachment) }
                return try inspectDiaryAttachment(attachment.data)
            },
            report: &report
        )

        if scope == .closedSnapshot {
            reconcileTaskReferences(
                events: events,
                placements: placements,
                tasks: tasks,
                report: &report
            )
        }
        reconcileChecklistReferences(
            scope: scope,
            tasks: tasks,
            items: checklistItems,
            report: &report
        )
        reconcileMemoReferences(
            scope: scope,
            memos: memos,
            drawings: memoDrawings,
            checklistItems: memoChecklistItems,
            report: &report
        )

        if backfillLegacyTaskActivity {
            let backfillReport = try TaskActivityBackfillService
                .backfillLegacyCompletions(in: context)
            report.insertedRecords += backfillReport.insertedActivities
        }
        let activityReport = try TaskActivityIntegrityService.reconcile(
            in: context, isCancelled: isCancelled
        )
        report.mergedRecords += activityReport.mergedRecords
        report.normalizedFields += activityReport.normalizedFields
        report.supersededRecords += activityReport.supersededRecords

        let progressReport = try TaskProgressEventIntegrityService.reconcile(in: context, isCancelled: isCancelled)
        report.mergedRecords += progressReport.mergedRecords
        report.normalizedFields += progressReport.normalizedFields
        report.supersededRecords += progressReport.supersededRecords

        let focusReport = try FocusSessionIntegrityService.reconcile(in: context, isCancelled: isCancelled)
        report.mergedRecords += focusReport.mergedRecords
        report.normalizedFields += focusReport.normalizedFields
        report.supersededRecords += focusReport.supersededRecords

        if isCancelled() { throw CancellationError() }
        let compatibilityReport = try TaskProgressCompatibilityService.reconcile(
            tasks: tasks,
            in: context
        )
        report.insertedRecords += compatibilityReport.insertedBoundaries

        if isCancelled() { throw CancellationError() }
        if report.hasChanges && saveChanges {
            try context.save()
        }
        return report
    }

    @MainActor
    @discardableResult
    public static func reconcileCalendarEvents(
        logicalID: UUID,
        context: ModelContext,
        saveChanges: Bool = true
    ) throws -> Report {
        let targetID = logicalID
        let events = try context.fetch(FetchDescriptor<CalendarEvent>(
            predicate: #Predicate<CalendarEvent> { event in
                event.id == targetID
            }
        ))
        var report = Report()
        _ = mergeActive(
            events,
            groupedBy: { $0.id },
            report: &report
        )
        let dayKeys = IntegrityDayKeyLookup()
        normalizeActive(events, with: { normalizeEvent($0, dayKeys: dayKeys) }, report: &report)
        if report.hasChanges && saveChanges {
            try context.save()
        }
        return report
    }
}
