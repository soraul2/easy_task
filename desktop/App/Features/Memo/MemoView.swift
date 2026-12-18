import PencilKit
import PlanBaseCore
import SwiftData
import SwiftUI

struct MemoView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @State private var querySession: MemoQuerySession?
    @Binding var editorSession: MemoEditorSession?
    @State private var searchText = ""
    @State private var memoPendingDeletion: Memo?
    @State private var actionFailure: String?
    @State private var showingDraftRecoveryConfirmation = false
    @State private var showingDraftDiscardConfirmation = false
    @State private var draftNotice: String?
    @FocusState private var editorFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(minWidth: 260, idealWidth: 310, maxWidth: 360)

            Rectangle()
                .fill(AppTheme.border)
                .frame(width: 1)

            editor
        }
        .background(AppTheme.background)
        .persistenceFailureAlert(message: $actionFailure)
        .task {
            startQueryIfNeeded()
        }
        .onChange(of: searchText) { _, newValue in
            querySession?.apply(query: newValue, debounce: true)
        }
        .onChange(of: scenePhase) { _, newValue in
            if newValue == .active {
                querySession?.refresh()
                return
            }
            querySession?.cancel()
            editorSession?.flush()
        }
        .onDisappear {
            querySession?.cancel()
            // Release saved snapshots so returning to this tab reads current data.
            // Only a failed draft stays owned by the root until it can be saved.
            if let editorSession,
               !editorSession.hasUnsavedChanges || editorSession.flush() {
                self.editorSession = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: PersistenceCommandService.dataChangedNotification
        )) { notification in
            guard PersistenceCommandService.affects(.memos, in: notification) else { return }
            querySession?.refresh()
            editorSession?.refreshFromStore()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: CloudKitSyncService.eventChangedNotification
        )) { notification in
            guard let summary = CloudKitSyncService.summary(from: notification),
                  summary.kind == .import,
                  summary.isCompleted,
                  summary.succeeded else { return }
            querySession?.refresh()
            editorSession?.refreshFromStore()
        }
        .alert(
            "메모 삭제",
            isPresented: Binding(
                get: { memoPendingDeletion != nil },
                set: { if !$0 { memoPendingDeletion = nil } }
            ),
            presenting: memoPendingDeletion
        ) { memo in
            Button("삭제", role: .destructive) {
                deleteMemo(memo)
            }
            Button("취소", role: .cancel) {}
        } message: { _ in
            Text("삭제한 메모는 복구할 수 없습니다.")
        }
        .alert("새 메모로 복구할까요?", isPresented: $showingDraftRecoveryConfirmation) {
            Button("새 메모로 복구", action: recoverDraft)
            Button("취소", role: .cancel) {}
        } message: {
            Text(editorSession?.hasCompleteContentSnapshot == true
                ? "현재 기기에 남아 있는 글, 체크 항목과 이전 필기를 새 메모로 저장합니다. 원본 메모는 변경하지 않습니다."
                : "현재 기기에 남아 있는 내용만 새 메모로 저장합니다. 아직 불러오지 못한 체크 항목이나 이전 필기는 포함되지 않을 수 있어요. 원본 메모는 변경하지 않습니다.")
        }
        .alert("초안을 버리고 나갈까요?", isPresented: $showingDraftDiscardConfirmation) {
            Button("초안 버리고 나가기", role: .destructive) {
                editorFocused = false
                editorSession?.discardDraft()
                editorSession = nil
                draftNotice = nil
            }
            Button("계속 보관", role: .cancel) {}
        } message: {
            Text("화면에 남아 있는 저장되지 않은 변경사항이 사라집니다. 저장된 메모는 삭제하지 않습니다.")
        }
    }
}

