import Foundation

@available(watchOS 11, *)
extension DataIntegrityService {
    /// A card edit, a bookmark change and a category change have independent
    /// clocks. Choose each value before retiring the losing physical rows.
    private static func latest<R: IntegrityRecord>(_ group: [R], _ clock: KeyPath<R, Date?>) -> R? {
        group.filter { $0[keyPath: clock]?.timeIntervalSinceReferenceDate.isFinite == true }.max {
            let lhs = $0[keyPath: clock] ?? .distantPast
            let rhs = $1[keyPath: clock] ?? .distantPast
            return lhs == rhs ? uuidPrecedes($0.instanceID, $1.instanceID) : lhs < rhs
        }
    }

    static func mergeSavedLinks(_ group: [Task], into winner: Task) {
        if let link = latest(group, \.savedLinkUpdatedAt) {
            winner.savedTaskId = link.savedTaskId
            winner.savedLinkUpdatedAt = link.savedLinkUpdatedAt
        }
        if winner.sourceTemplateItemId == nil {
            winner.sourceTemplateItemId = group.filter { $0.sourceTemplateItemId != nil }
                .max(by: scalarPrecedes)?.sourceTemplateItemId
        }
    }

    static func mergeLibraryFields(_ group: [TaskTemplate], into winner: TaskTemplate) {
        if let source = latest(group, \.listingUpdatedAt) {
            winner.libraryRoleRaw = source.libraryRoleRaw
            winner.savedItemId = source.savedItemId
            winner.createdFromTaskId = source.createdFromTaskId
            winner.listingStateRaw = source.listingStateRaw
            winner.listingUpdatedAt = source.listingUpdatedAt
        } else if winner.libraryRoleRaw == nil,
                  group.contains(where: { $0.libraryRoleRaw == SavedTaskRole.routine.rawValue }) {
            winner.libraryRoleRaw = SavedTaskRole.routine.rawValue
        }
        if let source = latest(group, \.categoryUpdatedAt) {
            winner.categoryId = source.categoryId
            winner.categoryUpdatedAt = source.categoryUpdatedAt
        }
    }

    static func keepCategoryRemoval(_ group: [SavedTaskCategory], into winner: SavedTaskCategory) {
        guard let source = latest(group, \.removedAt), source !== winner else { return }
        winner.removedAt = source.removedAt
        winner.replacementId = source.replacementId
    }

    /// Called before any merge or normalization. A partial CloudKit import
    /// must not mutate unrelated rows just because an export was requested.
    static func validateLibraryReferencesBeforeExport(
        tasks: [Task], templates: [TaskTemplate], templateIDs: Set<UUID>, items: [TaskTemplateItem],
        categories: [SavedTaskCategory], removals: [SavedTaskRemoval]
    ) throws {
        let removed = Set(removals.lazy.filter(isActive).map(\.id))
        let categoriesByID = Set(categories.lazy.filter(isActive).map(\.id))
        let activeItems = Set(items.lazy.filter(isActive).map(\.id))
        // The next pass checks the actual parent after rewriting seeded IDs.
        let historicalSeeds = Set(items.lazy.filter { normalizedNaturalKey($0.seedKey) != nil }.map(\.id))
        for row in categories where isActive(row) {
            if row.parentId.map(categoriesByID.contains) == false ||
                row.replacementId.map(categoriesByID.contains) == false {
                throw BackupPackageError.pendingReferences
            }
        }
        for source in templates where isActive(source) {
            if removed.contains(source.id) {
                if !source.isLibraryOnly, source.categoryId.map(categoriesByID.contains) == false {
                    throw BackupPackageError.pendingReferences
                }
                continue
            }
            if source.listing == .removed || source.categoryId.map(categoriesByID.contains) == false {
                throw BackupPackageError.pendingReferences
            }
            if let item = source.savedItemId, !activeItems.contains(item), !historicalSeeds.contains(item) {
                throw BackupPackageError.pendingReferences
            }
        }
        for task in tasks where isActive(task) {
            if let source = task.savedTaskId, !removed.contains(source), !templateIDs.contains(source) {
                throw BackupPackageError.pendingReferences
            }
        }
    }

