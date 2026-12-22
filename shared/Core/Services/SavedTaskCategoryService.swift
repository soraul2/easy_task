
import Foundation
import SwiftData

public struct SavedTaskCategoryInfo: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let parentID: UUID?
    public let path: String
    public let order: Double
    public let needsReview: Bool
    public let modifiedAt: Date?

    static func label(id: UUID?, path: String?) -> String {
        path ?? (id == nil ? "미분류" : "분류 확인 중")
    }

    public var systemImage: String {
        switch name {
        case "일상": "house"
        case "업무": "briefcase"
        case "학습": "graduationcap"
        case "건강": "heart"
        default: "folder"
        }
    }
}

public enum SavedTaskCategoryFilter: Hashable, Sendable {
    case all, unclassified, category(UUID)

    var categoryID: UUID? {
        if case let .category(id) = self { return id }
        return nil
    }

    func includes(_ id: UUID?, parentID: UUID?) -> Bool {
        switch self {
        case .all: true
        case .unclassified: id == nil
        case .category(let selected): id == selected || parentID == selected
        }
    }
}

/// Keep the category version shown at selection time, even across a sync refresh.
@available(watchOS 11, *)
struct TemplateCategoryTarget: Identifiable, Equatable {
    let id: UUID
    let categoryID: UUID?
    let categoryVersion: Date?

    init(_ template: TaskTemplate) {
        id = template.id
        categoryID = template.categoryId
        categoryVersion = template.categoryUpdatedAt
    }
}

@MainActor
@available(watchOS 11, *)
public enum SavedTaskCategoryService {
    public enum Failure: LocalizedError {
        case missing, invalidParent, invalidName, duplicate, changed
        public var errorDescription: String? {
            switch self {
            case .missing: "분류를 찾을 수 없어요. 목록을 새로 확인해 주세요."
            case .invalidParent: "상위 분야와 세부 분류까지 두 단계로 나눌 수 있어요."
            case .invalidName: "분류 이름을 1~40자로 입력해 주세요."
            case .duplicate: "여기에 같은 이름의 분류가 있어요."
            case .changed: "다른 곳에서 분류가 변경됐어요. 최신 목록에서 다시 확인해 주세요."
            }
        }
    }

    // These suggestions cost no writes on launch. Only a selected path is
    // materialized, with the same IDs offline on all devices.
    private static let presets: [SavedTaskCategoryInfo] = {
        let fields = [
            ("일상", ["집안일", "장보기", "생활비"]),
            ("업무", ["회의", "기획", "보고"]),
            ("학습", ["외국어", "독서", "자격증"]),
            ("건강", ["운동", "식사", "진료"])
        ]
        var result = [SavedTaskCategoryInfo]()
        for (index, field) in fields.enumerated() {
            let id = SavedTaskMetadata.id("category", field.0)
            result.append(.init(id: id, name: field.0, parentID: nil, path: field.0,
                                order: Double(index + 1) * 100, needsReview: false, modifiedAt: nil))
            for (childIndex, name) in field.1.enumerated() {
                result.append(.init(id: SavedTaskMetadata.id("category", field.0 + "/" + name),
                                    name: name, parentID: id, path: field.0 + " › " + name,
                                    order: Double(childIndex + 1) * 100, needsReview: false, modifiedAt: nil))
            }
        }
        return result
    }()

    private struct Catalog {
        var rows: [UUID: SavedTaskCategory] = [:]
        var options: [SavedTaskCategoryInfo] = []

        @MainActor init(_ context: ModelContext) throws {
            let records = try SavedTaskLibraryService.fetchPages(FetchDescriptor<SavedTaskCategory>(
                predicate: #Predicate { $0.supersededAt == nil },
                sortBy: [SortDescriptor(\SavedTaskCategory.instanceID)]), in: context)
            for row in SavedTaskMetadata.representatives(records) { rows[row.id] = row }
            var values = SavedTaskCategoryService.presets.filter { rows[$0.id] == nil }
            for row in rows.values where row.removedAt == nil {
                values.append(.init(id: row.id, name: row.name, parentID: row.parentId,
                                    path: row.name, order: row.order, needsReview: false, modifiedAt: row.updatedAt))
            }
            let parents = Dictionary(uniqueKeysWithValues: values.filter { $0.parentID == nil }.map { ($0.id, $0) })
            func ordered(_ a: SavedTaskCategoryInfo, _ b: SavedTaskCategoryInfo) -> Bool {
                a.order == b.order ? a.id.uuidString < b.id.uuidString : a.order < b.order
            }
            let children = Dictionary(grouping: values.filter { $0.parentID != nil }, by: \.parentID)
            for parent in parents.values.sorted(by: ordered) {
                options.append(parent)
                for child in (children[parent.id] ?? []).sorted(by: ordered) {
                    options.append(.init(id: child.id, name: child.name, parentID: parent.id,
                        path: parent.name + " › " + child.name, order: child.order,
                        needsReview: false, modifiedAt: child.modifiedAt))
                }
            }
            // Partial imports and conflicting moves must not create recursion or
            // make the original inaccessible. A user can repair these in Manage.
            for row in values.sorted(by: ordered) {
                guard let parent = row.parentID, parents[parent] == nil else { continue }
                options.append(.init(id: row.id, name: row.name, parentID: parent,
                    path: "분류 확인 중 › " + row.name, order: row.order, needsReview: true,
                    modifiedAt: row.modifiedAt))
            }
        }

