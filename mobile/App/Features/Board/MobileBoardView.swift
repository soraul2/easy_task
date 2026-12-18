#if os(iOS)
import PlanBaseCore
import SwiftData
import SwiftUI
import Foundation
import UIKit

private enum MobileBoardSheet: Identifiable {
    case task(TodoTask)
    case carryover
    case templates
    case savedTasks
    case review

    var id: String {
        switch self {
        case .task(let task): "task-\(task.id)"
        case .carryover: "carryover"
        case .templates: "templates"
        case .savedTasks: "savedTasks"
        case .review: "review"
        }
    }
}

private struct PendingMobileTaskDeletion {
    var taskID: UUID
    var title: String
}

private struct PendingMobileTaskCompletion {
    var taskID: UUID
    var title: String
    var reminderAt: Date
    var completionDayKey: String?
}

private struct PendingMobileLibrarySave {
    var taskID: UUID
    var title: String
}

private struct MobileLibrarySaveFailureAlertModifier: ViewModifier {
    @Binding var pendingSave: PendingMobileLibrarySave?
    let onRetry: (PendingMobileLibrarySave) -> Void

    func body(content: Content) -> some View {
        content.alert(
            "자주 쓰는 작업으로 저장하지 못했어요",
            isPresented: Binding(
                get: { pendingSave != nil },
                set: { if !$0 { pendingSave = nil } }
            ),
            presenting: pendingSave
        ) { pending in
            Button("취소", role: .cancel) {}
            Button("다시 시도") { onRetry(pending) }
        } message: { pending in
            Text("‘\(pending.title)’ 작업은 보드에 그대로 남아 있어요. 다시 시도해 주세요.")
        }
    }
}

struct MobileBoardActionRequest: Equatable, Identifiable {
    let id: UUID
    let action: PlanBaseBoardAction

    init(id: UUID = UUID(), action: PlanBaseBoardAction) {
        self.id = id
        self.action = action
    }
}

struct MobileBoardView: View {
    @Binding var selectedDate: Date
    @Binding var actionRequest: MobileBoardActionRequest?
    let onStartFocus: (UUID) -> Void
    let onShowTheme: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.planBaseContentIsActive) private var isActive
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .body) private var minimumBoardColumnWidth = 280.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedDayTaskRows: [TodoTask] = []
    @State private var boardTasks: [TodoTask] = []
    @State private var dayEvents: [CalendarEvent] = []
    @State private var carryoverSession: CarryoverInboxSession?

    @State private var quickAddFocusRequestID: UUID?
    @State private var selectedStatus: TaskStatus = .todo
    @State private var presentedSheet: MobileBoardSheet?
    @State private var pendingTaskCompletion: PendingMobileTaskCompletion?
    @State private var pendingTaskDeletion: PendingMobileTaskDeletion?
    @State private var pendingLibrarySave: PendingMobileLibrarySave?
#if DEBUG
    @State private var didSimulateLibrarySaveFailure = false
