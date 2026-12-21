#if os(iOS)
import PlanBaseCore
import Foundation
import SwiftData
import SwiftUI

struct BoardTaskList: View {
    var tasks: [TodoTask]
    var selectedStatus: TaskStatus
    var selectedDayKey: String
    var isEmbeddedInScrollView = false
    var isBoardEmpty: Bool
    var showsEmptyStateIcon: Bool
    var emptyStateMinimumHeight: CGFloat
    var onAddTask: () -> Void
    var onEdit: (UUID) -> Void
    var onStartFocus: (UUID) -> Void
    var onDelete: (UUID, String) -> Void
    var onSaveToLibrary: (UUID, String) -> Void
    var onStatusChange: (UUID, TaskStatus) -> Void
    var onRecordCompletion: (UUID, String) -> Void
    var progressText: ((TodoTask, Date) -> String?)? = nil
    var highlightedTaskID: Binding<UUID?>

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            Group {
                if isEmbeddedInScrollView {
                    LazyVStack(spacing: 12) {
                        taskRows(at: timeline.date)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, MobileLayout.bottomTabClearance)
                    .accessibilityIdentifier("board-task-list")
                } else {
                    List {
                        taskRows(at: timeline.date)
                    }
                    .listStyle(.plain)
                    .accessibilityIdentifier("board-task-list")
                    .safeAreaInset(edge: .bottom) {
                        Color.clear
                            .frame(height: MobileLayout.bottomTabClearance)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func taskRows(at date: Date) -> some View {
        // ForEach retains its child closure across a deletion. Capture all
        // display values before that closure can outlive a SwiftData row.
        let rows = tasks.compactMap { task -> MobileBoardTaskRowContent? in
            guard task.modelContext != nil, !task.isDeleted else { return nil }
            return MobileBoardTaskRowContent(
                card: MobileTaskCardContent(task), progressText: progressText?(task, date))
        }
        if rows.isEmpty {
            BoardEmptyStateView(
                status: selectedStatus,
                isBoardEmpty: isBoardEmpty,
                showsIcon: showsEmptyStateIcon,
                minimumHeight: emptyStateMinimumHeight,
                onAddTask: onAddTask
            )
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("board-empty-\(selectedStatus.rawValue)")
        } else {
            if selectedStatus == .doing {
                MobileDoingFocusLauncher(
                    rows: rows,
                    onStartFocus: onStartFocus
                )
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            ForEach(rows) { row in
                MobileTaskRow(
                    task: row.card,
                    onEdit: { onEdit(row.id) },
                    onStartFocus: { onStartFocus(row.id) },
                    onDelete: { onDelete(row.id, row.card.title) },
                    onSaveToLibrary: { onSaveToLibrary(row.id, row.card.title) },
                    onStatusChange: { onStatusChange(row.id, $0) },
                    onRecordCompletion: { onRecordCompletion(row.id, $0) },
                    selectedDayKey: selectedDayKey,
                    progressText: row.progressText
                )
                .id(row.id)
                .overlay {
                    MobileTaskHighlight(taskID: row.id, highlightedTaskID: highlightedTaskID)
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
    }
}

// Only the border should update when the three-second highlight expires.
// Rebuilding the open task menu can interrupt an action under the user's finger.
private struct MobileTaskHighlight: View {
    let taskID: UUID
    @Binding var highlightedTaskID: UUID?

    var body: some View {
        if highlightedTaskID == taskID {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(AppTheme.accent, lineWidth: 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct MobileDoingFocusLauncher: View {
    var rows: [MobileBoardTaskRowContent]
    var onStartFocus: (UUID) -> Void

    var body: some View {
        Group {
            if rows.count == 1, let row = rows.first {
                Button {
                    onStartFocus(row.id)
                } label: {
                    launcherLabel(
                        detail: displayTitle(for: row.card),
                        trailingSystemImage: "chevron.right"
                    )
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    ForEach(rows) { row in
                        Button(displayTitle(for: row.card)) {
                            onStartFocus(row.id)
                        }
                    }
                } label: {
                    launcherLabel(
                        detail: "진행 중인 작업 \(rows.count)개 중 선택",
                        trailingSystemImage: "chevron.down"
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("board-doing-focus-launcher")
        .accessibilityLabel(rows.count == 1
            ? "진행 중인 작업으로 집중 시작"
            : "집중할 진행 중 작업 선택")
    }

    private func launcherLabel(
        detail: String,
        trailingSystemImage: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "timer")
                .font(.title3.weight(.medium))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 28, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text("집중 시작")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.primaryText)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Image(systemName: trailingSystemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(AppTheme.input.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
    }

    private func displayTitle(for task: MobileTaskCardContent) -> String {
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "제목 없는 작업" : title
    }
}

private struct MobileBoardTaskRowContent: Identifiable {
    let card: MobileTaskCardContent
    let progressText: String?
    var id: UUID { card.id }
}

// Constructed before entering a lazy row closure. Rendering and actions retain
// values and logical IDs; the board resolves the current representative model.
private struct MobileTaskCardContent {
    let id: UUID
    let title: String
    let note: String?
    let status: String
    let priority: String?
    let tags: [String]
    let estimatedMinutes: Int?
    let reminderAt: Date?
    let plannedDayKey: String
    let datePresentation: TaskHistoryDatePresentation?

    init(_ task: TodoTask) {
        id = task.id
        title = task.title
        note = task.note
        status = task.status
        priority = task.priority
        tags = task.tags
        estimatedMinutes = task.estimatedMinutes
        reminderAt = task.reminderAt
        plannedDayKey = task.plannedDayKey
        datePresentation = task.status == TaskStatus.done.rawValue
            ? TaskHistoryDatePresentation(task: task) : nil
    }
}

private struct MobileTaskRow: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var task: MobileTaskCardContent
    @State private var isChecklistExpanded = true
    var onEdit: () -> Void
    var onStartFocus: () -> Void
    var onDelete: () -> Void
    var onSaveToLibrary: () -> Void
    var onStatusChange: (TaskStatus) -> Void
    var onRecordCompletion: (String) -> Void
    var selectedDayKey: String
    var progressText: String?
    @Query private var checklistItemRows: [TaskChecklistItem]
    @State private var checklistSaveError: String?

    init(
        task: MobileTaskCardContent,
        onEdit: @escaping () -> Void,
        onStartFocus: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onSaveToLibrary: @escaping () -> Void,
        onStatusChange: @escaping (TaskStatus) -> Void,
        onRecordCompletion: @escaping (String) -> Void,
        selectedDayKey: String,
        progressText: String? = nil
    ) {
        self.task = task
        self.onEdit = onEdit
        self.onStartFocus = onStartFocus
        self.onDelete = onDelete
        self.onSaveToLibrary = onSaveToLibrary
        self.onStatusChange = onStatusChange
        self.onRecordCompletion = onRecordCompletion
        self.selectedDayKey = selectedDayKey
        self.progressText = progressText
        _checklistItemRows = Query(TaskChecklistService.descriptor(taskID: task.id))
    }

    private var checklistItems: [TaskChecklistItem] {
        checklistItemRows.filter { $0.modelContext != nil }
    }

    private var status: TaskStatus {
        TaskStatus(rawValue: task.status) ?? .todo
    }

    private var priority: TaskPriority? {
        task.priority.flatMap(TaskPriority.init(rawValue:))
    }

    private var visibleTags: [String] {
        task.tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var checklistProgress: ChecklistProgress {
        TaskChecklistService.progress(in: checklistItems)
    }

    private var reminderPresentation: (title: String, systemImage: String)? {
        guard let reminderAt = TaskReminderRules.normalizedDate(task.reminderAt) else {
            return nil
        }
        let formatted = reminderAt.formatted(date: .abbreviated, time: .shortened)
        if status == .done {
            return ("설정했던 알림 · \(formatted)", "bell.slash.fill")
        }
        if reminderAt.timeIntervalSinceReferenceDate <= Date().timeIntervalSinceReferenceDate {
            return ("지난 알림 · \(formatted)", "bell.slash.fill")
        }
        let report = TaskNotificationScheduler.shared.report
        if report.readFailed {
            return ("예약 확인 필요 · \(formatted)", "bell.badge")
        }
        switch report.issues[task.id] {
        case .notScheduled:
            return ("예약 실패 · \(formatted)", "bell.slash.fill")
        case .previousRemains:
            return ("이전 알림 유지 중 · 변경 요청 \(formatted)", "bell.badge")
        case .denied, .permissionRequired:
            return ("권한 필요 · \(formatted)", "bell.slash.fill")
        case nil:
            break
        }
        return (formatted, "bell.fill")
    }

    private var hasSummary: Bool {
        priority != nil || task.estimatedMinutes != nil || progressText != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                taskTitleButton
                taskMenu
            }

            if let datePresentation = task.datePresentation {
                MobileTaskMetadataLabel(title: datePresentation.text, systemImage: "calendar")
                    .accessibilityLabel(datePresentation.accessibilityLabel)
                    .accessibilityIdentifier("\(task.title) 계획일과 완료일")
            }

            if hasSummary {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { summaryDetails }
                    VStack(alignment: .leading, spacing: 8) { summaryDetails }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let reminderPresentation {
                MobileTaskMetadataLabel(
                    title: reminderPresentation.title,
                    systemImage: reminderPresentation.systemImage
                )
                .accessibilityIdentifier("\(task.title) 알림 기록")
            }

            if !visibleTags.isEmpty {
                Text(visibleTags.map { "#\($0)" }.joined(separator: "  "))
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !checklistProgress.isEmpty {
                checklistSection
            }

            Rectangle()
                .fill(AppTheme.border.opacity(0.45))
                .frame(height: 1)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    statusControl
                    if status != .done { focusButton }
                }
            } else {
                HStack(spacing: 8) {
                    statusControl
                    if status != .done { focusButton }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    status == .doing ? AppTheme.accent.opacity(0.36) : AppTheme.border.opacity(0.70),
                    lineWidth: 1
                )
        }
        .shadow(color: .black.opacity(0.025), radius: 4, y: 2)
    }

    @ViewBuilder
    private var summaryDetails: some View {
        if let priority {
            MobileTaskMetadataLabel(title: priority.title, systemImage: "flag")
        }
        if let estimatedMinutes = task.estimatedMinutes {
            MobileTaskMetadataLabel(
                title: "예상 \(EstimatedTimeFormatter.short(estimatedMinutes))",
                systemImage: "clock"
            )
        }
        if let progressText {
            MobileTaskMetadataLabel(title: progressText, systemImage: "clock.arrow.circlepath")
                .accessibilityLabel("진행 상태로 둔 시간, \(progressText)")
                .accessibilityHint("집중 타이머의 집중 시간과 별도로 기록해요")
        }
    }

    private var statusControl: some View {
        MobileTaskStatusSlider(
            taskTitle: task.title,
            status: status,
            accentColor: AppTheme.accent,
            completionTitle: TaskCompletionRules.defaultActionTitle(selectedDayKey: selectedDayKey),
            onChange: onStatusChange
        )
    }

    private var focusButton: some View {
        Button(action: onStartFocus) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    Label("집중 시작", systemImage: "timer")
                        .frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    Image(systemName: "timer")
                        .frame(width: 44, height: 44)
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(AppTheme.accent)
            .background(AppTheme.input.opacity(0.60), in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(MobilePressFeedbackButtonStyle())
        .accessibilityIdentifier("\(task.title) 집중 시작")
        .accessibilityLabel("\(task.title) 집중 시작")
    }

    private var taskTitleButton: some View {
        Button(action: onEdit) { taskText.frame(minHeight: 44, alignment: .topLeading).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(task.title) 작업 편집")
            .accessibilityLabel("\(task.title) 작업 편집")
            .accessibilityValue(task.note ?? "")
            .accessibilityHint("제목, 메모와 체크리스트를 확인하고 편집해요")
    }

    private var taskText: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(task.title)
                .font(.headline)
                .strikethrough(status == .done)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(status == .done
                    ? AppTheme.secondaryText
                    : AppTheme.primaryText)
            if let note = task.note,
               !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var taskMenu: some View {
        Menu {
            Button("작업 편집", systemImage: "pencil", action: onEdit)
            Button("자주 쓰는 작업으로 저장", systemImage: "bookmark", action: onSaveToLibrary)
            if let dayKey = TaskCompletionRules.backdatedDayKey(
                selectedDayKey: selectedDayKey, plannedDayKey: task.plannedDayKey, status: status
            ) {
                Button(TaskCompletionRules.backdatedActionTitle(dayKey: dayKey), systemImage: "calendar.badge.checkmark") {
                    onRecordCompletion(dayKey)
                }
                .accessibilityIdentifier("\(task.title) 선택 날짜에 완료")
            }
            Button("작업 삭제", systemImage: "trash", role: .destructive, action: onDelete)
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("\(task.title) 작업 메뉴")
        .accessibilityLabel("\(task.title) 작업 메뉴")
    }

    private var checklistSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) {
                    isChecklistExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Label(
                        "\(checklistProgress.completedCount)/\(checklistProgress.totalCount)",
                        systemImage: checklistProgress.isComplete
                            ? "checkmark.circle.fill"
                            : "checklist"
                    )
                    .font(.caption.weight(.semibold))

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .rotationEffect(.degrees(isChecklistExpanded ? 180 : 0))
                }
                .foregroundStyle(AppTheme.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(task.title)-checklist-progress")
            .accessibilityLabel("\(task.title) 체크리스트")
            .accessibilityValue(
                "\(checklistProgress.completedCount)개 완료, " +
                "전체 \(checklistProgress.totalCount)개, " +
                (isChecklistExpanded ? "펼쳐짐" : "접힘")
            )
            .accessibilityHint(isChecklistExpanded ? "두 번 탭하여 접기" : "두 번 탭하여 펼치기")

            if isChecklistExpanded {
                VStack(spacing: 0) {
                    ForEach(checklistItems) { item in
                        Button {
                            toggleChecklistItem(item)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Image(systemName: item.isCompleted
                                    ? "checkmark.circle.fill"
                                    : "circle")
                                    .foregroundStyle(item.isCompleted
                                        ? AppTheme.accent
                                        : AppTheme.secondaryText)
                                Text(item.title)
                                    .font(.subheadline)
                                    .strikethrough(item.isCompleted)
                                    .foregroundStyle(item.isCompleted
                                        ? AppTheme.secondaryText
                                        : AppTheme.primaryText)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(item.title) 체크리스트 항목")
                        .accessibilityValue(item.isCompleted ? "완료" : "미완료")
                        .accessibilityHint(item.isCompleted
                            ? "두 번 탭하여 미완료로 변경"
                            : "두 번 탭하여 완료로 변경")

                        if item.id != checklistItems.last?.id {
                            Divider()
                                .overlay(AppTheme.border.opacity(0.35))
                        }
                    }
                }
                .background(AppTheme.input.opacity(0.44), in: RoundedRectangle(cornerRadius: 12))
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }

            if let checklistSaveError {
                Label(checklistSaveError, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
    }

    private func toggleChecklistItem(_ item: TaskChecklistItem) {
        do {
            try PersistenceCommandService.perform(in: modelContext) {
                TaskChecklistService.setCompletion(!item.isCompleted, for: item)
            }
            checklistSaveError = nil
        } catch {
            checklistSaveError = "체크 상태를 저장하지 못했습니다"
        }
    }
}

private struct MobileTaskMetadataLabel: View {
    var title: String
    var systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption)
            .foregroundStyle(AppTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
    }
}

#endif
