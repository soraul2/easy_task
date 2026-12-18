import Foundation
import SwiftData

/// Values captured when the editor opens, before any field is changed.
/// Checklist loading completes this baseline without refreshing the task values.
@available(watchOS 11, *)
public struct TaskEditingSnapshot: Equatable {
    public let taskID: UUID
    fileprivate let taskVersion: TaskVersion
    fileprivate var checklistVersions: [ChecklistVersion]?

    public init(task: Task) {
        taskID = task.id
        taskVersion = TaskVersion(task)
    }

    public func includingChecklist(_ items: [TaskChecklistItem]) -> Self {
        var result = self
        result.checklistVersions = Self.versions(of: items)
        return result
    }

    fileprivate static func versions(of items: [TaskChecklistItem]) -> [ChecklistVersion] {
        items.filter { $0.supersededAt == nil }
            .map(ChecklistVersion.init)
            .sorted { $0.instanceID.uuidString < $1.instanceID.uuidString }
    }

    fileprivate struct TaskVersion: Equatable {
        var instanceID: UUID
        var draft: TaskEditorDraftSnapshot
        var rawStatus: String
        var rawPriority: String?
        var rawReminderAt: Date?
        var plannedDayKey: String
        var order: Double
        var eventID: UUID?
        var templatePlacementID: UUID?
        var createdAt: Date
        var updatedAt: Date
        var completedAt: Date?
        var completedDayKey: String?
        var archivedAt: Date?
        var archivedDayKey: String?

        init(_ task: Task) {
            instanceID = task.instanceID
            draft = TaskEditorDraftSnapshot(task: task)
            rawStatus = task.status
            rawPriority = task.priority
            rawReminderAt = task.reminderAt
            plannedDayKey = task.plannedDayKey
            order = task.order
            eventID = task.eventId
            templatePlacementID = task.templatePlacementId
            createdAt = task.createdAt
            updatedAt = task.updatedAt
            completedAt = task.completedAt
            completedDayKey = task.completedDayKey
            archivedAt = task.archivedAt
            archivedDayKey = task.archivedDayKey
        }
    }

    fileprivate struct ChecklistVersion: Equatable {
        var id: UUID
        var instanceID: UUID
        var taskID: UUID
        var title: String
        var isCompleted: Bool
        var order: Double
        var createdAt: Date
        var updatedAt: Date
        var completedAt: Date?

        init(_ item: TaskChecklistItem) {
            id = item.id
            instanceID = item.instanceID
            taskID = item.taskId
            title = item.title
            isCompleted = item.isCompleted
            order = item.order
            createdAt = item.createdAt
            updatedAt = item.updatedAt
            completedAt = item.completedAt
        }
    }
}

/// A task detail draft is an explicit replacement. Refuse a stale replacement
/// rather than reverting status/date changes or deleting newly imported children.
@MainActor
@available(watchOS 11, *)
public enum TaskEditingService {
    public enum Failure: LocalizedError, Equatable {
        case unavailable, changed, checklistNotLoaded, emptyTitle, reminderExpired

        public var errorDescription: String? {
            switch self {
            case .unavailable:
                "작업이 삭제되었거나 사용할 수 없어요. 작성 내용은 유지됩니다."
            case .changed:
                "다른 곳에서 작업이나 체크리스트가 변경됐어요. 작성 내용은 유지됩니다. 필요한 내용을 복사한 뒤 취소하고 작업을 다시 열어 최신 내용을 확인해 주세요."
            case .checklistNotLoaded:
                "체크리스트를 불러온 뒤 다시 저장해 주세요."
            case .emptyTitle:
                "작업 제목을 입력해 주세요."
            case .reminderExpired:
                "알림 시각은 현재보다 이후로 선택해 주세요."
            }
        }
    }

    @discardableResult
    public static func save(
        original: TaskEditingSnapshot,
        draft: TaskEditorDraftSnapshot,
        updatesReminder: Bool = true,
        requiresFutureReminder: Bool = false,
        in context: ModelContext,
        now: Date = Date(),
        beforeSave: () throws -> Void = {}
    ) throws -> Task {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw Failure.emptyTitle }
        let estimate = try TaskEstimateRules.parse(draft.estimatedMinutesText)
        guard let originalChecklist = original.checklistVersions else { throw Failure.checklistNotLoaded }

        return try PersistenceCommandService.perform(in: context) {
            let candidates = try context.fetch(BoundedQueryService.taskCandidatesDescriptor(id: original.taskID))
            guard let task = BoundedQueryService.representativeTask(from: candidates) else { throw Failure.unavailable }
            // Only visible versions participate in the draft comparison.
            // Explicit removals also need to identify retired copies.
            let checklist = try TaskChecklistService.allItems(for: task.id, in: context)
            guard TaskEditingSnapshot.TaskVersion(task) == original.taskVersion,
                  TaskEditingSnapshot.versions(of: checklist) == originalChecklist
            else { throw Failure.changed }

            let reminderAt = TaskReminderRules.normalizedDate(draft.reminderAt)
            if requiresFutureReminder, draft.status != .done,
               reminderAt.map({ $0 > now }) != true { throw Failure.reminderExpired }

            let oldStatus = TaskStatus(rawValue: task.status) ?? .todo
            let newDate = DayKey.startOfDay(for: draft.plannedDate)
            let newDayKey = DayKey.key(for: newDate)
            let needsMove = task.plannedDayKey != newDayKey || oldStatus != draft.status
            let order = needsMove
                ? try BoundedQueryService.nextOrder(in: context, dayKey: newDayKey, status: draft.status)
                : nil
            if oldStatus != draft.status {
                try TaskLifecycleService.applyStatus(draft.status, to: task, in: context, now: now)
            }
            if needsMove { TaskRules.move(task, to: newDate, order: order, now: now) }
            if updatesReminder { _ = TaskRules.setReminder(reminderAt, on: task, now: now) }
            let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
            task.title = title
            task.note = note.isEmpty ? nil : note
            task.priority = draft.priority?.rawValue
            task.estimatedMinutes = estimate
            var seenTags = Set<String>()
            task.tags = draft.tagsText.split(separator: ",").compactMap { rawTag in
                let tag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
                return !tag.isEmpty && seenTags.insert(tag).inserted ? tag : nil
            }
            task.updatedAt = now
            var checklistDrafts = draft.checklist
            let pendingTitle = draft.pendingChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !pendingTitle.isEmpty {
                checklistDrafts.append(ChecklistItemDraft(title: pendingTitle,
                    order: (checklistDrafts.map(\.order).max() ?? 0) + 100))
            }
            TaskChecklistService.replaceItems(for: task.id, drafts: checklistDrafts,
                existingItems: checklist, in: context, now: now)
            try beforeSave()
            return task
        }
    }
}
