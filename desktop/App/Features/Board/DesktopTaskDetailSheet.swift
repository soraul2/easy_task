import SwiftData
import SwiftUI
import PlanBaseCore

private struct PendingDesktopDetailCompletion {
    var taskID: UUID
    var title: String
    var reminderAt: Date
}

struct TaskDetailSheet: View {
    var task: Task
    private let onSavedForLibrary: (UUID, String) -> Void
    @State private var bookmarkActions = SavedTaskBoardActions()
    @State private var addToLibraryAfterSaving = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var initialDraft: TaskEditorDraftSnapshot
    @State private var editingSnapshot: TaskEditingSnapshot
    @State private var showsDiscardConfirmation = false
    @State private var title: String
    @State private var note: String
    @State private var status: TaskStatus
    @State private var plannedDate: Date
    @State private var selectedPriority: TaskPriority?
    @State private var tagsText: String
    @State private var estimatedMinutesText: String
    @State private var checklistDrafts: [ChecklistItemDraft] = []
    @State private var newChecklistTitle = ""
    @State private var isChecklistLoaded = false
    @State private var checklistLoadFailureMessage: String?
    @State private var persistenceFailureMessage: String?
    @State private var pendingTaskCompletion: PendingDesktopDetailCompletion?
    @FocusState private var isNewChecklistItemFocused: Bool
    #if DEBUG
    @State private var didInjectSaveFailure = false
    #endif

    init(task: Task, onSavedForLibrary: @escaping (UUID, String) -> Void) {
        self.onSavedForLibrary = onSavedForLibrary
        self.task = task
        _initialDraft = State(initialValue: TaskEditorDraftSnapshot(task: task))
        _editingSnapshot = State(initialValue: TaskEditingSnapshot(task: task))
        _title = State(initialValue: task.title)
        _note = State(initialValue: task.note ?? "")
        _status = State(initialValue: TaskStatus(rawValue: task.status) ?? .todo)
        _plannedDate = State(initialValue: task.plannedAt)
        _selectedPriority = State(initialValue: task.priority.flatMap(TaskPriority.init(rawValue:)))
        _tagsText = State(initialValue: task.tags.joined(separator: ", "))
        _estimatedMinutesText = State(initialValue: task.estimatedMinutes.map(String.init) ?? "")
    }

    private var currentDraft: TaskEditorDraftSnapshot {
        var draft = initialDraft
        draft.title = title
        draft.note = note
        draft.status = status
        draft.plannedDate = plannedDate
        draft.priority = selectedPriority
        draft.estimatedMinutesText = estimatedMinutesText
        draft.tagsText = tagsText
        draft.checklist = checklistDrafts
        draft.pendingChecklistTitle = newChecklistTitle
        return draft
    }

    private var hasUnsavedChanges: Bool { currentDraft != initialDraft }

    private func requestDismiss() {
        if hasUnsavedChanges { showsDiscardConfirmation = true }
        else { dismiss() }
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            isChecklistLoaded
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(22)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    DetailFieldLabel("제목")
                    TextField("작업 제목", text: $title)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .padding(10)
                        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(AppTheme.border, lineWidth: 1)
                        }

                    DetailFieldLabel("보드 날짜")
                    DatePicker("보드 날짜", selection: $plannedDate, displayedComponents: .date)
                        .labelsHidden()