private extension MemoView {
    var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("메모")
                    .font(.title2.bold())
                Spacer()
                Menu {
                    ForEach(MemoEditorMode.creationOrder) { mode in
                        Button { createMemo(mode: mode) } label: {
                            Label(mode.creationTitle, systemImage: mode.systemImage)
                        }
                        .accessibilityIdentifier("memo-create-\(mode.rawValue)")
                    }
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 36, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.primaryText)
                .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 7))
                .help("새 메모")
                .accessibilityLabel("새 메모")
            }
            .padding(16)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(AppTheme.secondaryText)
                TextField("메모 검색", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("검색어 지우기")
                    .accessibilityLabel("검색어 지우기")
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(AppTheme.border, lineWidth: 1)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)

            Rectangle()
                .fill(AppTheme.border)
                .frame(height: 1)

            memoList
        }
        .background(AppTheme.panel)
    }

    @ViewBuilder
    var memoList: some View {
        if let querySession {
            if querySession.memos.isEmpty, querySession.isLoading {
                Spacer()
                ProgressView()
                Spacer()
            } else if querySession.memos.isEmpty, let errorMessage = querySession.errorMessage {
                Spacer()
                VStack(spacing: 12) {
                    Label("메모를 불러오지 못했어요", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(errorMessage).font(.callout).foregroundStyle(AppTheme.secondaryText)
                    Button("다시 시도") { querySession.retry() }
                        .buttonStyle(PlanBaseButtonStyle(.primary))
                }
                .multilineTextAlignment(.center)
                .padding(16)
                Spacer()
            } else if querySession.memos.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: searchText.isEmpty ? "note.text" : "magnifyingglass")
                        .font(.system(size: 28))
                    Text(searchText.isEmpty ? "새 메모를 작성해 보세요" : "검색 결과가 없습니다")
                        .font(.callout.weight(.semibold))
                    if searchText.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(MemoEditorMode.creationOrder) { mode in
                                memoCreationButton(mode)
                            }
                        }
                    } else {
                        Button("검색어 지우기") { searchText = "" }
                            .buttonStyle(PlanBaseButtonStyle(.secondary))
                    }
                }
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(20)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        let pinned = querySession.memos.filter(\.isPinned)
                        let regular = querySession.memos.filter { !$0.isPinned }

                        if !pinned.isEmpty {
                            sectionLabel("고정됨")
                            ForEach(pinned) { memo in
                                memoRow(memo)
                            }
                        }
                        if !regular.isEmpty {
                            sectionLabel(pinned.isEmpty ? "메모" : "전체 메모")
                            ForEach(regular) { memo in
                                memoRow(memo)
                            }
                        }

                        if querySession.hasMore {
                            ProgressView()
                                .padding(12)
                                .onAppear {
                                    querySession.loadNextPage()
                                }
                        }
                    }
                    .padding(10)
                }
            }

            if !querySession.memos.isEmpty, let errorMessage = querySession.errorMessage {
                HStack {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    Button("다시 시도") {
                        querySession.retry()
                    }
                    .buttonStyle(.borderless)
                }
                .padding(10)
            }
        }
    }

    func sectionLabel(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.secondaryText)
            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
    }

    func memoCreationButton(_ mode: MemoEditorMode) -> some View {
        Button { createMemo(mode: mode) } label: {
            Label(mode.creationTitle, systemImage: mode.systemImage)
                .frame(minHeight: 24)
        }
        .buttonStyle(PlanBaseButtonStyle(.secondary))
    }

    func memoRow(_ memo: Memo) -> some View {
        let isSelected = editorSession?.memo?.instanceID == memo.instanceID
        let summary = querySession?.summaries[memo.instanceID]
        return Button {
            openMemo(memo)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: summary?.systemImage ?? MemoRules.systemImage(for: memo))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(memo.isPinned ? AppTheme.accent : AppTheme.secondaryText)
                    .frame(width: 18, height: 18)

                VStack(alignment: .leading, spacing: 5) {
                    Text(summary?.title ?? MemoRules.displayTitle(for: memo))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)

                    let preview = summary?.preview ?? MemoRules.preview(for: memo.content)
                    if !preview.isEmpty {
                        Text(preview)
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(2)
                    }

                    HStack(spacing: 6) {
                        Text(summary?.typeTitle ?? MemoRules.mode(for: memo).creationTitle)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(isSelected ? AppTheme.accent : AppTheme.secondaryText)
                        Text("·")
                        Text(MemoRules.updatedAtText(memo.updatedAt))
                    }
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let revision = summary?.drawingUpdatedAt {
                    DesktopMemoThumbnail(memoID: memo.id, revision: revision)
                }
                if memo.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                isSelected ? AppTheme.selectedTab.opacity(0.72) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isSelected ? AppTheme.accent.opacity(0.45) : .clear, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                setPinned(!memo.isPinned, memo: memo)
            } label: {
                Label(memo.isPinned ? "고정 해제" : "상단에 고정", systemImage: "pin")
            }
            Divider()
            Button(role: .destructive) {
                memoPendingDeletion = memo
            } label: {
                Label("삭제", systemImage: "trash")
            }
        }
        .accessibilityLabel(summary?.title ?? MemoRules.displayTitle(for: memo))
        .accessibilityValue([
            summary?.typeTitle ?? MemoRules.mode(for: memo).creationTitle,
            memo.isPinned ? "고정됨" : nil,
            isSelected ? "선택됨" : nil,
        ].compactMap { $0 }.joined(separator: ", "))
    }

    @ViewBuilder
    var editor: some View {
        if let editorSession {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(editorSession.displayTitle)
                            .font(.title3.bold())
                            .lineLimit(1)
                        Text(editorSession.memo.map { MemoRules.updatedAtText($0.updatedAt) } ?? "새 메모")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Spacer()

                    if editorSession.canChooseType {
                        Menu("유형 변경") {
                            ForEach(MemoEditorMode.creationOrder) { mode in
                                Button {
                                    editorSession.updatePreferredMode(mode)
                                    editorFocused = mode == .text
                                } label: {
                                    Label(mode.creationTitle, systemImage: mode.systemImage)
                                }
                            }
                        }
                        .fixedSize()
                        .accessibilityIdentifier("memo-change-type")
                    }

                    Button {
                        editorSession.setPinned(!editorSession.isPinned)
                    } label: {
                        Image(systemName: editorSession.isPinned ? "pin.fill" : "pin")
                            .frame(width: 34, height: 32)
                    }
                    .buttonStyle(.plain)
                    .disabled(editorSession.memo == nil || editorSession.loadErrorMessage != nil)
                    .help(editorSession.isPinned ? "고정 해제" : "상단에 고정")

                    Button {
                        memoPendingDeletion = editorSession.memo
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 34, height: 32)
                    }
                    .buttonStyle(.plain)
                    .disabled(editorSession.memo == nil || editorSession.loadErrorMessage != nil)
                    .help("메모 삭제")
                }
                .foregroundStyle(AppTheme.primaryText)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                Rectangle()
                    .fill(AppTheme.border)
                    .frame(height: 1)

                if editorSession.isComposite {
                    Picker("편집 방식", selection: Binding(
                        get: { editorSession.preferredMode },
                        set: { mode in
                            editorSession.updatePreferredMode(mode)
                            editorFocused = mode == .text
                        }
                    )) {
                        ForEach(editorSession.availableModes) { mode in
                            Label(mode == .drawing ? "이전 필기" : mode.title, systemImage: mode.systemImage)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 440)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .accessibilityLabel("메모 편집 방식")
                    .disabled(editorSession.loadErrorMessage != nil)

                    Rectangle()
                        .fill(AppTheme.border)
                        .frame(height: 1)

                }

                desktopEditorContent(editorSession)

                if editorSession.needsDraftRecovery {
                    draftRecoveryActions(editorSession)
                }

                if let state = editorSession.visibleSaveState {
                    HStack(spacing: 7) {
                        saveStateIcon(state)
                        Text(saveStateText(state))
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if case .failed = state {
                            Button("다시 시도") { editorSession.flush() }
                                .accessibilityIdentifier("memo-save-retry")
                        }
                    }
                    .foregroundStyle(saveStateColor(state))
                    .frame(minHeight: 34)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 20)
                }
            }
            .background(AppTheme.panel)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "note.text")
                    .font(.system(size: 36))
                Text("메모를 선택하거나 새로 작성하세요")
                    .font(.headline)
                Text("생각은 글로 남기고, 할 일은 체크리스트로 정리하세요.")
                    .font(.callout)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        ForEach(MemoEditorMode.creationOrder) { mode in
                            memoCreationButton(mode)
                        }
                    }
                    VStack(spacing: 8) {
                        ForEach(MemoEditorMode.creationOrder) { mode in
                            memoCreationButton(mode)
                        }
                    }
                }
            }
            .foregroundStyle(AppTheme.secondaryText)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.panel)
        }
    }

    func draftRecoveryActions(_ session: MemoEditorSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draftNotice ?? "현재 기기에 남은 초안을 복구하거나 텍스트로 복사할 수 있어요.")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("새 메모로 복구") { showingDraftRecoveryConfirmation = true }
                    .disabled(!session.hasRecoverableContent)
                    .accessibilityIdentifier("memo-draft-recover")
                Button("텍스트 복사") {
                    NSPasteboard.general.clearContents()
                    if NSPasteboard.general.setString(session.draftCopyText, forType: .string) {
                        draftNotice = "글과 체크 항목을 복사했어요. 이전 필기는 새 메모로 복구할 때 보존됩니다."
                    } else {
                        actionFailure = "텍스트를 복사하지 못했어요. 초안은 그대로 남아 있습니다."
                    }
                }
                .disabled(session.draftCopyText.isEmpty)
                .accessibilityIdentifier("memo-draft-copy-text")
                Spacer(minLength: 0)
                Button("초안 버리고 나가기", role: .destructive) {
                    showingDraftDiscardConfirmation = true
                }
                .accessibilityIdentifier("memo-draft-discard")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(AppTheme.input)
    }

    func recoverDraft() {
        guard let editorSession else { return }
        guard editorSession.recoverDraftAsNewMemo() else {
            actionFailure = "새 메모로 복구하지 못했어요. 초안은 그대로 남아 있습니다. 다시 시도해 주세요."
            return
        }
        draftNotice = nil
        editorFocused = editorSession.preferredMode == .text
    }

    @ViewBuilder
    func desktopEditorContent(_ session: MemoEditorSession) -> some View {
        if let message = session.loadErrorMessage {
            ContentUnavailableView {
                Label(message, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            } actions: {
                Button("다시 시도") { session.retryLoad() }
                    .accessibilityIdentifier("memo-content-load-retry")
            }
        } else {
            loadedDesktopEditorContent(session)
        }
    }

    @ViewBuilder
    func loadedDesktopEditorContent(_ session: MemoEditorSession) -> some View {
        switch session.preferredMode {
        case .text:
            VStack(alignment: .leading, spacing: 0) {
                Text("첫 줄이 제목이 되고, 입력한 내용은 자동으로 저장돼요.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                TextEditor(text: Binding(
                    get: { session.content },
                    set: { session.updateContent($0) }
                ))
                .font(.body)
                .scrollContentBackground(.hidden)
                .foregroundStyle(AppTheme.primaryText)
                .padding(16)
                .focused($editorFocused)
                .accessibilityLabel("메모 내용")
                .overlay(alignment: .topLeading) {
                    if session.content.isEmpty {
                        Text("생각을 자유롭게 적어보세요.")
                            .foregroundStyle(AppTheme.secondaryText)
                            .padding(21)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }

        case .drawing:
            VStack(alignment: .leading, spacing: 12) {
                Label("이전에 작성한 필기입니다. 보기만 할 수 있어요.", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                DesktopMemoDrawingPreview(data: session.drawingData)
            }
            .padding(18)

        case .checklist:
            DesktopMemoChecklistEditor(session: session)
        }
    }

    @ViewBuilder
    func saveStateIcon(_ state: MemoSaveState) -> some View {
        switch state {
        case .idle:
            EmptyView()
        case .saving:
            ProgressView()
                .controlSize(.small)
        case .saved:
            Image(systemName: "checkmark.circle")
        case .failed:
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    func saveStateColor(_ state: MemoSaveState) -> Color {
        switch state {
        case .failed:
            AppTheme.primaryText
        default:
            AppTheme.secondaryText
        }
    }

    func startQueryIfNeeded() {
        if let querySession {
            querySession.refresh()
            return
        }
        let session = MemoQuerySession(context: modelContext, cooperative: true)
        querySession = session
        session.apply(query: searchText, debounce: false)
    }

    func createMemo(mode: MemoEditorMode) {
        if let editorSession, editorSession.hasUnsavedChanges, !editorSession.flush() { return }
        draftNotice = nil
        editorSession = makeEditorSession(memo: nil, initialMode: mode)
        Swift.Task { @MainActor in
            editorFocused = mode == .text
        }
    }

    func openMemo(_ memo: Memo) {
        guard editorSession?.memo?.instanceID != memo.instanceID else { return }
        if let editorSession, editorSession.hasUnsavedChanges, !editorSession.flush() { return }
        draftNotice = nil
        editorSession = makeEditorSession(memo: memo)
        editorFocused = editorSession?.preferredMode == .text
    }

    func makeEditorSession(memo: Memo?, initialMode: MemoEditorMode = .text) -> MemoEditorSession {
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ui-testing"),
           arguments.contains("--ui-testing-memo-save-failure-twice") {
            var remainingFailures = 2
            return MemoEditorSession(memo: memo, context: modelContext, initialMode: initialMode, saveComposite: {
                memo, content, mode, _, checklist, context in
                if remainingFailures > 0 {
                    remainingFailures -= 1
                    throw CocoaError(.fileWriteUnknown)
                }
                return try MemoService.savePreservingDrawing(memo: memo, content: content,
                    preferredMode: mode, checklistDrafts: checklist, in: context)
            })
        }
#endif
        return MemoEditorSession(memo: memo, context: modelContext, initialMode: initialMode)
    }

    func setPinned(_ isPinned: Bool, memo: Memo) {
        do {
            try MemoService.setPinned(isPinned, for: memo, in: modelContext)
        } catch {
            actionFailure = "메모 고정을 변경하지 못했어요. 다시 시도해 주세요."
        }
    }

    func saveStateText(_ state: MemoSaveState) -> String {
        if case .failed = state {
            return "저장 실패 · 내용은 화면에 남아 있어요."
        }
        return state.title
    }

    func deleteMemo(_ memo: Memo) {
        defer { memoPendingDeletion = nil }
        do {
            if editorSession?.memo?.instanceID == memo.instanceID {
                try editorSession?.delete()
                editorSession = nil
            } else {
                try MemoService.delete(memo, in: modelContext)
            }
        } catch {
            actionFailure = "메모를 삭제하지 못했어요. 내용은 그대로 유지됩니다."
        }
    }
}

private struct DesktopMemoChecklistEditor: View {
    var session: MemoEditorSession
    @FocusState private var focusedItemID: UUID?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    checklistHeader

                    ForEach(session.checklistDrafts) { item in
                        checklistRow(item, proxy: proxy)
                            .id(item.id)
                    }

                    Button {
                        appendAndFocus(using: proxy)
                    } label: {
                        Label("항목 추가", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.accent)
                }
                .padding(18)
            }
        }
        .accessibilityLabel("메모 체크리스트")
    }

    @ViewBuilder
    private var checklistHeader: some View {
        let progress = session.checklistProgress
        if progress.totalCount == 0 {
            Text("항목을 추가하고, 완료한 일에 체크하세요.")
                .font(.callout)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
        } else {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("\(progress.completedCount)/\(progress.totalCount) 완료")
                        .font(.callout.weight(.semibold))
                    Spacer()
                    Text("\(Int(Double(progress.completedCount) / Double(progress.totalCount) * 100))%")
                        .font(.caption.monospacedDigit())
                }
                .foregroundStyle(AppTheme.secondaryText)
                ProgressView(value: Double(progress.completedCount), total: Double(progress.totalCount))
                    .tint(AppTheme.accent)
                    .accessibilityLabel("체크리스트 진행률")
                    .accessibilityValue("\(progress.totalCount)개 중 \(progress.completedCount)개 완료")
            }
            .padding(.bottom, 8)
        }
    }

    private func checklistRow(_ item: MemoChecklistDraft, proxy: ScrollViewProxy) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                session.toggleChecklistItem(id: item.id)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isCompleted ? AppTheme.accent : AppTheme.secondaryText)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.title.isEmpty ? "빈 항목" : item.title) \(item.isCompleted ? "완료 해제" : "완료")")

            TextField("체크 항목", text: Binding(
                get: { item.title },
                set: { session.updateChecklistTitle(id: item.id, title: $0) }
            ), axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1...6)
            .focused($focusedItemID, equals: item.id)
            .strikethrough(item.isCompleted)
            .foregroundStyle(item.isCompleted ? AppTheme.secondaryText : AppTheme.primaryText)
            .onSubmit { appendAndFocus(using: proxy) }
            .onKeyPress(.return) {
                appendAndFocus(using: proxy)
                return .handled
            }

            Menu {
                Button("위로 이동", systemImage: "arrow.up") { moveItem(item.id, down: false) }
                    .disabled(session.checklistDrafts.first?.id == item.id)
                Button("아래로 이동", systemImage: "arrow.down") { moveItem(item.id, down: true) }
                    .disabled(session.checklistDrafts.last?.id == item.id)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("\(item.title.isEmpty ? "빈 항목" : item.title) 항목 이동")

            Button(role: .destructive) {
                if focusedItemID == item.id { focusedItemID = nil }
                session.removeChecklistItem(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.title.isEmpty ? "빈 항목" : item.title) 항목 삭제")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
    }

    private func moveItem(_ id: UUID, down: Bool) {
        guard let index = session.checklistDrafts.firstIndex(where: { $0.id == id }) else { return }
        session.moveChecklistItems(fromOffsets: IndexSet(integer: index), toOffset: down ? index + 2 : index - 1)
    }

    private func appendAndFocus(using proxy: ScrollViewProxy) {
        let itemID: UUID
        if let emptyItem = session.checklistDrafts.last, MemoRules.isBlank(emptyItem.title) {
            itemID = emptyItem.id
        } else {
            session.appendChecklistItem()
            guard let item = session.checklistDrafts.last else { return }
            itemID = item.id
        }
        Swift.Task { @MainActor in
            await Swift.Task.yield()
            proxy.scrollTo(itemID, anchor: .center)
            await Swift.Task.yield()
            focusedItemID = itemID
        }
    }
}

