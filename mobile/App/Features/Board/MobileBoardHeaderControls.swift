#if os(iOS)
import PlanBaseCore
import Foundation
import SwiftData
import SwiftUI

struct BoardHeader: View {
    @Binding var selectedDate: Date
    var isTodayBoard: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                stackedDate
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        previousDayButton
                        dateSummary
                        Spacer(minLength: 0)
                        todayButton
                        nextDayButton
                    }
                    stackedDate
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private var stackedDate: some View {
        VStack(alignment: .leading, spacing: 8) {
            dateSummary
            HStack(spacing: 12) {
                previousDayButton
                Spacer(minLength: 8)
                todayButton
                Spacer(minLength: 8)
                nextDayButton
            }
        }
    }

    private var dateSummary: some View {
        PlanDayButton("보드 날짜", selection: $selectedDate) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(DayKey.display(selectedDate))
                        .font(.headline).monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.accent)
                }
                Text(isTodayBoard ? "오늘의 계획" : "이 날짜의 계획")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44, alignment: .leading)
        }
        .accessibilityIdentifier("board-date-title")
        .accessibilityLabel("\(DayKey.display(selectedDate))요일")
        .accessibilityHint("달력에서 보드 날짜를 고릅니다")
        .accessibilityValue(isTodayBoard ? "오늘" : "")
    }

    private var previousDayButton: some View {
        Button {
            selectedDate = DayKey.addingDays(-1, to: selectedDate)
        } label: {
            Image(systemName: "chevron.left")
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("이전 날짜")
    }

    private var todayButton: some View {
        Button("오늘") {
            selectedDate = DayKey.startOfDay(for: Date())
        }
        .buttonStyle(PlanBaseButtonStyle(.secondary))
    }

    private var nextDayButton: some View {
        Button {
            selectedDate = DayKey.addingDays(1, to: selectedDate)
        } label: {
            Image(systemName: "chevron.right")
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("다음 날짜")
    }
}

struct BoardEventStrip: View {
    var events: [CalendarEvent]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !events.isEmpty {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(events) { event in
                            eventLabel(event, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal, 16)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(events) { event in
                                eventLabel(event, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.top, 10)
        }
    }

    private func eventLabel(_ event: CalendarEvent, in shape: some InsettableShape) -> some View {
        let expanded = dynamicTypeSize.isAccessibilitySize
        let category = CalendarEventPalette.color(for: event.color)
        let surface = AppTheme.colors.boardEventBackground
        return Label {
            if expanded {
                Text(event.title)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("board-event-summary")
            } else {
                Text(event.title)
            }
        } icon: {
            Image(systemName: "calendar")
                .foregroundStyle(surface == nil ? AppTheme.primaryText : category)
        }
        .font((expanded ? Font.subheadline : Font.caption).weight(.semibold))
        .padding(.horizontal, expanded ? 12 : 10)
        .padding(.vertical, expanded ? 10 : 7)
        .frame(maxWidth: expanded ? .infinity : nil, minHeight: expanded ? 44 : nil, alignment: .leading)
        .background(surface?.color ?? category.opacity(0.18), in: shape)
        .overlay {
            if surface != nil {
                shape.strokeBorder(AppTheme.border, lineWidth: 1)
            }
        }
        .foregroundStyle(surface == nil ? AppTheme.primaryText : AppTheme.accent)
    }
}

struct BoardQuickAdd: View {
    // Draft and suggestion changes stay within the input view so typing does
    // not rebuild the parent board's task lists or their display snapshots.
    @State private var title = ""
    @State private var quickEntry = SavedTaskQuickEntryController()
    @Environment(\.modelContext) private var modelContext
    @Environment(\.planBaseContentIsActive) private var isActive
    let selectedDate: Date
    let focusRequestID: UUID?
    let revealInput: () -> Void
    var onAdd: (String) -> Bool
    var onSubmitted: (BoardQuickEntryResult?) -> Void
    var onOpenSavedTasks: () -> Void
    var onOpenTemplates: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isTitleFocused: Bool

    private var canAdd: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                titleField
                    .frame(minHeight: 44)
                Button(action: submit) {
                    Image(systemName: "plus")
                        .frame(minWidth: 20)
                }
                .buttonStyle(PlanBaseButtonStyle())
                .disabled(!canAdd)
                .accessibilityLabel("작업 추가")
            }
            .padding(8)
            .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isTitleFocused ? AppTheme.accent : AppTheme.border,
                            lineWidth: isTitleFocused ? 2 : 1)
            }
            .padding(.horizontal, 16)

            SavedTaskQuickEntrySuggestions(controller: quickEntry, selectedDate: selectedDate, onAdd: submitShortcut) {
                isTitleFocused = false
                onOpenSavedTasks()
            } onManageRoutines: {
                isTitleFocused = false
                onOpenTemplates()
            }
            .padding(.horizontal, 16)

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) { reuseButtons }
                } else {
                    HStack(spacing: 8) { reuseButtons }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 12)
        .task(id: isActive) {
            guard isActive else { return }
            quickEntry.refresh(in: modelContext)
        }
        .onChange(of: title) { _, value in quickEntry.update(value, in: modelContext) }
        // A tall header or calendar event can push the field and its first
        // suggestion behind the keyboard. Reveal them once, not per keystroke.
        .onChange(of: isTitleFocused && (dynamicTypeSize.isAccessibilitySize || quickEntry.isPresented)) {
            _, needsSpace in
            if needsSpace { revealInput() }
        }
        .onReceive(NotificationCenter.default.publisher(for: PersistenceCommandService.dataChangedNotification)) { notification in
            guard isActive, PersistenceCommandService.affects(.templates, in: notification) else { return }
            quickEntry.refresh(in: modelContext)
        }
        .onReceive(NotificationCenter.default.publisher(for: CloudKitSyncService.eventChangedNotification)) { notification in
            guard isActive, let summary = CloudKitSyncService.summary(from: notification) else { return }
            quickEntry.refresh(after: summary, in: modelContext)
        }
        .onChange(of: focusRequestID) { _, requestID in
            guard requestID != nil else { return }
            isTitleFocused = true
        }
    }

    @ViewBuilder
    private var reuseButtons: some View {
        Button {
            isTitleFocused = false
            onOpenSavedTasks()
        } label: {
            Label("저장한 작업", systemImage: "bookmark")
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("saved-task-library-button")
        .buttonStyle(PlanBaseButtonStyle(.secondary))
        Button {
            isTitleFocused = false
            onOpenTemplates()
        } label: {
            Label("작업 묶음", systemImage: "square.on.square")
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("template-library-button")
        .accessibilityLabel("작업 묶음")
        .buttonStyle(PlanBaseButtonStyle(.secondary))
    }

    private var titleField: some View {
        TextField(
            dynamicTypeSize.isAccessibilitySize ? "할 일 입력" : "해당 날짜에 할 일 입력",
            text: $title,
            prompt: Text(dynamicTypeSize.isAccessibilitySize ? "할 일 입력" : "해당 날짜에 할 일 입력")
                .foregroundStyle(AppTheme.secondaryText)
        )
        .textFieldStyle(.plain)
        .foregroundStyle(AppTheme.primaryText)
        .focused($isTitleFocused)
        .submitLabel(.done)
        .onSubmit(submit)
        .onKeyPress(.downArrow) { quickEntry.moveSelection(by: 1) ? .handled : .ignored }
        .onKeyPress(.upArrow) { quickEntry.moveSelection(by: -1) ? .handled : .ignored }
        .onKeyPress(.escape) { quickEntry.dismiss() ? .handled : .ignored }
        .accessibilityLabel("해당 날짜에 할 일 입력")
        .accessibilityHint("/로 저장한 작업과 작업 묶음을 찾아보세요.")
    }

    private func submit() {
        let interval = PlanBasePerformanceTrace.begin("TaskSubmit")
        defer { PlanBasePerformanceTrace.end("TaskSubmit", interval) }
        guard canAdd else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if SavedTaskShortcutRules.query(in: trimmedTitle) != nil {
            submitShortcut(nil)
        } else if onAdd(trimmedTitle) {
            finishSubmission(nil)
        }
    }

    private func submitShortcut(_ id: UUID?) {
        guard let result = quickEntry.submit(input: title, selectedID: id, on: selectedDate, in: modelContext) else { return }
        finishSubmission(result)
    }

    private func finishSubmission(_ result: BoardQuickEntryResult?) {
        title = ""
        isTitleFocused = false
        onSubmitted(result)
    }
}

struct BoardStatusPicker: View {
    @Binding var selectedStatus: TaskStatus
    var taskCount: (TaskStatus) -> Int
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilityStatusMenu
            } else {
                HStack(spacing: 8) {
                    statusButtons
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("보드 상태 필터")
    }

    private var accessibilityStatusMenu: some View {
        Menu {
            ForEach(TaskStatus.allCases) { status in
                Button {
                    selectedStatus = status
                } label: {
                    Label(
                        "\(status.title), \(taskCount(status))개",
                        systemImage: status.systemImage
                    )
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selectedStatus.systemImage)
                Text(selectedStatus.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text("\(taskCount(selectedStatus))개")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.bold))
            }
            .foregroundStyle(AppTheme.primaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(AppTheme.border.opacity(0.55), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .accessibilityIdentifier("board-status-filter-menu")
        .accessibilityLabel("보드 상태 필터")
        .accessibilityValue("\(selectedStatus.title), \(taskCount(selectedStatus))개")
        .accessibilityHint("두 번 탭하여 표시할 작업 상태 선택")
    }

    @ViewBuilder
    private var statusButtons: some View {
        ForEach(TaskStatus.allCases) { status in
            BoardStatusFilterButton(
                status: status,
                count: taskCount(status),
                isSelected: status == selectedStatus
            ) {
                selectedStatus = status
            }
        }
    }
}

private struct BoardStatusFilterButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var status: TaskStatus
    var count: Int
    var isSelected: Bool
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: status.systemImage)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    countLabel
                    selectionIndicator
                }
                Text(status.title)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .foregroundStyle(isSelected ? AppTheme.primaryText : AppTheme.secondaryText)
            .background(
                isSelected ? AppTheme.panel : AppTheme.input.opacity(0.72),
                in: RoundedRectangle(cornerRadius: 14)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(
                        isSelected ? accent : AppTheme.border.opacity(0.45),
                        lineWidth: isSelected ? 1.5 : 1
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: isSelected ? accent.opacity(0.06) : .clear,
                radius: 4,
                y: 2
            )
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(MobilePressFeedbackButtonStyle())
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isSelected)
        .accessibilityIdentifier("board-status-filter-\(status.rawValue)")
        .accessibilityLabel("\(status.title), \(count)개")
        .accessibilityValue(isSelected ? "선택됨" : "선택 안 됨")
        .accessibilityHint("\(status.title) 작업을 보여줘요")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityRemoveTraits(isSelected ? [] : .isSelected)
    }

    private var countLabel: some View {
        Text("\(count)")
            .font(.caption.monospacedDigit().weight(.bold))
            .foregroundStyle(isSelected ? AppTheme.primaryText : AppTheme.secondaryText)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(AppTheme.selectedTab.opacity(isSelected ? 0.46 : 0.20), in: Capsule())
    }

    @ViewBuilder
    private var selectionIndicator: some View {
        if isSelected {
            Image(systemName: "checkmark")
                .font(.caption2.weight(.bold))
        }
    }

    private var accent: Color {
        switch status {
        case .todo: AppTheme.secondaryText
        case .doing: AppTheme.accent
        case .done: AppTheme.done
        }
    }
}

#endif
