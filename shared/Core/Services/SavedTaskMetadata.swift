import CryptoKit
import Foundation
import SwiftData

/// A value snapshot can also cross the watchOS 10 companion boundary. A
/// missing source is a transient read, never permission to create a copy.
public struct SavedTaskBookmark: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case unsaved, saved, hidden, pending, removed
    }
    public let state: State
    public let sourceID: UUID?
    public let version: Date?
    public let itemID: UUID?

    public init(_ state: State, sourceID: UUID? = nil, version: Date? = nil, itemID: UUID? = nil) {
        self.state = state
        self.sourceID = sourceID
        self.version = version
        self.itemID = itemID
    }

    public var isSaved: Bool { state == .saved }
    public var requiresNewOriginal: Bool { state == .unsaved || state == .removed }
    public var accessibilityValue: String {
        switch state {
        case .unsaved: "저장되지 않음"
        case .saved: "저장됨"
        case .hidden: "저장 해제됨"
        case .pending: "저장 상태 확인 중"
        case .removed: "원본 삭제됨"
        }
    }
}

enum SavedTaskRole: String {
    case library, shared, routine
}

enum SavedTaskListing: String {
    case listed, hidden, removed
}

@available(watchOS 11, *)
extension TaskTemplate {
    var isLibraryOnly: Bool { libraryRoleRaw == SavedTaskRole.library.rawValue }

    // A shared original's alias always belongs to its pinned saved task.
    // Only an explicitly designated routine can apply several tasks at once.
    var routineAlias: String? {
        guard libraryRoleRaw == SavedTaskRole.routine.rawValue,
              listingStateRaw == nil, savedItemId == nil else { return nil }
        return SavedTaskShortcutRules.aliasKey(quickEntryAlias)
    }

    var listing: SavedTaskListing? {
        if let listingStateRaw { return SavedTaskListing(rawValue: listingStateRaw) }
        return libraryRoleRaw == nil ? .listed : nil
    }

    /// Only pre-V12 templates infer membership from their child count.
    /// A shared template is permanently pinned to one designated child.
    func libraryItem(in children: [TaskTemplateItem], includeHidden: Bool = false) -> TaskTemplateItem? {
        guard supersededAt == nil, listing == .listed || (includeHidden && listing == .hidden) else {
            return nil
        }
        let candidate: TaskTemplateItem?
        if libraryRoleRaw == nil {
            candidate = children.count == 1 ? children.first : nil
        } else {
            guard libraryRoleRaw == SavedTaskRole.shared.rawValue || (isLibraryOnly && children.count == 1)
            else { return nil }
            candidate = children.first { $0.id == savedItemId }
        }
        guard let candidate, candidate.templateId == id,
              !candidate.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return candidate
    }

    func pinIfLegacy(_ item: TaskTemplateItem, at now: Date) {
        guard libraryRoleRaw == nil, item.templateId == id else { return }
        libraryRoleRaw = SavedTaskRole.shared.rawValue
        savedItemId = item.id
        listingStateRaw = SavedTaskListing.listed.rawValue
        listingUpdatedAt = now
    }

    func setListing(_ state: SavedTaskListing, at now: Date) {
        listingStateRaw = state.rawValue
        listingUpdatedAt = SavedTaskMetadata.nextDate(after: listingUpdatedAt, now: now)
    }

    func assignCategory(_ target: UUID?, at now: Date) {
        guard categoryId != target else { return }
        categoryId = target
        categoryUpdatedAt = SavedTaskMetadata.nextDate(after: categoryUpdatedAt, now: now)
    }
}

@available(watchOS 11, *)
enum SavedTaskMetadata {
    static func nextDate(after last: Date?, now: Date) -> Date {
        guard let last, last.timeIntervalSinceReferenceDate.isFinite else { return now }
        return max(now, last.addingTimeInterval(0.001))
    }

    static func sourceID(for taskID: UUID, replacing deleted: UUID? = nil) -> UUID {
        id("source", taskID.uuidString + (deleted.map { "|" + $0.uuidString } ?? ""))
    }

    /// Stable logical IDs for first-save races. instanceID remains independent.
    static func id(_ namespace: String, _ key: String) -> UUID {
        let seed = "PlanBase.saved.v1|\(namespace)|\(key)"
        var bytes = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    static func representatives<Record: IntegrityRecord>(_ rows: [Record]) -> [Record] {
        var result: [UUID: Record] = [:]
        for row in rows where row.supersededAt == nil {
            if let current = result[row.id], !DataIntegrityService.scalarPrecedes(current, row) { continue }
            result[row.id] = row
        }
        return Array(result.values)
    }

    // Compare every physical copy of the candidate logical IDs, including a
    // more recent copy that may already have moved to another routine.
    static func currentItems(from seeds: [TaskTemplateItem], in context: ModelContext) throws -> [TaskTemplateItem] {
        let ids = Array(Set(seeds.map(\.id)))
        var copies: [TaskTemplateItem] = []
        for start in stride(from: 0, to: ids.count, by: 200) {
            let batch = Array(ids[start..<min(start + 200, ids.count)])
            copies += try SavedTaskLibraryService.fetchPages(FetchDescriptor<TaskTemplateItem>(
                predicate: #Predicate { $0.supersededAt == nil && batch.contains($0.id) },
                sortBy: [SortDescriptor(\TaskTemplateItem.instanceID)]), in: context)
        }
        return representatives(copies)
    }

    static func removed(_ id: UUID, in context: ModelContext) throws -> Bool {
        var descriptor = FetchDescriptor<SavedTaskRemoval>(
            predicate: #Predicate { $0.id == id && $0.supersededAt == nil })
        descriptor.fetchLimit = 1
        return try !context.fetch(descriptor).isEmpty
    }

    static func markRemoved(id: UUID, in context: ModelContext, now: Date) throws {
        if try !removed(id, in: context) {
            context.insert(SavedTaskRemoval(id: id, now: now))
        }
    }
}