/// Keep rasterization outside body; unrelated save/pin/sidebar updates reuse the image.
private struct DesktopMemoDrawingPreview: View {
    let data: Data
    @State private var preview: NSImage?
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if let preview {
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 900, maxHeight: 900)
                        .padding(24)
                }
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10).stroke(AppTheme.border, lineWidth: 1)
                }
            } else if !data.isEmpty, !hasLoaded {
                ProgressView("필기 미리보기 준비 중")
            } else {
                ContentUnavailableView(
                    data.isEmpty ? "저장된 필기가 없습니다" : "필기 미리보기를 표시하지 못했어요",
                    systemImage: "pencil.tip",
                    description: Text(data.isEmpty
                        ? "이전에 만든 필기 메모입니다. 새 메모는 글 또는 체크리스트로 작성할 수 있어요."
                        : "원본 필기 데이터는 그대로 보관되어 있습니다.")
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: data) {
            hasLoaded = false
            preview = nil
            defer { hasLoaded = true }
            guard !data.isEmpty, let drawing = try? PKDrawing(data: data), !drawing.bounds.isEmpty else { return }
            let bounds = drawing.bounds.insetBy(dx: -24, dy: -24)
            guard let scale = MemoDrawingPreviewRules.scale(width: bounds.width, height: bounds.height) else { return }
            preview = drawing.image(from: bounds, scale: scale)
        }
    }
}

private struct DesktopMemoThumbnail: View {
    let memoID: UUID
    let revision: Date
    @Environment(\.modelContext) private var modelContext
    @State private var preview: NSImage?

    var body: some View {
        Group {
            if let preview { Image(nsImage: preview).renderingMode(.original).resizable().scaledToFit() }
            else { Image(systemName: "pencil.tip").foregroundStyle(AppTheme.secondaryText) }
        }
        .frame(width: 68, height: 56)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: revision) {
            preview = nil
            guard let data = try? MemoDrawingService.data(for: memoID, in: modelContext),
                  let drawing = try? PKDrawing(data: data), !drawing.bounds.isEmpty else { return }
            let bounds = drawing.bounds.insetBy(dx: -8, dy: -8)
            guard let scale = MemoDrawingPreviewRules.scale(width: bounds.width, height: bounds.height) else { return }
            let rendered = drawing.image(from: bounds, scale: min(scale, 240 / max(bounds.width, bounds.height)))
            // Resolve the PencilKit image to a stable bitmap before SwiftUI
            // resizes the small button label.
            if let raster = rendered.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                preview = NSImage(cgImage: raster, size: rendered.size)
            } else {
                preview = rendered
            }
        }
    }
}