    static func reconcileLibrary(
        scope: ReferenceScope, tasks: [Task], templates: [TaskTemplate], items: [TaskTemplateItem],
        categories: [SavedTaskCategory], removals: [SavedTaskRemoval], sourceRewrites: [UUID: UUID],
        itemRewrites: [UUID: UUID], report: inout Report
    ) throws {
        let exporting = scope == .export || scope == .exportWithoutPhotos
        let active = items.filter(isActive)
        let activeIDs = Set(active.map(\.id))
        var aliases = itemRewrites
        // Later imports can still reference the ID of a seeded item retired in
        // an earlier batch. Keep historical IDs if the template no longer exists.
        let bySeed = Dictionary(uniqueKeysWithValues: active.compactMap { item in
            normalizedNaturalKey(item.seedKey).map {
                (SeededItemKey(templateID: item.templateId, seedKey: $0), item.id)
            }
        })
        for item in items where !activeIDs.contains(item.id) {
            guard let seed = normalizedNaturalKey(item.seedKey) else { continue }
            let parent = sourceRewrites[item.templateId] ?? item.templateId
            if let id = bySeed[SeededItemKey(templateID: parent, seedKey: seed)] { aliases[item.id] = id }
        }

        let categoryIndex = Dictionary(uniqueKeysWithValues: categories.filter(isActive).map { ($0.id, $0) })
        let removalDates = Dictionary(uniqueKeysWithValues: removals.lazy.filter(isActive).map { ($0.id, $0.updatedAt) })
        let removed = Set(removalDates.keys)
        let sources = templates.filter(isActive)
        let children = Dictionary(grouping: active, by: \.templateId)
        var valid = removed
        for source in sources {
            if let removalDate = removalDates[source.id] {
                guard !source.isLibraryOnly else { continue }
                // An older shared routine can arrive after a removal marker.
                // Its task definitions remain usable but cannot be re-listed.
                if source.listing != .removed,
                   let item = source.libraryItem(in: children[source.id] ?? [], includeHidden: true) {
                    source.pinIfLegacy(item, at: removalDate)
                    source.setListing(.removed, at: removalDate)
                    if source.quickEntryAlias != nil {
                        source.quickEntryAlias = nil
                        source.updatedAt = SavedTaskMetadata.nextDate(after: source.updatedAt, now: removalDate)
                    }
                    report.rewiredReferences += 1
                }
            } else if exporting, source.listing == .removed {
                throw BackupPackageError.pendingReferences
            }
            if let item = source.savedItemId, let id = aliases[item], item != id {
                source.savedItemId = id
                report.rewiredReferences += 1
            }
            if let category = source.categoryId {
                var target: UUID? = category
                var visited = Set<UUID>()
                var stamp = source.categoryUpdatedAt ?? .distantPast
                while let id = target, let row = categoryIndex[id], let deletion = row.removedAt {
                    guard visited.insert(id).inserted else { target = nil; break }
                    stamp = max(stamp, deletion)
                    target = row.replacementId
                }
                if target != category {
                    source.categoryId = target
                    source.categoryUpdatedAt = stamp.addingTimeInterval(0.001)
                    report.rewiredReferences += 1
                }
                if exporting, let target, categoryIndex[target] == nil {
                    throw BackupPackageError.pendingReferences
                }
            }
            if source.libraryItem(in: children[source.id] ?? [], includeHidden: true) != nil {
                valid.insert(source.id)
            } else if exporting, source.savedItemId != nil, !removed.contains(source.id) {
                throw BackupPackageError.pendingReferences
            }
        }
        for task in tasks where isActive(task) {
            if let item = task.sourceTemplateItemId, let id = aliases[item], id != item {
                task.sourceTemplateItemId = id
                report.rewiredReferences += 1
            }
            if let original = task.savedTaskId, !removed.contains(original),
               let id = sourceRewrites[original], id != original {
                task.savedTaskId = id
                report.rewiredReferences += 1
            }
            if exporting, let id = task.savedTaskId, !valid.contains(id) {
                throw BackupPackageError.pendingReferences
            }
        }
    }
}
