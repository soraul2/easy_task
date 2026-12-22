import Foundation
import SwiftData

@available(watchOS 11, *)
public enum EasyTaskSchemaV12: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(12, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        EasyTaskSchemaV11.models.filter {
            $0 != EasyTaskSchemaV5.Task.self && $0 != EasyTaskSchemaV11.TaskTemplate.self
        } + [Task.self, TaskTemplate.self, SavedTaskCategory.self, SavedTaskRemoval.self]
    }

    @Model
    public final class TaskTemplate {
        public var id: UUID = UUID()
        public var instanceID: UUID = UUID()
        public var seedKey: String?
        public var name: String = ""
        public var isFavorite: Bool = false
        public var quickEntryAlias: String?

        // nil identifies templates created by versions without explicit library roles.
        public var libraryRoleRaw: String?
        public var savedItemId: UUID?
        public var createdFromTaskId: UUID?
        public var listingStateRaw: String?
        public var listingUpdatedAt: Date?
        public var categoryId: UUID?
        public var categoryUpdatedAt: Date?
        public var createdAt: Date = Date()
        public var updatedAt: Date = Date()
        public var supersededAt: Date?

        public init(
            id: UUID = UUID(), instanceID: UUID = UUID(), seedKey: String? = nil,
            name: String, isFavorite: Bool = false, quickEntryAlias: String? = nil,
            createdAt: Date = Date(), updatedAt: Date = Date(), supersededAt: Date? = nil
        ) {
            self.id = id
            self.instanceID = instanceID
            self.seedKey = seedKey
            self.name = name
            self.isFavorite = isFavorite
            self.quickEntryAlias = quickEntryAlias
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.supersededAt = supersededAt
        }
    }

    @Model
    public final class Task {
        public var id: UUID = UUID()
        public var instanceID: UUID = UUID()
        public var title: String = ""
        public var note: String?

        public var status: String = TaskStatus.todo.rawValue
        public var plannedAt: Date = Date()
        public var plannedDayKey: String = ""
        public var order: Double = 0

        public var eventId: UUID?
        public var templatePlacementId: UUID?
        // A placement may be removed independently of provenance or reuse.
        public var sourceTemplateItemId: UUID?
        public var savedTaskId: UUID?
        public var savedLinkUpdatedAt: Date?
        public var priority: String?
        public var tags: [String] = []
        public var estimatedMinutes: Int?
        public var reminderAt: Date?

        public var createdAt: Date = Date()
        public var updatedAt: Date = Date()
        public var completedAt: Date?
        public var completedDayKey: String?
        public var archivedAt: Date?
        public var archivedDayKey: String?
        public var supersededAt: Date?

        public init(
            id: UUID = UUID(),
            instanceID: UUID = UUID(),
            title: String,
            note: String? = nil,
            status: TaskStatus = .todo,
            plannedAt: Date,
            order: Double,
            eventId: UUID? = nil,
            templatePlacementId: UUID? = nil,
            priority: TaskPriority? = nil,
            tags: [String] = [],
            estimatedMinutes: Int? = nil,
            reminderAt: Date? = nil,
            createdAt: Date = Date(),
            updatedAt: Date = Date(),
            supersededAt: Date? = nil
        ) {
            self.id = id
            self.instanceID = instanceID
            self.title = title
            self.note = note
            self.status = status.rawValue
            self.plannedAt = plannedAt
            self.plannedDayKey = DayKey.key(for: plannedAt)
            self.order = order
            self.eventId = eventId
            self.templatePlacementId = templatePlacementId
            self.priority = priority?.rawValue
            self.tags = tags
            self.estimatedMinutes = estimatedMinutes
            self.reminderAt = reminderAt
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.supersededAt = supersededAt
        }
    }

    @Model
    public final class SavedTaskCategory {
        #Index<SavedTaskCategory>([\.id], [\.parentId])

        public var id: UUID = UUID()
        public var instanceID: UUID = UUID()
        public var parentId: UUID?
        public var name: String = ""
        public var order: Double = 0
        public var removedAt: Date?
        public var replacementId: UUID?
        public var createdAt: Date = Date()
        public var updatedAt: Date = Date()
        public var supersededAt: Date?

        public init(id: UUID = UUID(), instanceID: UUID = UUID(), name: String,
                    parentId: UUID? = nil, order: Double = 0, now: Date = Date()) {
            self.id = id
            self.instanceID = instanceID
            self.name = name
            self.parentId = parentId
            self.order = order
            self.createdAt = now
            self.updatedAt = now
        }
    }

    /// A missing CloudKit parent is not proof of deletion. Only an explicit
    /// removal produces this durable, content-free marker keyed by source ID.
    @Model
    public final class SavedTaskRemoval {
        #Index<SavedTaskRemoval>([\.id])

        public var id: UUID = UUID()
        public var instanceID: UUID = UUID()
        public var createdAt: Date = Date()
        public var updatedAt: Date = Date()
        public var supersededAt: Date?

        public init(id: UUID, instanceID: UUID = UUID(), now: Date = Date()) {
            self.id = id
            self.instanceID = instanceID
            self.createdAt = now
            self.updatedAt = now
        }
    }
}
