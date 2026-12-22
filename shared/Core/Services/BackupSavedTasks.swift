import Foundation
import SwiftData

@available(watchOS 11, *)
extension SavedTaskCategoryDTO {
    init(_ row: SavedTaskCategory) {
        self.init(id: row.id, instanceID: row.instanceID, name: row.name, parentId: row.parentId,
                  order: row.order, createdAt: row.createdAt.timeIntervalSinceReferenceDate,
                  updatedAt: row.updatedAt.timeIntervalSinceReferenceDate,
                  removedAt: row.removedAt?.timeIntervalSinceReferenceDate, replacementId: row.replacementId)
    }
}

@available(watchOS 11, *)
extension SavedTaskCategory {
    convenience init(dto: SavedTaskCategoryDTO) {
        self.init(id: dto.id, instanceID: dto.instanceID, name: dto.name,
                  parentId: dto.parentId, order: dto.order, now: Date(timeIntervalSinceReferenceDate: dto.createdAt))
        applyCategory(dto)
    }

    func applyCategory(_ dto: SavedTaskCategoryDTO) {
        name = dto.name
        parentId = dto.parentId
        order = dto.order
        createdAt = min(createdAt, Date(timeIntervalSinceReferenceDate: dto.createdAt))
        updatedAt = Date(timeIntervalSinceReferenceDate: dto.updatedAt)
        removedAt = dto.removedAt.map(Date.init(timeIntervalSinceReferenceDate:))
        replacementId = dto.replacementId
    }
}

@available(watchOS 11, *)
extension SavedTaskRemovalDTO {
    init(_ row: SavedTaskRemoval) {
        self.init(id: row.id, instanceID: row.instanceID, createdAt: row.createdAt.timeIntervalSinceReferenceDate,
                  updatedAt: row.updatedAt.timeIntervalSinceReferenceDate)
    }
}

@available(watchOS 11, *)
extension SavedTaskRemoval {
    convenience init(dto: SavedTaskRemovalDTO) {
        self.init(id: dto.id, instanceID: dto.instanceID, now: Date(timeIntervalSinceReferenceDate: dto.createdAt))
        updatedAt = Date(timeIntervalSinceReferenceDate: dto.updatedAt)
    }
}

@available(watchOS 11, *)
extension BackupCodec {
    static func validateSavedLibrary(_ payload: BackupPayload) throws {
        func invalid(_ field: String) -> BackupServiceError { .inconsistentReference(field) }
        if payload.backupVersion >= 3, payload.savedTaskCategories == nil || payload.savedTaskRemovals == nil {
            throw invalid("savedTaskCategories / savedTaskRemovals")
        }
        let rows = payload.savedTaskCategories ?? []
        let markers = payload.savedTaskRemovals ?? []
        guard Set(rows.map(\.id)).count == rows.count, Set(rows.map(\.instanceID)).count == rows.count,
              Set(markers.map(\.id)).count == markers.count, Set(markers.map(\.instanceID)).count == markers.count,
              markers.allSatisfy({ $0.createdAt.isFinite && $0.updatedAt.isFinite }) else {
            throw invalid("SavedTaskCategory / SavedTaskRemoval")
        }
        let removed = Set(markers.map(\.id))
        let categories = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        var checked = Set<UUID>()
        for row in rows {
            guard row.order.isFinite, row.createdAt.isFinite, row.updatedAt.isFinite,
                  row.removedAt?.isFinite != false, row.removedAt != nil || row.replacementId == nil,
                  !row.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  row.name.count <= 40, !row.name.contains(where: \.isNewline) else {
                throw invalid("SavedTaskCategory \(row.id)")
            }
            if let id = row.parentId {
                guard let parent = categories[id], id != row.id,
                      row.removedAt != nil || (parent.parentId == nil && parent.removedAt == nil) else {
                    throw invalid("SavedTaskCategory.parentId")
                }
            }
            var seen = Set<UUID>()
            var next: UUID? = row.id
            while let id = next, !checked.contains(id) {
                guard seen.insert(id).inserted, let target = categories[id] else {
                    throw invalid("SavedTaskCategory.replacementId")
                }
                next = target.replacementId
            }
            checked.formUnion(seen)
        }
        let items = Dictionary(grouping: payload.taskTemplateItems, by: \.templateId)
        var valid = removed
        for source in payload.taskTemplates {
            let children = items[source.id] ?? []
            if let category = source.categoryId {
                guard let parent = categories[category], parent.removedAt == nil, source.categoryUpdatedAt != nil else {
                    throw invalid("TaskTemplate.categoryId")
                }
            }
            guard source.categoryUpdatedAt?.isFinite != false, source.listingUpdatedAt?.isFinite != false else {
                throw invalid("TaskTemplate.categoryUpdatedAt / listingUpdatedAt")
            }
            if source.libraryRoleRaw == nil || source.libraryRoleRaw == SavedTaskRole.routine.rawValue {
                // Category references are validated above for both routines and saved items.
                guard source.savedItemId == nil, source.listingStateRaw == nil, source.listingUpdatedAt == nil,
                      source.createdFromTaskId == nil else {
                    throw invalid("TaskTemplate.libraryRoleRaw")
                }
                if source.libraryRoleRaw == nil && children.count == 1 { valid.insert(source.id) }
                continue
            }
            guard let role = source.libraryRoleRaw.flatMap(SavedTaskRole.init(rawValue:)),
                  let listing = source.listingStateRaw.flatMap(SavedTaskListing.init(rawValue:)),
                  source.listingUpdatedAt != nil, let pinned = source.savedItemId else {
                throw invalid("TaskTemplate.listingStateRaw")
            }
            if listing == .removed {
                guard removed.contains(source.id), role == .shared else { throw invalid("SavedTaskRemoval.id") }
            } else {
                guard children.contains(where: { $0.id == pinned }), role == .shared || children.count == 1 else {
                    throw invalid("TaskTemplate.savedItemId")
                }
                valid.insert(source.id)
            }
        }
        // sourceTemplateItemId is historical provenance. Deleting a routine
        // legitimately removes that item while keeping the dated card.
        for task in payload.tasks {
            guard task.savedLinkUpdatedAt?.isFinite != false else { throw invalid("Task.savedLinkUpdatedAt") }
            if let id = task.savedTaskId, !valid.contains(id) || task.savedLinkUpdatedAt == nil {
                throw BackupServiceError.danglingReference(field: "Task.savedTaskId", id: id)
            }
        }
    }
}

