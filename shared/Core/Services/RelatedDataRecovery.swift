#if os(iOS) || os(macOS)
import Foundation
import SwiftData

/// Earlier live reconciliation used updatedAt as the retirement time when
/// a parent was missing. This is a hint, not proof of why a row was retired.
/// Explicit deletions remove rows. A scan never inserts rows or guesses links.
enum RelatedDataRecovery {
    enum Kind: String, Sendable {
        case task = "작업 체크리스트"
        case memo = "메모 체크리스트"
        case photo = "회고 사진"
    }

    enum Exclusion: String, Sendable {
        case missing = "연결할 원본이 없거나 아직 동기화 중입니다."
        case duplicate = "같은 기록 또는 중복된 원본이 있어 대표를 확인할 수 없습니다."
        case retired = "이전 정리로 숨겨진 기록인지 확인할 수 없습니다."
        case damaged = "내용이나 사진 원본을 검증할 수 없습니다."
        case capacity = "해당 회고에 사진이 이미 10장 있습니다."
    }

    enum Failure: LocalizedError, Equatable {
        case changed, capacity, editing
        var errorDescription: String? {
            switch self {
            case .changed: "검사 후 내용이 바뀌었습니다. 다시 검사해 주세요."
            case .capacity: "회고마다 사진은 10장까지 복구할 수 있습니다. 선택한 사진을 줄여 주세요."
            case .editing: "저장 중인 변경 사항이 있습니다. 저장을 마친 뒤 다시 시도해 주세요."
            }
        }
    }

    struct Candidate: Identifiable, Equatable, Sendable {
        let id: PersistentIdentifier
        let kind: Kind
        let label: String
        let parentLabel: String
        let exclusion: Exclusion?
        let updatedAt: Date
        let instanceID: UUID
        let logicalID: UUID
        let parentID: UUID
        let parentInstance: UUID?
        let parentUpdatedAt: Date?
        let order: Double
        let digest: String?
        let completedAt: Date?
    }

    static func inspect(in container: ModelContainer) async throws -> [Candidate] {
        let work = Swift.Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            return try scan(context).map(\.candidate)
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }

    @MainActor
    static func restore(_ selection: [Candidate], in context: ModelContext, now: Date = Date()) throws {
        guard !selection.isEmpty else { return }
        guard !context.hasChanges else { throw Failure.editing }
        let ids = Set(selection.map(\.id))
        guard ids.count == selection.count, selection.allSatisfy({ $0.exclusion == nil }) else {
            throw Failure.changed
        }

        // Use a new context so a registered, stale model cannot win over a
        // newer import. Verify *all* selected values before changing any row.
        let writer = ModelContext(context.container)
        writer.autosaveEnabled = false
        try PersistenceCommandService.perform(in: writer) {
            let rows = try scan(writer, only: ids)
            let expected = Dictionary(uniqueKeysWithValues: selection.map { ($0.id, $0) })
            guard rows.count == selection.count,
                  rows.allSatisfy({ $0.candidate == expected[$0.candidate.id] }) else {
                throw Failure.changed
            }
            for row in rows {
                row.record.supersededAt = nil
                row.record.updatedAt = now
            }
            if rows.contains(where: { $0.candidate.kind == .photo }) {
                for id in Set(selection.filter { $0.kind == .photo }.map(\.parentID)) {
                    let active = try writer.fetch(FetchDescriptor<DiaryAttachment>(
                        predicate: #Predicate { $0.reviewId == id && $0.supersededAt == nil }
                    ))
                    guard active.count <= DiaryAttachmentService.maximumAttachmentCount else {
                        throw Failure.capacity
                    }
                    let selectedDigests = selection.filter { $0.kind == .photo && $0.parentID == id }.compactMap(\.digest)
                    guard Set(selectedDigests).count == selectedDigests.count else { throw Failure.changed }
                }
            }
            try Swift.Task.checkCancellation()
        }
        PersistenceCommandService.publishExternalSave(in: context)
    }

    private struct Row {
        let candidate: Candidate
        let record: any IntegrityRecord
    }