#endif
    @State private var persistenceFailureMessage: String?
    @State private var statusNotice: String?
    @State private var statusNoticeSummary: String?
    @State private var statusNoticeSubject: String?
    @State private var statusNoticeTone: MobileNoticeTone = .success
    @State private var statusNoticeToken = UUID()
    @State private var statusDestination: (taskID: UUID, status: TaskStatus)?
    @State private var completionUndo: TaskCompletionUndoToken?
    @State private var highlightedTaskID: UUID?
    @State private var pendingScrollTaskID: UUID?
    @State private var pendingSheetNotice: String?
    @State private var pendingSheetStatus: TaskStatus?
    @State private var progressSession: TaskProgressEventQuerySession?

    private var selectedDayKey: String { DayKey.key(for: selectedDate) }
    private var isTodayBoard: Bool { selectedDayKey == DayKey.today }

    init(
        selectedDate: Binding<Date>,
        actionRequest: Binding<MobileBoardActionRequest?>,
        onStartFocus: @escaping (UUID) -> Void = { _ in },
        onShowTheme: @escaping () -> Void = {}
    ) {
        _selectedDate = selectedDate
        _actionRequest = actionRequest
        self.onStartFocus = onStartFocus
        self.onShowTheme = onShowTheme
    }

    private func refreshBoard() throws {
        let interval = PlanBasePerformanceTrace.begin("BoardRead")
        defer { PlanBasePerformanceTrace.end("BoardRead", interval) }
        let rows = try modelContext.fetch(BoundedQueryService.boardTasksDescriptor(selectedDayKey: selectedDayKey))
        let events = try BoundedQueryService.events(
            overlappingStartDayKey: selectedDayKey, endDayKey: selectedDayKey, in: modelContext)
        selectedDayTaskRows = rows
        boardTasks = BoardQueryRules.tasksForBoard(rows, selectedDayKey: selectedDayKey)
        dayEvents = CalendarEventRules.events(onDayKey: selectedDayKey, in: events)
    }

    private var carryoverTasks: [TodoTask] {
        carryoverSession?.tasks ?? []
    }

    var body: some View {
        let tasks = boardTasks.filter { $0.modelContext != nil }
        let displayedTaskIDs = Set(tasks.map(\.id))
        NavigationStack {
            GeometryReader { space in
                VStack(spacing: 0) {
                    // Leave room for the quick-entry row at the largest text
                    // size. The notice adapts to the remaining keyboard space.
                    boardLayout(tasks: tasks)
                        .frame(minHeight: min(112, space.size.height / 2))
                        .clipped()
                    // Interactive feedback must shrink the scroll viewport.
                    if hasNoticeActions { statusNoticeOverlay }
                }
            }
            .background(AppTheme.background.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !hasNoticeActions { statusNoticeOverlay }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: statusNotice)
            .navigationTitle("칸반")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onShowTheme) {
                        Image(systemName: "paintpalette")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("테마 선택")
                    .accessibilityIdentifier("board-theme-button")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { presentedSheet = .carryover } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "tray")
                            CarryoverCountBadge(session: carryoverSession)
                        }
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(carryoverSession?.accessibilityLabel ?? "이월함, 불러오는 중")
                    .accessibilityIdentifier("carryover-button")

                    Button { presentedSheet = .review } label: {
                        Image(systemName: "book.closed")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("회고 작성")
                    .accessibilityIdentifier("review-compose-button")
                }
            }
            .refreshVisibleData(key: selectedDayKey, domains: [.tasks, .calendar], refresh: refreshBoard)
            .carryoverInboxSession($carryoverSession)
            .sheet(item: $presentedSheet, onDismiss: showPendingSheetNotice) { sheet in
                Group {
                    switch sheet {
                    case .task(let task):
                        MobileTaskDetailSheet(task: task, onStartFocus: onStartFocus)
                    case .carryover:
                        if let carryoverSession {
                            MobileCarryoverSheet(
                                session: carryoverSession,
                                onApplied: { pendingSheetNotice = $0 }
                            )
                        }
                    case .savedTasks:
                        SavedTaskLibrarySheet(
                            selectedDate: selectedDate,
                            onAdded: { message in
                                pendingSheetStatus = .todo
                                pendingSheetNotice = message
                            }
                        )
                    case .templates:
                        MobileTemplateLibrarySheet(
                            selectedDate: selectedDate,
                            existingTasks: selectedDayTaskRows,
                            onApplied: {
                                pendingSheetStatus = .todo
                                pendingSheetNotice = $0
                            }
                        )
                    case .review:
                        MobileReviewComposerSheet(
                            selectedDate: selectedDate,
                            onSaved: { pendingSheetNotice = $0 }
                        )
                    }
                }
                .environment(\.dynamicTypeSize, dynamicTypeSize)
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
                Button(pending.completionDayKey.map { TaskCompletionRules.backdatedActionTitle(dayKey: $0) } ?? "완료하기", role: .destructive) {
                    completePendingTask(pending)
                }
                Button("취소", role: .cancel) {}
            } message: { pending in
                Text(
                    "\(pending.title) 작업을 완료하면 " +
                        "\(pending.reminderAt.formatted(date: .abbreviated, time: .shortened)) " +
                        "알림이 중지됩니다. 알림 설정 기록은 계속 유지됩니다."
                )
            }
            .alert("작업을 삭제할까요?", isPresented: Binding(
                get: { pendingTaskDeletion != nil },
                set: { if !$0 { pendingTaskDeletion = nil } }
            ), presenting: pendingTaskDeletion) { pending in
                Button("취소", role: .cancel) {}
                Button("삭제", role: .destructive) { confirmTaskDeletion(pending) }
            } message: { pending in
                Text("‘\(pending.title)’ 작업을 삭제합니다. 삭제한 작업은 되돌릴 수 없어요.")
            }
            .alert("저장하지 못했어요", isPresented: Binding(
                get: { persistenceFailureMessage != nil },
                set: { if !$0 { persistenceFailureMessage = nil } }
            )) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(persistenceFailureMessage ?? "다시 시도해 주세요.")
            }
            .modifier(MobileLibrarySaveFailureAlertModifier(pendingSave: $pendingLibrarySave) { pending in
                saveToLibrary(taskID: pending.taskID, title: pending.title)
            })
            .task(id: isActive) {
                guard isActive else { progressSession?.cancel(); return }
                if progressSession == nil {
                    progressSession = TaskProgressEventQuerySession(context: modelContext)
                }
                progressSession?.apply(taskIDs: displayedTaskIDs)
            }
            .onChange(of: displayedTaskIDs) { _, taskIDs in
                guard isActive else { return }
                progressSession?.apply(taskIDs: taskIDs)
            }
            .onChange(of: actionRequest) { _, request in
                handleActionRequest(request)
            }
            .onAppear {
                handleActionRequest(actionRequest)
            }
            .onDisappear {
                progressSession?.cancel()
                clearBoardNotice()
            }
        }
    }

    private var hasNoticeActions: Bool {
        statusDestination != nil || completionUndo != nil
    }

    @ViewBuilder
    private var statusNoticeOverlay: some View {
        if let statusNotice {
            MobileStatusNotice(
                message: statusNotice, tone: statusNoticeTone,
                summary: statusNoticeSummary, subject: statusNoticeSubject,
                destinationTitle: statusDestinationTitle,
                onShowDestination: showStatusDestination,
                onUndo: completionUndoAction
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var statusDestinationTitle: String? {
        guard let statusDestination else { return nil }
        return "\(statusDestination.status.title) 보기"
    }

    private var completionUndoAction: (() -> Void)? {
        guard completionUndo != nil else { return nil }
        return { undoCompletion() }
    }

    private enum BoardAnchor: Hashable { case quickAdd }

    @ViewBuilder
    private func boardLayout(tasks: [TodoTask]) -> some View {
        GeometryReader { geometry in
            let showsColumns = horizontalSizeClass == .regular
                && !dynamicTypeSize.isAccessibilitySize
                && geometry.size.width >= minimumBoardColumnWidth * 3
            ScrollViewReader { proxy in
                ScrollView {
                    // Measure the fixed set of controls and columns together.
                    // An outer lazy stack can underestimate the column height
                    // during a resize and clamp the scroll offset. The task
                    // rows inside each BoardTaskList remain lazy.
                    VStack(spacing: 0) {
                        boardControls(tasks: tasks, showsColumns: showsColumns, proxy: proxy)
                        if let carryoverSession {
                            CarryoverArrivalBanner(session: carryoverSession) { presentedSheet = .carryover }
                                .padding(.horizontal, 16)
                                .padding(.bottom, carryoverSession.bannerKeys.isEmpty ? 0 : 12)
                        }
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(TaskStatus.allCases) { status in
                                // Keep each list's identity stable while reflowing.
                                VStack(spacing: 12) {
                                    if showsColumns {
                                        HStack {
                                            Label(status.title, systemImage: status.systemImage)
                                                .font(.headline)
                                            Spacer()
                                            Text("\(BoardQueryRules.tasks(tasks, matching: status).count)")
                                                .foregroundStyle(AppTheme.secondaryText)
                                        }
                                        .padding(.horizontal, 16)
                                        .accessibilityIdentifier("board-column-\(status.rawValue)")
                                    }
                                    taskList(
                                        tasks: tasks,
                                        status: status,
                                        showsColumns: showsColumns,
                                        emptyStateMinimumHeight: showsColumns
                                            ? 240 : min(360, max(260, geometry.size.height * 0.4))
                                    )
                                }
                                .frame(maxWidth: showsColumns || selectedStatus == status ? .infinity : 0)
                                .frame(height: showsColumns || selectedStatus == status ? nil : 0)
                                .clipped()
                                .opacity(showsColumns || selectedStatus == status ? 1 : 0)
                                .accessibilityHidden(!showsColumns && selectedStatus != status)
                                .allowsHitTesting(showsColumns || selectedStatus == status)
                            }
                        }
                        .padding(.top, showsColumns ? 16 : 0)
                    }
                    .frame(maxWidth: showsColumns ? .infinity : 820)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("board-accessibility-scroll")
                .onChange(of: pendingScrollTaskID) { _, _ in scrollToDestination(using: proxy) }
                .onChange(of: BoardQueryRules.tasks(tasks, matching: selectedStatus).map(\.id)) { _, _ in
                    scrollToDestination(using: proxy)
                }
            }
        }
    }

    @ViewBuilder
    private func boardControls(tasks: [TodoTask], showsColumns: Bool, proxy: ScrollViewProxy) -> some View {
        BoardHeader(
            selectedDate: $selectedDate,
            isTodayBoard: isTodayBoard,
            selectedDayKey: selectedDayKey
        )
        BoardEventStrip(events: dayEvents.filter { $0.modelContext != nil })
        BoardQuickAdd(
            selectedDate: selectedDate,
            focusRequestID: quickAddFocusRequestID,
            revealInput: { proxy.scrollTo(BoardAnchor.quickAdd, anchor: .top) },
            onAdd: addQuickTask,
            onAddedSavedTask: { title in
                selectedStatus = .todo
                showBoardNotice("‘\(title)’ 추가했어요")
            },
            onOpenSavedTasks: { presentedSheet = .savedTasks },
            onOpenTemplates: { presentedSheet = .templates }
        )
        .id(BoardAnchor.quickAdd)
        BoardStatusPicker(
            selectedStatus: Binding(get: { selectedStatus }, set: selectStatusFilter),
            taskCount: { status in tasks.filter { $0.status == status.rawValue }.count }
        )
        .opacity(showsColumns ? 0 : 1)
        .frame(height: showsColumns ? 0 : nil)
        .clipped()
        .accessibilityHidden(showsColumns)
        .allowsHitTesting(!showsColumns)
    }

    private func taskList(
        tasks: [TodoTask],
        status: TaskStatus,
        showsColumns: Bool,
        emptyStateMinimumHeight: CGFloat
    ) -> some View {
        BoardTaskList(
            tasks: BoardQueryRules.tasks(tasks, matching: status),
            selectedStatus: status,
            selectedDayKey: selectedDayKey,
            isEmbeddedInScrollView: true,
            isBoardEmpty: tasks.isEmpty,
            showsEmptyStateIcon: !showsColumns,
            emptyStateMinimumHeight: emptyStateMinimumHeight,
            onAddTask: { quickAddFocusRequestID = UUID() },
            onEdit: { id in withCurrentTask(id) { presentedSheet = .task($0) } },
            onStartFocus: onStartFocus,
            onDelete: { id, title in
                pendingTaskDeletion = PendingMobileTaskDeletion(taskID: id, title: title)
            },
            onSaveToLibrary: { saveToLibrary(taskID: $0, title: $1) },
            onStatusChange: { id, status in
                withCurrentTask(id) { requestTaskStatusChange(task: $0, status: status) }
            },
            onRecordCompletion: { id, dayKey in
                withCurrentTask(id) {
                    requestTaskStatusChange(task: $0, status: .done, completionDayKey: dayKey)
                }
            },
            progressText: progressText,
            highlightedTaskID: $highlightedTaskID
        )
        .id(status)
    }

    private func withCurrentTask(_ id: UUID, perform action: (TodoTask) -> Void) {
        do {
            let candidates = try modelContext.fetch(BoundedQueryService.taskCandidatesDescriptor(id: id))
            guard let task = BoundedQueryService.representativeTask(from: candidates) else { return }
            action(task)
        } catch {
            persistenceFailureMessage = "작업을 불러오지 못했습니다. 다시 시도해 주세요."
        }
    }

    private func saveToLibrary(taskID: UUID, title: String) {
        do {
#if DEBUG
            if !didSimulateLibrarySaveFailure,
               PlanBaseLaunchEnvironment.isUITesting,
               ProcessInfo.processInfo.arguments.contains("--ui-testing-library-save-failure-once") {
                didSimulateLibrarySaveFailure = true
                throw CocoaError(.fileWriteUnknown)
            }
#endif
            _ = try SavedTaskLibraryService.save(taskID: taskID, in: modelContext)
            pendingLibrarySave = nil
            showBoardNotice("‘\(title)’ 작업을 자주 쓰는 작업으로 저장했어요")
        } catch {
            pendingLibrarySave = PendingMobileLibrarySave(taskID: taskID, title: title)
        }
    }

    private func addQuickTask(_ title: String) -> Bool {
        do {
            try PersistenceCommandService.perform(in: modelContext) {
                let nextOrder = try BoundedQueryService.nextOrder(
                    in: modelContext,
                    dayKey: selectedDayKey,
                    status: .todo
                )
                let task = TodoTask(
                    title: title,
                    status: .todo,
                    plannedAt: selectedDate,
                    order: nextOrder
                )
                modelContext.insert(task)
            }
            selectedStatus = .todo
            return true
        } catch {
            persistenceFailureMessage = "작업을 추가하지 못했습니다. 다시 시도해 주세요."
            return false
        }
    }

    private func confirmTaskDeletion(_ pending: PendingMobileTaskDeletion) {
        let interval = PlanBasePerformanceTrace.begin("TaskDeletion")
        defer { PlanBasePerformanceTrace.end("TaskDeletion", interval) }
        pendingTaskDeletion = nil
        do {
            try PersistenceCommandService.perform(in: modelContext) {
                let candidates = try modelContext.fetch(
                    BoundedQueryService.taskCandidatesDescriptor(id: pending.taskID))
                if let task = BoundedQueryService.representativeTask(from: candidates) {
                    try TaskRules.delete(task, from: modelContext)
                }
            }
            showBoardNotice("작업을 삭제했어요")
        } catch {
            persistenceFailureMessage = "작업을 삭제하지 못했습니다. 다시 시도해 주세요."
        }
    }

    private func requestTaskStatusChange(
        task: TodoTask, status: TaskStatus, completionDayKey: String? = nil
    ) {
        let currentStatus = TaskStatus(rawValue: task.status) ?? .todo
        guard currentStatus != status else { return }

        let now = Date()
        if status == .done,
           currentStatus != .done,
           let reminderAt = TaskReminderRules.upcomingReminderDate(for: task, now: now) {
            pendingTaskCompletion = PendingMobileTaskCompletion(
                taskID: task.id,
                title: task.title.trimmingCharacters(in: .whitespacesAndNewlines),
                reminderAt: reminderAt,
                completionDayKey: completionDayKey
            )
            return
        }

        changeTaskStatus(task: task, status: status, completionDayKey: completionDayKey)
    }

    private func handleActionRequest(_ request: MobileBoardActionRequest?) {
        guard let request else { return }
        actionRequest = nil

        switch request.action {
        case .newTask:
            quickAddFocusRequestID = request.id
        case .confirmCompletion(let taskID):
            do {
                let candidates = try modelContext.fetch(
                    BoundedQueryService.taskCandidatesDescriptor(id: taskID)
                )
                guard let task = BoundedQueryService.representativeTask(from: candidates),
                      task.plannedDayKey == DayKey.today,
                      task.archivedAt == nil,
                      task.status == TaskStatus.doing.rawValue else {
                    showBoardNotice("작업이 변경되어 완료하지 못했습니다", tone: .error)
                    return
                }
                requestTaskStatusChange(task: task, status: .done)
            } catch {
                persistenceFailureMessage = "작업을 다시 불러오지 못했습니다. 다시 시도해 주세요."
            }
        }
    }

    private func completePendingTask(_ pending: PendingMobileTaskCompletion) {
        pendingTaskCompletion = nil
        do {
            let candidates = try modelContext.fetch(
                BoundedQueryService.taskCandidatesDescriptor(id: pending.taskID)
            )
            guard let task = BoundedQueryService.representativeTask(from: candidates) else {
                showBoardNotice("작업이 변경되어 완료하지 못했습니다", tone: .error)
                return
            }
            changeTaskStatus(
                task: task,
                status: .done,
                completionDayKey: pending.completionDayKey
            )
        } catch {
            persistenceFailureMessage = "작업을 다시 불러오지 못했습니다. 다시 시도해 주세요."
        }
    }

    private func changeTaskStatus(
        task: TodoTask,
        status: TaskStatus,
        completionDayKey: String? = nil
    ) {
        let currentStatus = TaskStatus(rawValue: task.status) ?? .todo
        guard currentStatus != status else { return }
        do {
            let undo: TaskCompletionUndoToken?
            if status == .done {
                undo = try TaskCompletionUndoService.complete(
                    task, in: modelContext, completionDayKey: completionDayKey
                )
            } else {
                try PersistenceCommandService.perform(in: modelContext) {
                    try TaskLifecycleService.applyStatus(status, to: task, in: modelContext)
                }
                undo = nil
            }
            if status == .done {
                TaskNotificationScheduler.shared.cancelNotifications(for: [task.id])
            }
            if status == .done {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                UISelectionFeedbackGenerator().selectionChanged()
            }
            showStatusNotice(task: task, status: status, undo: undo)
            if status == .doing {
                Swift.Task {
                    await TaskLiveActivityCoordinator.shared.resumeAfterExplicitStart(taskID: task.id, context: modelContext)
                }
            }
        } catch TaskCompletionUndoService.CompletionError.backdatedDayNoLongerAvailable {
            showBoardNotice("작업 날짜가 변경되어 해당 날짜에 완료로 기록하지 못했어요", tone: .information)
        } catch {
            persistenceFailureMessage = "작업 상태를 변경하지 못했습니다. 다시 시도해 주세요."
        }
    }

    private func showStatusNotice(
        task: TodoTask, status: TaskStatus, undo: TaskCompletionUndoToken? = nil
    ) {
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = status == .done
            ? task.completedDayKey.map { TaskCompletionRules.completionNotice(dayKey: $0) } ?? status.transitionNotice
            : status.transitionNotice
        let message = title.isEmpty
            ? summary
            : "\(title) · \(summary)"
        showBoardNotice(message, duration: undo == nil ? 8 : TaskCompletionUndoService.availabilityDuration)
        statusNoticeSummary = summary
        statusNoticeSubject = title.isEmpty ? nil : title
        statusDestination = (task.id, status)
        completionUndo = undo
    }

    private func progressText(for task: TodoTask, at date: Date) -> String? {
        guard let progressSession else { return nil }
        return TaskProgressEventRules.detailText(
            projection: progressSession.projection(for: task.id),
            status: TaskStatus(rawValue: task.status) ?? .todo,
            now: date,
            completedAt: task.completedAt
        )
    }

    private func showPendingSheetNotice() {
        if let status = pendingSheetStatus {
            pendingSheetStatus = nil
            selectedStatus = status
        }
        guard let message = pendingSheetNotice else { return }
        pendingSheetNotice = nil
        showBoardNotice(message)
    }

    private func selectStatusFilter(_ status: TaskStatus) {
        selectedStatus = status
        // Reaching the moved card by hand consumes the same shortcut. If it
        // expired later the viewport could shift during a checklist tap.
        // Keep cross-day navigation and the full completion undo window.
        guard completionUndo == nil,
              let destination = statusDestination, destination.status == status,
              boardTasks.contains(where: {
                  $0.modelContext != nil && $0.supersededAt == nil &&
                  $0.id == destination.taskID && $0.status == status.rawValue
              }) else { return }
        clearBoardNotice()
        highlightTask(destination.taskID)
    }

    private func showStatusDestination() {
        guard let destination = statusDestination else { return }
        do {
            let candidates = try modelContext.fetch(
                BoundedQueryService.taskCandidatesDescriptor(id: destination.taskID)
            )
            guard let task = BoundedQueryService.representativeTask(from: candidates),
                  let status = TaskStatus(rawValue: task.status),
                  task.archivedAt == nil || status == .done else {
                showBoardNotice("작업이 변경되어 이동할 수 없어요", tone: .information)
                return
            }
            let dayKey = status == .done ? task.completedDayKey : task.plannedDayKey
            guard let dayKey, let date = DayKey.date(from: dayKey) else { return }
            selectedDate = date
            selectedStatus = status
            statusDestination = nil
            highlightTask(task.id)
        } catch {
            persistenceFailureMessage = "작업을 다시 불러오지 못했습니다. 다시 시도해 주세요."
        }
    }

    private func undoCompletion() {
        guard let token = completionUndo else { return }
        do {
            guard try TaskCompletionUndoService.undo(token, in: modelContext) else {
                showBoardNotice("작업이 변경되었거나 취소할 수 있는 시간이 지났어요", tone: .information)
                return
            }
            selectedDate = token.boardDate
            selectedStatus = token.previousStatus
            showBoardNotice("완료를 취소했어요 · 이전 상태로 돌아왔어요")
            highlightTask(token.taskID)
            UISelectionFeedbackGenerator().selectionChanged()
        } catch {
            persistenceFailureMessage = "완료를 취소하지 못했습니다. 다시 시도해 주세요."
        }
    }

    private func highlightTask(_ taskID: UUID) {
        highlightedTaskID = taskID
        pendingScrollTaskID = taskID
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard highlightedTaskID == taskID else { return }
            highlightedTaskID = nil
        }
    }

    private func scrollToDestination(using proxy: ScrollViewProxy) {
        guard let taskID = pendingScrollTaskID,
              BoardQueryRules.tasks(boardTasks, matching: selectedStatus).contains(where: { $0.id == taskID }) else { return }
        DispatchQueue.main.async {
            guard pendingScrollTaskID == taskID else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                proxy.scrollTo(taskID, anchor: .center)
            }
            pendingScrollTaskID = nil
        }
    }

    private func clearBoardNotice() {
        statusNoticeToken = UUID()
        statusNotice = nil
        statusNoticeSummary = nil
        statusNoticeSubject = nil
        statusDestination = nil
        completionUndo = nil
    }

    private func showBoardNotice(
        _ message: String, tone: MobileNoticeTone = .success, duration: TimeInterval = 4
    ) {
        clearBoardNotice()
        let token = statusNoticeToken
        statusNoticeTone = tone
        statusNotice = message

        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard statusNoticeToken == token else { return }
            clearBoardNotice()
        }
    }
}

#endif
