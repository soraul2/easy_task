import Foundation
import Observation
import SwiftData

@available(watchOS 11, *)
public enum MemoSaveState: Equatable, Sendable {
    case idle
    case saving
    case saved
    case failed(String)

    public var title: String {
        switch self {
        case .idle:
            ""
        case .saving:
            "저장 중"
        case .saved:
            "저장됨"
        case .failed:
            "저장 실패"
        }
    }
}

@MainActor
@Observable
@available(watchOS 11, *)
public final class MemoEditorSession {
    public typealias ContentLoader = @MainActor (UUID, ModelContext) throws -> (drawing: Data, checklist: [MemoChecklistDraft])
    public typealias CompositeSaver = @MainActor (
        Memo?, String, MemoEditorMode, Data, [MemoChecklistDraft], ModelContext
    ) throws -> Memo?
    public typealias DraftRecoverySaver = @MainActor (
        String, MemoEditorMode, Data, [MemoChecklistDraft], ModelContext
    ) throws -> Memo?

    public private(set) var memo: Memo?
    public private(set) var content: String
    public private(set) var preferredMode: MemoEditorMode
    public private(set) var drawingData: Data
    public private(set) var checklistDrafts: [MemoChecklistDraft]
    public private(set) var saveState: MemoSaveState
    public private(set) var loadErrorMessage: String?
    public private(set) var isComposite = false
    /// False when the original memo's drawing/checklist has never loaded.
    /// Recovery can only copy the content already held by this session.
    public private(set) var hasCompleteContentSnapshot: Bool
    private var hasWrittenContent = false
    private var isFlushing = false
    private var pendingPin: Bool?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var lastSavedContent: String
    @ObservationIgnored private var lastSavedMode: MemoEditorMode
    @ObservationIgnored private var lastSavedDrawingData: Data
    @ObservationIgnored private var lastSavedChecklistDrafts: [MemoChecklistDraft]
    @ObservationIgnored private var pendingSave: Swift.Task<Void, Never>?
    @ObservationIgnored private let loadContent: ContentLoader
    @ObservationIgnored private let saveComposite: CompositeSaver
    @ObservationIgnored private let recoverDraft: DraftRecoverySaver

    public init(
        memo: Memo?,
        context: ModelContext,
        initialMode: MemoEditorMode = .text,
        loadContent: @escaping ContentLoader = { id, context in
            (try MemoDrawingService.data(for: id, in: context),
             try MemoChecklistService.drafts(for: id, in: context))
        },
        saveComposite: @escaping CompositeSaver = { memo, content, mode, _, checklist, context in
            try MemoService.savePreservingDrawing(
                memo: memo,
                content: content,
                preferredMode: mode,
                checklistDrafts: checklist,
                in: context
            )
        },
        recoverDraft: DraftRecoverySaver? = nil
    ) {
        let initialContent = memo?.content ?? ""
        let initialMode = memo.map(MemoRules.mode(for:))
            ?? (initialMode == .drawing ? .text : initialMode)

        self.memo = memo
        self.context = context
        self.saveComposite = saveComposite
        self.loadContent = loadContent
        self.recoverDraft = recoverDraft ?? { content, mode, drawing, checklist, context in
            // The caller owns one command for the entire new snapshot, including
            // its pin. Do not save in the middle of this recovery transaction.
            let now = Date()
            let recovered = Memo(content: content, preferredMode: mode, createdAt: now, updatedAt: now)
            context.insert(recovered)
            try MemoDrawingService.replace(for: recovered.id, with: drawing, in: context, now: now)
            try MemoChecklistService.replace(for: recovered.id, with: checklist, in: context, now: now)
            return recovered
        }
        hasCompleteContentSnapshot = memo == nil
        content = initialContent
        preferredMode = initialMode
        drawingData = Data()
        checklistDrafts = []
        lastSavedContent = initialContent
        lastSavedMode = initialMode
        lastSavedDrawingData = Data()
        lastSavedChecklistDrafts = []
        saveState = memo == nil ? .idle : .saved
        reloadContent()
    }

    deinit {
        pendingSave?.cancel()
    }

    public var isPinned: Bool {
        memo?.isPinned ?? false
    }

    public var displayTitle: String {
        MemoTypeRules.title(content: content, checklist: checklistDrafts, mode: preferredMode)
    }