@available(watchOS 11, *)
extension BackupPackageCodec {
    static func mergeLibraryCatalog(_ payload: BackupPayload, context: ModelContext,
                                    report: inout BackupPackageMergeReport) throws {
        let categories = try uniqueByInstanceID(context.fetch(FetchDescriptor<SavedTaskCategory>()),
                                                recordType: "SavedTaskCategory", instanceID: \.instanceID)
        for dto in payload.savedTaskCategories ?? [] {
            try Swift.Task.checkCancellation()
            guard let current = categories[dto.instanceID] else {
                context.insert(SavedTaskCategory(dto: dto))
                report.insertedRecords += 1
                continue
            }
            let local = SavedTaskCategoryDTO(current)
            guard current.id == dto.id else {
                throw BackupPackageError.identityCorruption(recordType: "SavedTaskCategory", instanceID: dto.instanceID)
            }
            if local.removedAt != nil && dto.removedAt == nil {
                report.preservedLocalRecords += 1
            } else if dto.updatedAt > local.updatedAt || (dto.removedAt != nil && local.removedAt == nil) {
                current.applyCategory(dto)
                current.supersededAt = nil
                report.updatedRecords += 1
            } else {
                if dto.updatedAt == local.updatedAt && (dto.parentId != local.parentId || dto.order != local.order
                    || dto.name != local.name || dto.removedAt != local.removedAt || dto.replacementId != local.replacementId) {
                    throw BackupPackageError.identityCorruption(recordType: "SavedTaskCategory", instanceID: dto.instanceID)
                }
                report.preservedLocalRecords += 1
            }
        }
        let markers = try uniqueByInstanceID(context.fetch(FetchDescriptor<SavedTaskRemoval>()),
                                            recordType: "SavedTaskRemoval", instanceID: \.instanceID)
        for dto in payload.savedTaskRemovals ?? [] {
            if let current = markers[dto.instanceID] {
                guard current.id == dto.id else {
                    throw BackupPackageError.identityCorruption(recordType: "SavedTaskRemoval", instanceID: dto.instanceID)
                }
                report.preservedLocalRecords += 1
            } else {
                context.insert(SavedTaskRemoval(dto: dto))
                report.insertedRecords += 1
            }
        }
    }
}
