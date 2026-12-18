import Foundation
import SwiftData

/// The presented sheet owns values. A live row can disappear from the query or
/// be invalidated by another writer while the user is still typing.
@available(watchOS 11, *)
public struct CalendarEventEditSnapshot: Equatable, Sendable {
    public let id: UUID
    public let instanceID: UUID
    public let draft: CalendarEventReuseDraft
    fileprivate let row: PersistentIdentifier
    fileprivate let startKey: String
    fileprivate let endKey: String
    fileprivate let retired: Bool

    public init(_ event: CalendarEvent) {
        id = event.id
        instanceID = event.instanceID
        row = event.persistentModelID
        retired = event.supersededAt != nil
        startKey = event.startDayKey
        endKey = event.endDayKey
        draft = CalendarEventReuseDraft(
            title: event.title, startAt: event.startAt, endAt: event.endAt,
            note: event.note, color: event.color
        )
    }
}

@available(watchOS 11, *)
public struct CalendarEventEditConflict: Error, Identifiable {
    public enum Reason: Equatable, Sendable {
        case deleted, inactive, replaced, ambiguous, changed, fields([Field])
    }

    public enum Field: String, Sendable {
        case title = "이름"
        case interval = "기간"
        case note = "메모"
        case color = "색상"
    }

    public let id = UUID()
    public let reason: Reason
    public let latest: CalendarEventReuseDraft?
}

@available(watchOS 11, *)
@MainActor
public enum CalendarEventEditing {
    public enum ValidationError: Error { case invalidDraft }

    /// Save only the fields edited here. The two dates and their keys form one
    /// value, so concurrent changes cannot produce an unintended date range.
    public static func save(
        _ draft: CalendarEventReuseDraft, original: CalendarEventEditSnapshot,
        in context: ModelContext, now: Date = Date()
    ) throws {
        guard let input = normalized(draft) else { throw ValidationError.invalidDraft }
        let expected = try PersistenceCommandService.perform(in: context) {
            let current = try activeRow(original, in: context)
            let latest = CalendarEventEditSnapshot(current)
            guard let base = normalized(original.draft), let saved = normalized(latest.draft) else {
                throw CalendarEventEditConflict(reason: .changed, latest: latest.draft)
            }
            var conflicts: [CalendarEventEditConflict.Field] = []
            func shouldWrite<T: Equatable>(
                _ field: CalendarEventEditConflict.Field, _ old: T, _ new: T, _ stored: T
            ) -> Bool {
                guard old != new, new != stored else { return false }
                if old != stored { conflicts.append(field) }
                return true
            }

            let title = shouldWrite(.title, base.title, input.title, saved.title)
            let interval = shouldWrite(
                .interval, [base.startAt, base.endAt], [input.startAt, input.endAt],
                [saved.startAt, saved.endAt]
            )
            let note = shouldWrite(.note, base.note, input.note, saved.note)
            let color = shouldWrite(
                .color, CalendarEventReuseRules.effectiveColor(base.color),
                CalendarEventReuseRules.effectiveColor(input.color),
                CalendarEventReuseRules.effectiveColor(saved.color)
            )
            guard conflicts.isEmpty else {
                throw CalendarEventEditConflict(reason: .fields(conflicts), latest: latest.draft)
            }
            if title { current.title = input.title }
            if interval {
                current.startAt = input.startAt
                current.endAt = input.endAt
                current.startDayKey = input.startDayKey
                current.endDayKey = input.endDayKey
            }
            if note { current.note = input.note }
            if color { current.color = input.color }
            if title || interval || note || color {
                current.updatedAt = max(now, current.updatedAt.addingTimeInterval(0.001))
            }
            return CalendarEventEditSnapshot(current)
        }
        // Also check after didSave observers ran. Never tell the editor that a
        // write to a newly retired row is a successful update of the visible row.
        let reader = ModelContext(context.container)
        let committed = try representative(expected, in: reader)
        guard committed == expected else {
            throw CalendarEventEditConflict(reason: .changed, latest: committed.draft)
        }
    }

    public static func saveCopy(_ draft: CalendarEventReuseDraft, in context: ModelContext) throws {
        guard let copy = CalendarEventReuseRules.makeIndependentEvent(from: draft) else {
            throw ValidationError.invalidDraft
        }
        try PersistenceCommandService.perform(in: context) { context.insert(copy) }
    }

    @discardableResult
    public static func delete(_ original: CalendarEventEditSnapshot, in context: ModelContext) throws -> Int {
        try PersistenceCommandService.perform(in: context) {
            let event = try activeRow(original, in: context, deleting: true)
            let tasks = try BoundedQueryService.tasksLinked(toEventID: original.id, in: context)
            let count = CalendarEventRules.detachTasks(fromEventID: original.id, in: tasks)
            context.delete(event)
            return count
        }
    }

    private static func normalized(_ draft: CalendarEventReuseDraft) -> CalendarEventRules.EventDraft? {
        CalendarEventRules.normalizedDraft(
            title: draft.title, startAt: draft.startAt, endAt: draft.endAt,
            note: draft.note, color: draft.color
        )
    }

    private static func activeRow(
        _ original: CalendarEventEditSnapshot, in context: ModelContext, deleting: Bool = false
    ) throws -> CalendarEvent {
        let reader = ModelContext(context.container)
        let latest = try representative(original, in: reader, deleting: deleting)
        let rows = try versions(original.id, in: context)
        guard let row = rows.first(where: { $0.persistentModelID == latest.row }),
              CalendarEventEditSnapshot(row) == latest, !deleting || original == latest else {
            throw CalendarEventEditConflict(reason: .changed, latest: latest.draft)
        }
        return row
    }

    private static func representative(
        _ original: CalendarEventEditSnapshot, in context: ModelContext, deleting: Bool = false
    ) throws -> CalendarEventEditSnapshot {
        let rows = try versions(original.id, in: context)
        let active = rows.filter { $0.supersededAt == nil }
        guard let winner = CalendarEventRules.activeRepresentatives(in: active).first else {
            throw CalendarEventEditConflict(reason: rows.isEmpty ? .deleted : .inactive, latest: nil)
        }
        let latest = CalendarEventEditSnapshot(winner)
        guard active.filter({ $0.instanceID == original.instanceID }).count <= 1 else {
            throw CalendarEventEditConflict(reason: .ambiguous, latest: latest.draft)
        }
        guard !original.retired, latest.instanceID == original.instanceID, latest.row == original.row else {
            throw CalendarEventEditConflict(reason: .replaced, latest: latest.draft)
        }
        guard !deleting || active.count == 1 else {
            throw CalendarEventEditConflict(reason: .ambiguous, latest: latest.draft)
        }
        return latest
    }

    private static func versions(_ id: UUID, in context: ModelContext) throws -> [CalendarEvent] {
        var query = FetchDescriptor<CalendarEvent>(predicate: #Predicate { $0.id == id })
        query.includePendingChanges = false
        return try context.fetch(query)
    }
}