                    if let reminderAt = task.reminderAt {
                        DetailFieldLabel(reminderFieldTitle(for: reminderAt))
                        VStack(alignment: .leading, spacing: 6) {
                            Label(
                                reminderAt.formatted(date: .abbreviated, time: .shortened),
                                systemImage: reminderSystemImage(for: reminderAt)
                            )
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)

                            Text(
                                "알림은 iPhone에서 설정·실행됩니다. " +
                                    "Mac에서는 동기화된 시각만 표시합니다."
                            )
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(AppTheme.border, lineWidth: 1)
                        }
                        .accessibilityElement(children: .combine)
                    }

                    DetailFieldLabel("상태")
                    Picker("상태", selection: $status) {
                        ForEach(TaskStatus.allCases) { status in
                            Text(status.title).tag(status)
                        }
                    }
                    .pickerStyle(.segmented)

                    if hasUnsavedChanges && bookmarkActions.bookmark(for: task.id).requiresNewOriginal {
                        Button("변경 사항 저장 후 보관함에 추가", systemImage: "bookmark") {
                            addToLibraryAfterSaving = true
                            requestSave()
                        }
                        .buttonStyle(PlanBaseButtonStyle(.secondary))
                        .disabled(!canSave)
                    } else {
                        SavedTaskBookmarkButton(taskID: task.id, title: task.title, expanded: true)
                    }

                    DetailFieldLabel("메모")
                    TextEditor(text: $note)
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.primaryText)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 110)
                        .padding(8)
                        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(AppTheme.border, lineWidth: 1)
                        }

                    checklistEditor

                    DetailFieldLabel("우선순위")
                    Picker("우선순위", selection: $selectedPriority) {
                        Text("없음").tag(nil as TaskPriority?)
                        ForEach(TaskPriority.allCases) { priority in
                            Text(priority.title).tag(priority as TaskPriority?)
                        }
                    }
                    .pickerStyle(.segmented)

                    DetailFieldLabel("예상 시간")
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            ForEach([15, 30, 60, 120], id: \.self) { minutes in
                                Button(EstimatedTimeFormatter.short(minutes)) {
                                    estimatedMinutesText = String(minutes)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            Button("없음") {
                                estimatedMinutesText = ""
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        HStack(spacing: 8) {
                            TextField("직접 입력", text: $estimatedMinutesText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.primaryText)
                            Text("분")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(10)
                        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(AppTheme.border, lineWidth: 1)
                        }
                    }

                    DetailFieldLabel("태그")
                    TextField("쉼표로 구분해서 입력", text: $tagsText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.primaryText)
                        .padding(10)
                        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(AppTheme.border, lineWidth: 1)
                        }
                }
                .padding(22)
            }

            Divider()

            footer
                .padding(22)
        }
        .frame(minWidth: 540, idealWidth: 580, minHeight: 560, idealHeight: 720)
        .background(AppTheme.panel)
        .savedTaskBookmarks(for: [task], dayKey: task.plannedDayKey, actions: bookmarkActions)
        .task(id: task.id) {
            loadChecklist()
        }
        .alert(
            "예정된 알림이 있습니다",
            isPresented: Binding(
                get: { pendingTaskCompletion != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingTaskCompletion = nil
                    }
                }
            ),
            presenting: pendingTaskCompletion
        ) { pending in
            Button("완료하기", role: .destructive) {
                pendingTaskCompletion = nil
                save(taskID: pending.taskID)
            }
            Button("취소", role: .cancel) {}
        } message: { pending in
            Text(
                "\"\(pending.title)\" 작업을 완료하면 " +
                    "\(pending.reminderAt.formatted(date: .abbreviated, time: .shortened)) " +
                    "iPhone 예약 알림이 중지됩니다. " +
                    "알림 설정 기록은 계속 유지됩니다."
            )
        }
        .planBaseDiscardConfirmation(
            isPresented: $showsDiscardConfirmation,
            hasUnsavedChanges: hasUnsavedChanges,
            onDiscard: { dismiss() }
        )
        .persistenceFailureAlert(message: $persistenceFailureMessage)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("작업 상세 편집")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("\(task.plannedDayKey)에 배치된 작업")
                    .font(.callout)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            Button(action: requestDismiss) {
                Image(systemName: "xmark")
                    .frame(width: PlanBaseControlMetrics.minimumTargetSize,
                           height: PlanBaseControlMetrics.minimumTargetSize)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(AppTheme.secondaryText)
            .accessibilityLabel("작업 편집 취소")
            .help("편집 취소")
        }
    }

    private var footer: some View {
        HStack {
            Spacer()

            Button("취소", action: requestDismiss)
            .buttonStyle(PlanBaseButtonStyle(.secondary))
            .keyboardShortcut(.cancelAction)

            Button {
                addToLibraryAfterSaving = false
                requestSave()
            } label: {
                Label("저장", systemImage: "checkmark")
            }
            .buttonStyle(PlanBaseButtonStyle(.primary))
            .disabled(!canSave)
            .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder
    private var checklistEditor: some View {
        HStack(spacing: 8) {
            DetailFieldLabel("체크리스트")

            if isChecklistLoaded, !checklistDrafts.isEmpty {
                let completedCount = checklistDrafts.filter(\.isCompleted).count
                Text("\(completedCount)/\(checklistDrafts.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()
        }

        if isChecklistLoaded {
            VStack(spacing: 8) {
                ForEach($checklistDrafts) { $draft in
                    ChecklistDraftEditorRow(
                        draft: $draft,
                        canMoveUp: checklistDrafts.first?.id != draft.id,
                        canMoveDown: checklistDrafts.last?.id != draft.id,
                        onMove: { offset in moveChecklistItem(draft.id, by: offset) },
                        onDelete: {
                            deleteChecklistItem(draft.id)
                        },
                        onDrop: { sourceID, placeAfter in
                            moveChecklistItem(
                                sourceID,
                                relativeTo: draft.id,
                                placeAfter: placeAfter
                            )
                        }
                    )
                }

                HStack(spacing: 8) {
                    TextField("체크리스트 항목", text: $newChecklistTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.primaryText)
                        .focused($isNewChecklistItemFocused)
                        .onSubmit(addChecklistItem)

                    Button {
                        addChecklistItem()
                    } label: {
                        Image(systemName: "plus")
                            .frame(width: PlanBaseControlMetrics.minimumTargetSize,
                                   height: PlanBaseControlMetrics.minimumTargetSize)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(AppTheme.secondaryText)
                    .disabled(newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("체크리스트 항목 추가")
                    .help("체크리스트 항목 추가")
                }
                .padding(10)
                .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(AppTheme.border, lineWidth: 1)
                }
            }
        } else if let checklistLoadFailureMessage {
            HStack(spacing: 10) {
                Label(checklistLoadFailureMessage, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(AppTheme.secondaryText)

                Spacer()

                Button {
                    loadChecklist()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("체크리스트 다시 불러오기")
            }
            .padding(10)
            .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(AppTheme.border, lineWidth: 1)
            }
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, minHeight: 42)
        }
    }

    private func requestSave() {
        let currentStatus = TaskStatus(rawValue: task.status) ?? .todo
        if status == .done,
           currentStatus != .done,
           let reminderAt = TaskReminderRules.upcomingReminderDate(for: task, now: Date()) {
            pendingTaskCompletion = PendingDesktopDetailCompletion(
                taskID: task.id,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                reminderAt: reminderAt
            )
            return
        }
        save(taskID: task.id)
    }

    private func save(taskID: UUID) {
        guard canSave else { return }
        let estimateInput = parsedEstimatedMinutesInput()
        if let errorMessage = estimateInput.errorMessage {
            persistenceFailureMessage = errorMessage
            return
        }
        do {
            guard taskID == editingSnapshot.taskID else {
                persistenceFailureMessage = "작업이 변경되어 저장하지 못했습니다."
                return
            }
            _ = try TaskEditingService.save(
                original: editingSnapshot,
                draft: currentDraft,
                updatesReminder: false,
                in: modelContext
            ) {
                #if DEBUG
                // Exercise rollback and retained editor drafts in the isolated UI fixture.
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--ui-testing"),
                   arguments.contains("--ui-testing-task-detail-save-failure-once"),
                   !didInjectSaveFailure {
                    didInjectSaveFailure = true
                    throw NSError(domain: "PlanBaseUITest.TaskDetailSave", code: 1)
                }
                #endif
            }
            if addToLibraryAfterSaving { onSavedForLibrary(taskID, title) }
            dismiss()
        } catch let failure as TaskEditingService.Failure {
            persistenceFailureMessage = failure.localizedDescription
        } catch {
            persistenceFailureMessage = "작업을 저장하지 못했습니다."
        }
    }

    private func reminderFieldTitle(for reminderAt: Date) -> String {
        if status == .done {
            return "설정했던 알림"
        }
        return reminderAt.timeIntervalSinceReferenceDate <= Date().timeIntervalSinceReferenceDate ? "지난 알림" : "알림"
    }

    private func reminderSystemImage(for reminderAt: Date) -> String {
        status == .done || reminderAt.timeIntervalSinceReferenceDate <= Date().timeIntervalSinceReferenceDate ? "bell.slash" : "bell"
    }

    private func parsedEstimatedMinutesInput() -> (value: Int?, errorMessage: String?) {
        do { return (try TaskEstimateRules.parse(estimatedMinutesText), nil) }
        catch { return (nil, error.localizedDescription) }
    }

    private func loadChecklist() {
        checklistLoadFailureMessage = nil
        do {
            let items = try TaskChecklistService.items(for: task.id, in: modelContext)
            checklistDrafts = TaskChecklistService.drafts(from: items)
            renumberChecklistDrafts()
            initialDraft.checklist = checklistDrafts
            editingSnapshot = editingSnapshot.includingChecklist(items)
            isChecklistLoaded = true
        } catch {
            checklistDrafts = []
            isChecklistLoaded = false
            checklistLoadFailureMessage = "체크리스트를 불러오지 못했습니다."
        }
    }

    private func addChecklistItem() {
        let itemTitle = newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !itemTitle.isEmpty else { return }

        checklistDrafts.append(ChecklistItemDraft(
            title: itemTitle,
            order: Double(checklistDrafts.count + 1) * 100
        ))
        newChecklistTitle = ""
        isNewChecklistItemFocused = true
    }

    private func deleteChecklistItem(_ id: UUID) {
        checklistDrafts.removeAll { $0.id == id }
        renumberChecklistDrafts()
    }

    private func moveChecklistItem(
        _ sourceID: UUID,
        relativeTo targetID: UUID,
        placeAfter: Bool
    ) -> Bool {
        guard sourceID != targetID,
              let sourceIndex = checklistDrafts.firstIndex(where: { $0.id == sourceID }) else {
            return false
        }

        let movedDraft = checklistDrafts.remove(at: sourceIndex)
        guard let targetIndex = checklistDrafts.firstIndex(where: { $0.id == targetID }) else {
            checklistDrafts.insert(movedDraft, at: sourceIndex)
            return false
        }

        let insertionIndex = min(targetIndex + (placeAfter ? 1 : 0), checklistDrafts.count)
        checklistDrafts.insert(movedDraft, at: insertionIndex)
        renumberChecklistDrafts()
        return true
    }

    private func moveChecklistItem(_ id: UUID, by offset: Int) {
        guard let index = checklistDrafts.firstIndex(where: { $0.id == id }),
              checklistDrafts.indices.contains(index + offset) else { return }
        _ = moveChecklistItem(id, relativeTo: checklistDrafts[index + offset].id, placeAfter: offset > 0)
    }

    private func renumberChecklistDrafts() {
        for index in checklistDrafts.indices {
            checklistDrafts[index].order = Double(index + 1) * 100
        }
    }

}

private struct ChecklistDraftEditorRow: View {
    @Binding var draft: ChecklistItemDraft
    var canMoveUp: Bool
    var canMoveDown: Bool
    var onMove: (Int) -> Void
    var onDelete: () -> Void
    var onDrop: (UUID, Bool) -> Bool
    @State private var isDropTargeted = false
    @FocusState private var isReorderFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button {
                draft.isCompleted.toggle()
            } label: {
                Image(systemName: draft.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: PlanBaseControlMetrics.minimumTargetSize,
                           height: PlanBaseControlMetrics.minimumTargetSize)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(draft.isCompleted ? AppTheme.done : AppTheme.secondaryText)
            .accessibilityLabel("\(draft.title) 체크리스트 항목")
            .accessibilityValue(draft.isCompleted ? "완료" : "미완료")
            .help(draft.isCompleted ? "완료 해제" : "완료 표시")

            TextField("체크리스트 항목", text: $draft.title)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.primaryText)
                .strikethrough(draft.isCompleted)

            Button(role: .destructive) {
                onDelete()
            } label: {
                Image(systemName: "trash")
                    .frame(width: PlanBaseControlMetrics.minimumTargetSize,
                           height: PlanBaseControlMetrics.minimumTargetSize)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(AppTheme.secondaryText)
            .accessibilityLabel("\(draft.title) 체크리스트 항목 삭제")
            .help("체크리스트 항목 삭제")

            Menu {
                Button("위로 이동") { move(-1) }.disabled(!canMoveUp)
                Button("아래로 이동") { move(1) }.disabled(!canMoveDown)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .frame(width: PlanBaseControlMetrics.minimumTargetSize,
                           height: PlanBaseControlMetrics.minimumTargetSize)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .focused($isReorderFocused)
            .accessibilityLabel("\(draft.title) 순서 변경")
            .help("순서 변경: 위로 이동 또는 아래로 이동")

            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: PlanBaseControlMetrics.minimumTargetSize,
                       height: PlanBaseControlMetrics.minimumTargetSize)
                .contentShape(Rectangle())
                .draggable(draft.id.uuidString)
                .help("드래그해서 순서 변경")
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 42)
        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    isDropTargeted ? AppTheme.accent : AppTheme.border,
                    lineWidth: isDropTargeted ? 2 : 1
                )
        }
        .dropDestination(for: String.self) { items, location in
            guard let idString = items.first,
                  let sourceID = UUID(uuidString: idString) else {
                return false
            }
            return onDrop(sourceID, location.y > 21)
        } isTargeted: { isTargeted in
            isDropTargeted = isTargeted
        }
        .accessibilityActions {
            if canMoveUp { Button("위로 이동") { move(-1) } }
            if canMoveDown { Button("아래로 이동") { move(1) } }
        }
    }

    private func move(_ offset: Int) {
        onMove(offset)
        isReorderFocused = true
    }
}

struct DetailFieldLabel: View {
    var title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.secondaryText)
    }
}