    // Read the three supported families only on explicit request. The preview
    // contains values only. No images or SwiftData models leave this context.
    private static func scan(_ context: ModelContext, only ids: Set<PersistentIdentifier>? = nil) throws -> [Row] {
        var rows: [Row] = []
        func examine<R: PersistentModel & IntegrityRecord, P: IntegrityRecord>(
            _ records: [R], kind: Kind, parentID: (R) -> UUID, parents: () throws -> [P],
            parentLabel: (P) -> String, label: (R) -> String, order: (R) -> Double,
            completedAt: (R) -> Date? = { _ in nil }, invalid: (R) -> Bool
        ) throws {
            let hidden = records.filter { $0.supersededAt != nil && (ids?.contains($0.persistentModelID) ?? true) }
            guard !hidden.isEmpty else { return }
            let byID = Dictionary(grouping: records, by: \.id)
            let byInstance = Dictionary(grouping: records, by: \.instanceID)
            let byParent = Dictionary(grouping: try parents().filter { $0.supersededAt == nil }, by: \.id)
            let active = Dictionary(grouping: records.filter { $0.supersededAt == nil }, by: parentID)
            for record in hidden {
                try Swift.Task.checkCancellation()
                let key = parentID(record)
                let candidates = byParent[key] ?? []
                let parent = candidates.count == 1 ? candidates.first : nil
                let siblings = active[key] ?? []
                var exclusion: Exclusion?
                if byID[record.id]?.count != 1 || byInstance[record.instanceID]?.count != 1 || candidates.count > 1 {
                    exclusion = .duplicate
                } else if record.supersededAt != record.updatedAt {
                    exclusion = .retired
                } else if parent == nil {
                    exclusion = .missing
                } else if invalid(record) || !order(record).isFinite || !record.updatedAt.timeIntervalSince1970.isFinite {
                    exclusion = .damaged
                } else if let photo = record as? DiaryAttachment {
                    if siblings.count >= DiaryAttachmentService.maximumAttachmentCount {
                        exclusion = .capacity
                    } else if siblings.contains(where: { ($0 as? DiaryAttachment)?.sha256 == photo.sha256 }) {
                        exclusion = .duplicate
                    }
                }
                let candidate = Candidate(
                    id: record.persistentModelID, kind: kind, label: label(record),
                    parentLabel: parent.map(parentLabel) ?? "원본 미확인", exclusion: exclusion,
                    updatedAt: record.updatedAt, instanceID: record.instanceID, logicalID: record.id,
                    parentID: key, parentInstance: parent?.instanceID, parentUpdatedAt: parent?.updatedAt,
                    order: order(record), digest: (record as? DiaryAttachment)?.sha256, completedAt: completedAt(record)
                )
                rows.append(Row(candidate: candidate, record: record))
            }
        }

        try examine(context.fetch(FetchDescriptor<TaskChecklistItem>()), kind: .task, parentID: { $0.taskId },
                    parents: { try context.fetch(FetchDescriptor<Task>()) }, parentLabel: { $0.title },
                    label: { ($0.isCompleted ? "완료 · " : "") + $0.title }, order: { $0.order },
                    completedAt: { $0.completedAt }, invalid: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        try examine(context.fetch(FetchDescriptor<MemoChecklistItem>()), kind: .memo, parentID: { $0.memoId },
                    parents: { try context.fetch(FetchDescriptor<Memo>()) },
                    parentLabel: { String($0.content.prefix(80)) }, label: { ($0.isCompleted ? "완료 · " : "") + $0.title },
                    order: { $0.order }, completedAt: { $0.completedAt },
                    invalid: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        try examine(context.fetch(FetchDescriptor<DiaryAttachment>()), kind: .photo, parentID: { $0.reviewId },
                    parents: { try context.fetch(FetchDescriptor<DailyReview>()) }, parentLabel: { $0.dayKey },
                    label: { ($0.originalFileName ?? "사진") + " · " + ByteCountFormatter.string(fromByteCount: Int64($0.byteCount), countStyle: .file) },
                    order: { $0.order }, invalid: { photo in
            guard let result = try? DiaryAttachmentService.inspectReusingSuccessfulDecode(photo.data) else { return true }
            return result.sha256 != photo.sha256 || result.byteCount != photo.byteCount || result.mediaType.rawValue != photo.mimeType
        })
        return rows.sorted { $0.candidate.updatedAt > $1.candidate.updatedAt }
    }
}
#endif
