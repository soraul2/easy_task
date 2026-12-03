import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@Test @MainActor
func memoDeletedCompositeDraftRecoversWithNewMemoAndChecklistIdentities() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let drawing = Data([1, 2, 3, 4])
    let items = [MemoChecklistDraft(title: "완료 항목", isCompleted: true, order: 100),
                 MemoChecklistDraft(title: "남은 항목", order: 200)]
    let source = try #require(try MemoService.saveComposite(
        memo: nil, content: "원래 글", preferredMode: .text,
        drawingData: drawing, checklistDrafts: items, in: context
    ))
    let sourceID = source.id
    let session = MemoEditorSession(memo: source, context: context)
    session.updateContent("삭제 뒤에도 보존할 글 👨‍👩‍👧‍👦")
    try MemoService.delete(source, in: context)
    #expect(!session.flush())
    session.refreshFromStore()
    #expect(session.needsDraftRecovery)
    #expect(session.hasCompleteContentSnapshot)
    #expect(session.recoverDraftAsNewMemo())

    let recovered = try #require(session.memo)
    #expect(recovered.id != sourceID)
    #expect(session.content == "삭제 뒤에도 보존할 글 👨‍👩‍👧‍👦")
    #expect(session.drawingData == drawing)
    #expect(session.checklistDrafts.map(\.title) == items.map(\.title))
    #expect(session.checklistDrafts.map(\.isCompleted) == [true, false])
    #expect(Set(session.checklistDrafts.map(\.id)).isDisjoint(with: Set(items.map(\.id))))
    #expect(!session.hasUnsavedChanges)
    #expect(!session.needsDraftRecovery)
    #expect(session.loadErrorMessage == nil)
    #expect(session.saveState == .saved)
    let reader = ModelContext(container)
    #expect(try MemoService.page(in: reader, query: "").memos.map(\.id) == [recovered.id])
    #expect(try MemoDrawingService.data(for: recovered.id, in: reader) == drawing)
    #expect(try MemoChecklistService.drafts(for: recovered.id, in: reader) == session.checklistDrafts)
    #expect(try MemoDrawingService.data(for: sourceID, in: reader).isEmpty)
    #expect(try MemoChecklistService.drafts(for: sourceID, in: reader).isEmpty)
    session.updateContent("복구 후 계속 편집한 글")
    #expect(session.flush())
    #expect(session.memo?.id == recovered.id)
    #expect(try MemoDrawingService.data(for: recovered.id, in: context) == drawing)
    #expect(try context.fetchCount(FetchDescriptor<Memo>()) == 1)
}

@Test @MainActor
func memoPermanentAutosaveFailureCanRecoverNewDraftWithoutChangingOriginal() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let original = try #require(try MemoService.save(memo: nil, content: "원본 유지", in: context))
    let originalID = original.id
    let session = MemoEditorSession(memo: original, context: context,
        saveComposite: { _, _, _, _, _, _ in throw CocoaError(.fileWriteUnknown) })
    session.updateContent("새 메모로 옮길 내용")
    session.setPinned(true)
    #expect(!session.flush())
    #expect(session.hasUnsavedChanges)
    #expect(session.recoverDraftAsNewMemo())
    let recovered = try #require(session.memo)
    #expect(recovered.id != originalID)
    #expect(recovered.isPinned)
    #expect(recovered.content == "새 메모로 옮길 내용")
    #expect(original.content == "원본 유지")
    #expect(!original.isPinned)
    #expect(!session.hasUnsavedChanges)
    #expect(try context.fetchCount(FetchDescriptor<Memo>()) == 2)
}

@Test @MainActor
func memoRecoveryFailureRollsBackNewRecordsAndKeepsEntireDraftForRetry() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let drawing = Data([7, 8, 9])
    let original = try #require(try MemoService.saveComposite(
        memo: nil, content: "원문", preferredMode: .text, drawingData: drawing,
        checklistDrafts: [MemoChecklistDraft(title: "보존할 체크", order: 100)], in: context
    ))
    var attempts = 0
    let session = MemoEditorSession(memo: original, context: context, recoverDraft: {
        content, mode, drawing, checklist, context in
        attempts += 1
        let recovered = Memo(content: content, preferredMode: mode)
        context.insert(recovered)
        try MemoDrawingService.replace(for: recovered.id, with: drawing, in: context, now: Date())
        try MemoChecklistService.replace(for: recovered.id, with: checklist, in: context, now: Date())
        if attempts == 1 { throw CocoaError(.fileWriteUnknown) }
        return recovered
    })
    session.updateContent("실패해도 남을 초안")
    let snapshot = session.checklistDrafts
    try MemoService.delete(original, in: context)
    session.refreshFromStore()
    let loadError = try #require(session.loadErrorMessage)
    #expect(!session.recoverDraftAsNewMemo())
    #expect(session.content == "실패해도 남을 초안")
    #expect(session.checklistDrafts == snapshot)
    #expect(session.drawingData == drawing)
    #expect(session.loadErrorMessage == loadError)
    #expect(session.hasUnsavedChanges)
    #expect(session.needsDraftRecovery)
    #expect(!context.hasChanges)
    let reader = ModelContext(container)
    #expect(try reader.fetchCount(FetchDescriptor<Memo>()) == 0)
    #expect(try reader.fetchCount(FetchDescriptor<MemoDrawing>()) == 0)
    #expect(try reader.fetchCount(FetchDescriptor<MemoChecklistItem>()) == 0)
    #expect(session.recoverDraftAsNewMemo())
    #expect(attempts == 2)
    #expect(!session.hasUnsavedChanges)
    #expect(session.drawingData == drawing)
    #expect(try context.fetchCount(FetchDescriptor<Memo>()) == 1)
}