        func option(_ id: UUID) throws -> SavedTaskCategoryInfo {
            guard let value = options.first(where: { $0.id == id }) else { throw Failure.missing }
            return value
        }

        @discardableResult
        mutating func materialize(_ id: UUID, in context: ModelContext, repairing: Bool = false) throws -> SavedTaskCategory {
            let value = try option(id)
            guard repairing || !value.needsReview else { throw Failure.invalidParent }
            if let row = rows[id] { return row }
            if let parent = value.parentID { try materialize(parent, in: context) }
            let row = SavedTaskCategory(id: value.id, name: value.name, parentId: value.parentID, order: value.order)
            rows[id] = row
            context.insert(row)
            return row
        }
    }

    public static func load(in context: ModelContext) throws -> [SavedTaskCategoryInfo] {
        try Catalog(context).options
    }

    static func ensure(_ id: UUID?, in context: ModelContext) throws {
        guard let id else { return }
        var catalog = try Catalog(context)
        try catalog.materialize(id, in: context)
    }

    /// In an editor, .all preserves the current assignment and .unclassified clears it.
    static func apply(_ change: SavedTaskCategoryFilter, to template: TaskTemplate, in context: ModelContext) throws {
        guard change != .all else { return }
        try ensure(change.categoryID, in: context)
        template.assignCategory(change.categoryID, at: Date())
    }

    public static func impact(of id: UUID, in categories: [SavedTaskCategoryInfo]) -> Set<UUID> {
        Set(categories.filter { $0.parentID == id && !$0.needsReview }.map(\.id)).union([id])
    }

    @discardableResult
    public static func save(original: SavedTaskCategoryInfo? = nil, name: String, parentID: UUID?,
                            in context: ModelContext) throws -> UUID {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !title.isEmpty, title.count <= 40, !title.contains(where: \.isNewline) else { throw Failure.invalidName }
        return try PersistenceCommandService.perform(in: context) {
            var catalog = try Catalog(context)
            if let original {
                guard try catalog.option(original.id) == original else { throw Failure.changed }
            }
            if let parentID {
                let parent = try catalog.option(parentID)
                guard parent.parentID == nil, parentID != original?.id,
                      original.map({ id in !catalog.options.contains { $0.parentID == id.id } }) ?? true
                else { throw Failure.invalidParent }
                try catalog.materialize(parentID, in: context)
            }
            let siblings = catalog.options.filter { $0.parentID == parentID && $0.id != original?.id }
            guard !siblings.contains(where: { $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame })
            else { throw Failure.duplicate }
            let order = (siblings.map(\.order).max() ?? 0) + 100
            if let original {
                let row = try catalog.materialize(original.id, in: context, repairing: true)
                if row.parentId != parentID { row.order = order }
                row.name = title
                row.parentId = parentID
                row.updatedAt = SavedTaskMetadata.nextDate(after: row.updatedAt, now: Date())
                return row.id
            }
            let row = SavedTaskCategory(name: title, parentId: parentID, order: order)
            context.insert(row)
            return row.id
        }
    }

    public static func move(_ original: SavedTaskCategoryInfo, by offset: Int, in context: ModelContext) throws {
        try PersistenceCommandService.perform(in: context) {
            var catalog = try Catalog(context)
            var siblings = catalog.options.filter { $0.parentID == original.parentID }
            guard let index = siblings.firstIndex(of: original), [-1, 1].contains(offset),
                  siblings.indices.contains(index + offset) else { throw Failure.changed }
            siblings.swapAt(index, index + offset)
            let now = Date()
            for (position, entry) in siblings.enumerated() {
                let order = Double(position + 1) * 100
                guard entry.order != order else { continue }
                let row = try catalog.materialize(entry.id, in: context)
                row.order = order
                row.updatedAt = SavedTaskMetadata.nextDate(after: row.updatedAt, now: now)
            }
        }
    }