    public var canChooseType: Bool {
        memo == nil && !hasWrittenContent && !isComposite && loadErrorMessage == nil
    }

    public var availableModes: [MemoEditorMode] {
        guard isComposite else { return [preferredMode] }
        return MemoEditorMode.creationOrder + (drawingData.isEmpty ? [] : [.drawing])
    }

    public var isReadOnly: Bool { preferredMode == .drawing }

    /// Keep the previous save result for recovery, but do not present it as
    /// confirmation of an incomplete read or offer a save that flush() blocks.
    public var visibleSaveState: MemoSaveState? {
        loadErrorMessage == nil ? saveState : nil
    }

    public var needsDraftRecovery: Bool {
        if loadErrorMessage != nil { return true }
        if case .failed = saveState { return true }
        return false
    }

    public var hasRecoverableContent: Bool {
        !MemoTypeRules.contentModes(
            content: content, hasDrawing: !drawingData.isEmpty, checklist: checklistDrafts
        ).isEmpty
    }

    /// Plain text intentionally excludes legacy drawing bytes. Restoring a new
    /// memo, unlike text copy, also preserves the session's original drawing.
    public var draftCopyText: String {
        let items = checklistDrafts.filter { !MemoRules.isBlank($0.title) }.map {
            "\($0.isCompleted ? "[x]" : "[ ]") \($0.title)"
        }.joined(separator: "\n")
        return [content, items].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func canEdit(_ mode: MemoEditorMode) -> Bool {
        loadErrorMessage == nil && !isReadOnly && mode != .drawing &&
            (isComposite || preferredMode == mode)
    }

    private func updateTypePolicy() {
        let modes = MemoTypeRules.contentModes(
            content: content, hasDrawing: !drawingData.isEmpty, checklist: checklistDrafts
        )
        if !modes.isEmpty { hasWrittenContent = true }
        if modes.count > 1 { isComposite = true }
        if isComposite {
            if preferredMode == .drawing && drawingData.isEmpty {
                preferredMode = modes.first ?? .text
            }
        } else {
            preferredMode = MemoTypeRules.resolvedMode(preferred: preferredMode, contentModes: modes)
        }
    }

    public var checklistProgress: ChecklistProgress {
        MemoChecklistService.progress(in: checklistDrafts)
    }

    public func updateContent(_ value: String) {
        guard canEdit(.text) else { return }
        guard content != value else { return }
        content = value
        updateTypePolicy()
        scheduleSave()
    }

    public func updatePreferredMode(_ value: MemoEditorMode) {
        guard loadErrorMessage == nil, isComposite || canChooseType else { return }
        let choices = canChooseType ? MemoEditorMode.creationOrder : availableModes
        guard choices.contains(value) else { return }
        guard preferredMode != value else { return }
        preferredMode = value
        // Choosing an empty draft's type must not create a database record.
        if isComposite { scheduleSave() }
    }

    /// Kept for source compatibility. Existing drawings are read-only.
    public func updateDrawingData(_ value: Data) {}

    public func appendChecklistItem() {
        guard canEdit(.checklist) else { return }
        let nextOrder = (checklistDrafts.map(\.order).max() ?? 0) + 100
        checklistDrafts.append(MemoChecklistDraft(title: "", order: nextOrder))
        preferredMode = .checklist
        scheduleSave()
    }

    public func updateChecklistTitle(id: UUID, title: String) {
        guard canEdit(.checklist) else { return }
        guard let index = checklistDrafts.firstIndex(where: { $0.id == id }),
              checklistDrafts[index].title != title else { return }
        checklistDrafts[index].title = title
        updateTypePolicy()
        scheduleSave()
    }

    public func toggleChecklistItem(id: UUID) {
        guard canEdit(.checklist) else { return }
        guard let index = checklistDrafts.firstIndex(where: { $0.id == id }) else { return }
        checklistDrafts[index].isCompleted.toggle()
        scheduleSave()
    }

    public func removeChecklistItem(id: UUID) {
        guard canEdit(.checklist) else { return }
        guard let index = checklistDrafts.firstIndex(where: { $0.id == id }) else { return }
        checklistDrafts.remove(at: index)
        normalizeChecklistOrder()
        scheduleSave()
    }

    public func moveChecklistItems(fromOffsets: IndexSet, toOffset: Int) {
        guard canEdit(.checklist) else { return }
        let validOffsets = fromOffsets
            .filter { checklistDrafts.indices.contains($0) }
            .sorted()
        guard !validOffsets.isEmpty else { return }

        let movingDrafts = validOffsets.map { checklistDrafts[$0] }
        for index in validOffsets.reversed() {
            checklistDrafts.remove(at: index)
        }
        let removedBeforeDestination = validOffsets.filter { $0 < toOffset }.count
        let insertionIndex = min(
            checklistDrafts.count,
            max(0, toOffset - removedBeforeDestination)
        )
        checklistDrafts.insert(contentsOf: movingDrafts, at: insertionIndex)
        normalizeChecklistOrder()
        scheduleSave()
    }

    public func scheduleSave() {
        guard loadErrorMessage == nil else { return }
        pendingSave?.cancel()
        guard hasUnsavedChanges else {
            saveState = memo == nil ? .idle : .saved
            return
        }
        saveState = .saving
        pendingSave = Swift.Task { [weak self] in
            do {
                try await Swift.Task.sleep(for: .milliseconds(600))
                guard !Swift.Task.isCancelled else { return }
                self?.flush()
            } catch {
                // A newer edit superseded this save.
            }
        }
    }

    @discardableResult
    public func flush() -> Bool {
        pendingSave?.cancel()
        pendingSave = nil
        guard loadErrorMessage == nil else { return false }
        guard hasUnsavedChanges else { return true }
        isFlushing = true
        defer { isFlushing = false }

        do {
            // Also resolve the current representative for a pin-only save.
            try mergeUneditedContentFromStore()
            if hasContentChanges {
                // The snapshot may predate a CloudKit import from an older app.
                // Refresh only untouched fields before the atomic replacement save.
                memo = try saveComposite(
                    memo, content, preferredMode, drawingData, checklistDrafts, context
                )
                lastSavedContent = content
                lastSavedMode = preferredMode
                lastSavedDrawingData = drawingData
                lastSavedChecklistDrafts = checklistDrafts
            }
            if let pendingPin, let memo {
                try MemoService.setPinned(pendingPin, for: memo, in: context)
            }
            pendingPin = nil
            saveState = memo == nil ? .idle : .saved
            return true
        } catch {
            saveState = .failed(error.localizedDescription)
            return false
        }
    }

    public func setPinned(_ isPinned: Bool) {
        guard loadErrorMessage == nil else { return }
        pendingPin = isPinned
        flush()
    }

    public func delete() throws {
        pendingSave?.cancel()
        pendingSave = nil
        guard let memo else { return }
        try MemoService.delete(memo, in: context)
        discardDraft()
    }

    /// Copies the retained snapshot to a new logical memo. It never recreates a
    /// deleted source ID or reuses checklist IDs shared with an existing memo.
    @discardableResult
    public func recoverDraftAsNewMemo() -> Bool {
        guard hasRecoverableContent else { return false }
        pendingSave?.cancel()
        pendingSave = nil
        let recoveredChecklist = checklistDrafts.map {
            MemoChecklistDraft(title: $0.title, isCompleted: $0.isCompleted, order: $0.order)
        }
        let recoveredMode = MemoTypeRules.resolvedMode(preferred: preferredMode, contentModes:
            MemoTypeRules.contentModes(content: content, hasDrawing: !drawingData.isEmpty,
                                       checklist: recoveredChecklist))
        let shouldPin = pendingPin ?? memo?.isPinned ?? false
        isFlushing = true
        defer { isFlushing = false }
        do {
            let recovered = try PersistenceCommandService.perform(in: context) {
                guard let recovered = try recoverDraft(
                    content, recoveredMode, drawingData, recoveredChecklist, context
                ) else { throw MemoEditorLoadError.emptyDraft }
                recovered.isPinned = shouldPin
                return recovered
            }
            memo = recovered
            preferredMode = recoveredMode
            checklistDrafts = recoveredChecklist
            lastSavedContent = content
            lastSavedMode = preferredMode
            lastSavedDrawingData = drawingData
            lastSavedChecklistDrafts = checklistDrafts
            pendingPin = nil
            loadErrorMessage = nil
            hasCompleteContentSnapshot = true
            saveState = .saved
            isComposite = false
            hasWrittenContent = false
            updateTypePolicy()
            return true
        } catch {
            // The command rolls back persistent mutations; none of the retained
            // draft or its baseline is replaced until the new memo is saved.
            saveState = .failed(error.localizedDescription)
            return false
        }
    }

    /// Call only after the user explicitly confirms abandoning this snapshot.
    /// The stored source memo is left untouched.
    public func discardDraft() {
        pendingSave?.cancel()
        pendingSave = nil
        self.memo = nil
        content = ""
        preferredMode = .text
        drawingData = Data()
        checklistDrafts = []
        lastSavedContent = ""
        lastSavedMode = .text
        lastSavedDrawingData = Data()
        lastSavedChecklistDrafts = []
        saveState = .idle
        loadErrorMessage = nil
        pendingPin = nil
        isComposite = false
        hasWrittenContent = false
        hasCompleteContentSnapshot = true
    }

    /// A failed save must keep this draft alive when navigating between editors.
    public var hasUnsavedChanges: Bool {
        hasContentChanges || pendingPin != nil
    }

    private var hasContentChanges: Bool {
        content != lastSavedContent ||
            preferredMode != lastSavedMode ||
            drawingData != lastSavedDrawingData ||
            checklistDrafts != lastSavedChecklistDrafts
    }

    public func retryLoad() {
        guard loadErrorMessage != nil else { return }
        reloadContent()
    }

    public func refreshFromStore() {
        guard !isFlushing else { return }
        reloadContent()
    }

    private func reloadContent() {
        guard memo != nil else { return }
        do {
            try mergeUneditedContentFromStore()
            loadErrorMessage = nil
            if !hasUnsavedChanges { saveState = .saved }
        } catch {
            loadErrorMessage = "메모를 불러오지 못했어요"
        }
    }

    private func mergeUneditedContentFromStore() throws {
        guard let previous = memo else { return }
        let logicalID = previous.id
        let candidates = try context.fetch(FetchDescriptor<Memo>(predicate: #Predicate {
            $0.id == logicalID && $0.supersededAt == nil
        }))
        // CloudKit can replace the physical representative while this editor
        // remains open. Use the existing convergence order, including temporary
        // duplicates, without changing or deleting any superseded record.
        guard let memo = candidates.max(by: { DataIntegrityService.scalarPrecedes($0, $1) }) else {
            throw MemoEditorLoadError.unavailable
        }
        // Both reads must succeed before any baseline is advanced.
        let loaded = try loadContent(memo.id, context)
        hasCompleteContentSnapshot = true
        self.memo = memo
        if content == lastSavedContent {
            content = memo.content
            lastSavedContent = content
        }
        if drawingData == lastSavedDrawingData {
            drawingData = loaded.drawing
            lastSavedDrawingData = loaded.drawing
        }
        if checklistDrafts == lastSavedChecklistDrafts {
            // Empty rows are editor placeholders, so saving intentionally omits
            // them from the store. Keep their identities across a clean refresh
            // so an input waiting for its first character does not disappear.
            let storedIDs = Set(loaded.checklist.map(\.id))
            let emptyDrafts = checklistDrafts.filter {
                MemoRules.isBlank($0.title) && !storedIDs.contains($0.id)
            }
            checklistDrafts = (loaded.checklist + emptyDrafts).enumerated().sorted {
                if $0.element.order != $1.element.order { return $0.element.order < $1.element.order }
                return $0.offset < $1.offset
            }.map(\.element)
            lastSavedChecklistDrafts = checklistDrafts
        }
        // Keep the editor the user is using when new content arrives. A reopened
        // composite memo still starts in its persisted preferred editor.
        updateTypePolicy()
    }

    private func normalizeChecklistOrder() {
        for index in checklistDrafts.indices {
            checklistDrafts[index].order = Double(index + 1) * 100
        }
    }
}

@available(watchOS 11, *)
private enum MemoEditorLoadError: LocalizedError {
    case unavailable
    case emptyDraft

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "메모를 찾을 수 없어요. 목록을 새로 고친 뒤 다시 열어 주세요."
        case .emptyDraft:
            "새 메모로 복구할 내용이 없습니다."
        }
    }
}