@Test @MainActor
func memoInitialLoadFailureExposesIncompleteSnapshotAndCopiesOnlyKnownContent() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let original = try #require(try MemoService.saveComposite(
        memo: nil, content: "읽을 수 있는 글", preferredMode: .drawing, drawingData: Data([2]),
        checklistDrafts: [MemoChecklistDraft(title: "아직 못 읽은 항목", order: 100)], in: context
    ))
    let originalID = original.id
    let session = MemoEditorSession(memo: original, context: context,
        loadContent: { _, _ in throw CocoaError(.fileReadUnknown) })
    #expect(session.needsDraftRecovery)
    #expect(!session.hasCompleteContentSnapshot)
    #expect(session.hasRecoverableContent)
    #expect(session.draftCopyText == "읽을 수 있는 글")
    #expect(session.recoverDraftAsNewMemo())
    let recovered = try #require(session.memo)
    #expect(recovered.id != originalID)
    #expect(session.preferredMode == .text)
    #expect(session.hasCompleteContentSnapshot)
    #expect(!session.hasUnsavedChanges)
    #expect(try MemoDrawingService.data(for: originalID, in: context) == Data([2]))
    #expect(try MemoChecklistService.drafts(for: originalID, in: context).map(\.title) == ["아직 못 읽은 항목"])
    #expect(try MemoDrawingService.data(for: recovered.id, in: context).isEmpty)
}

@Test @MainActor
func memoDiscardOnlyAbandonsSessionAndNeverSavesOrDeletesOriginal() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let original = try #require(try MemoService.save(memo: nil, content: "저장된 원본", in: context))
    let originalID = original.id
    var saveAttempts = 0
    let session = MemoEditorSession(memo: original, context: context,
        saveComposite: { _, _, _, _, _, _ in
            saveAttempts += 1
            throw CocoaError(.fileWriteUnknown)
        })
    session.updateContent("버리기로 확인한 변경사항")
    #expect(!session.flush())
    #expect(saveAttempts == 1)
    session.discardDraft()
    #expect(session.memo == nil)
    #expect(session.content.isEmpty)
    #expect(session.drawingData.isEmpty)
    #expect(session.checklistDrafts.isEmpty)
    #expect(!session.hasUnsavedChanges)
    #expect(!session.needsDraftRecovery)
    #expect(session.flush())
    #expect(saveAttempts == 1)
    let reader = ModelContext(container)
    let saved = try #require(try MemoService.page(in: reader, query: "").memos.first)
    #expect(saved.id == originalID)
    #expect(saved.content == "저장된 원본")
}

@Test @MainActor
func memoRecoveryTextCopyIncludesChecklistCompletionAndKeepsDrawingSeparate() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let original = try #require(try MemoService.saveComposite(
        memo: nil, content: "복사할 글\n두 번째 줄", preferredMode: .text, drawingData: Data([1]),
        checklistDrafts: [MemoChecklistDraft(title: "완료한 항목", isCompleted: true, order: 100),
                          MemoChecklistDraft(title: "남은 항목", order: 200)], in: context
    ))
    let session = MemoEditorSession(memo: original, context: context)
    try MemoService.delete(original, in: context)
    session.refreshFromStore()
    #expect(session.draftCopyText == "복사할 글\n두 번째 줄\n\n[x] 완료한 항목\n[ ] 남은 항목")
    #expect(session.drawingData == Data([1]))
    #expect(session.needsDraftRecovery)
}

@Test @MainActor
func memoLegacyDrawingOnlyRecoveryKeepsReadOnlyTypeAndEmptyDraftCreatesNothing() throws {
    let container = try PlanBaseContainerFactory.makeInMemory()
    let context = container.mainContext
    let empty = MemoEditorSession(memo: nil, context: context)
    #expect(!empty.hasRecoverableContent)
    #expect(!empty.recoverDraftAsNewMemo())
    #expect(try context.fetchCount(FetchDescriptor<Memo>()) == 0)

    let original = try #require(try MemoService.saveComposite(
        memo: nil, content: "", preferredMode: .drawing, drawingData: Data([5]),
        checklistDrafts: [], in: context
    ))
    let originalID = original.id
    let session = MemoEditorSession(memo: original, context: context)
    try MemoService.delete(original, in: context)
    session.refreshFromStore()
    #expect(session.draftCopyText.isEmpty)
    #expect(session.hasRecoverableContent)
    #expect(session.recoverDraftAsNewMemo())
    #expect(session.memo?.id != originalID)
    #expect(session.preferredMode == .drawing)
    #expect(session.isReadOnly)
    #expect(!session.isComposite)
    #expect(session.drawingData == Data([5]))
    #expect(!session.hasUnsavedChanges)
}