    private static func affectedTemplates(in context: ModelContext, categoryIDs: Set<UUID>) throws -> [TaskTemplate] {
        let templates = try SavedTaskLibraryService.fetchPages(FetchDescriptor<TaskTemplate>(
            predicate: #Predicate { $0.supersededAt == nil && $0.categoryId != nil },
            sortBy: [SortDescriptor(\TaskTemplate.instanceID)]), in: context).filter {
                $0.categoryId.map(categoryIDs.contains) == true
            }
        guard templates.contains(where: \.isLibraryOnly) else { return templates }
        let markers = try SavedTaskLibraryService.fetchPages(FetchDescriptor<SavedTaskRemoval>(
            predicate: #Predicate { $0.supersededAt == nil },
            sortBy: [SortDescriptor(\SavedTaskRemoval.instanceID)]), in: context)
        let removed = Set(markers.map(\.id))
        // Removing a saved item does not remove its shared routine.
        return templates.filter { !$0.isLibraryOnly || ($0.listing != .removed && !removed.contains($0.id)) }
    }

    static func affectedSourceIDs(in context: ModelContext, categoryIDs: Set<UUID>) throws -> Set<UUID> {
        Set(try affectedTemplates(in: context, categoryIDs: categoryIDs).map(\.id))
    }

    public static func remove(_ original: SavedTaskCategoryInfo, movingTo replacement: UUID?,
                              expectedIDs: Set<UUID>, expectedSourceIDs: Set<UUID>? = nil,
                              in context: ModelContext) throws {
        try PersistenceCommandService.perform(in: context) {
            var catalog = try Catalog(context)
            let removing = impact(of: original.id, in: catalog.options)
            guard try catalog.option(original.id) == original, removing == expectedIDs else { throw Failure.changed }
            if let replacement {
                guard !removing.contains(replacement) else { throw Failure.invalidParent }
                try catalog.materialize(replacement, in: context)
            }
            let now = Date()
            // Materialize virtual children before masking their parent.
            let categories = try removing.map { try catalog.materialize($0, in: context, repairing: true) }
            let templates = try affectedTemplates(in: context, categoryIDs: removing)
            if let expectedSourceIDs, Set(templates.map(\.id)) != expectedSourceIDs { throw Failure.changed }
            for template in templates {
                template.assignCategory(replacement, at: now)
            }
            for row in categories {
                row.removedAt = SavedTaskMetadata.nextDate(after: row.updatedAt, now: now)
                row.replacementId = replacement
                row.updatedAt = row.removedAt ?? now
            }
        }
    }

    public static func assign(_ categoryID: UUID?, to sourceIDs: Set<UUID>, in context: ModelContext) throws {
        guard !sourceIDs.isEmpty else { return }
        try PersistenceCommandService.perform(in: context) {
            let batch = try SavedTaskLibraryService.sourceBatch(sourceIDs, in: context)
            guard batch.originals.count == sourceIDs.count else { throw Failure.changed }
            try ensure(categoryID, in: context)
            let now = Date()
            for (template, item) in batch.originals.values {
                template.pinIfLegacy(item, at: now)
                template.assignCategory(categoryID, at: now)
            }
        }
    }

    static func assign(_ categoryID: UUID?, toTemplates targets: [TemplateCategoryTarget],
                       in context: ModelContext) throws {
        guard !targets.isEmpty else { return }
        try PersistenceCommandService.perform(in: context) {
            let ids = targets.map(\.id)
            var current: [UUID: TaskTemplate] = [:]
            for start in stride(from: 0, to: ids.count, by: 180) {
                let batch = Array(ids[start..<min(ids.count, start + 180)])
                let rows = try SavedTaskLibraryService.fetchPages(FetchDescriptor<TaskTemplate>(
                    predicate: #Predicate { $0.supersededAt == nil && batch.contains($0.id) },
                    sortBy: [SortDescriptor(\TaskTemplate.instanceID)]), in: context)
                for row in SavedTaskMetadata.representatives(rows) where !row.isLibraryOnly {
                    current[row.id] = row
                }
            }
            guard current.count == targets.count, targets.allSatisfy({ target in
                current[target.id].map(TemplateCategoryTarget.init) == target
            }) else { throw Failure.changed }
            try ensure(categoryID, in: context)
            let now = Date()
            for row in current.values { row.assignCategory(categoryID, at: now) }
        }
    }
}
