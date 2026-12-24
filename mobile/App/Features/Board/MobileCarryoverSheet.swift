#if os(iOS)
import PlanBaseCore
import Foundation
import SwiftData
import SwiftUI

struct MobileCarryoverSheet: View {
    var session: CarryoverInboxSession
    private var tasks: [TodoTask] { session.displayedTasks }
    var onApplied: (String) -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var movedTaskIDs: Set<UUID> = []
    @State private var message: String?
    @State private var isErrorMessage = false
    @State private var pendingBatch: CarryoverBatch?

    private var remainingTasks: [TodoTask] {
        tasks.filter { !movedTaskIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CarryoverInboxSummary(session: session)
                }
                .listRowBackground(Color.clear)
                if remainingTasks.isEmpty && session.errorMessage == nil {
                    ContentUnavailableView {
                        Label {
                            Text("이월할 작업 없음")
                                .lineLimit(nil)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "tray")
                        }
                    } description: {
                        Text("과거 날짜에 남아 있는 미완료 작업이 없습니다.")
                    }
                        .listRowBackground(Color.clear)
                } else {
                    if !remainingTasks.isEmpty {
                        Section("일괄 처리") {
                            Button {
                                pendingBatch = CarryoverBatch(.moveToToday, tasks: remainingTasks)
                            } label: {
                                Label("모두 오늘로 이월", systemImage: "calendar.badge.plus")
                            }
                            Button(role: .destructive) {
                                pendingBatch = CarryoverBatch(.complete, tasks: remainingTasks)
                            } label: {
                                Label("원래 날짜에 모두 완료", systemImage: "checkmark.circle")
                            }
                        }
                        .listRowBackground(AppTheme.panel)
                    }
                    ForEach([true, false], id: \.self) { isNew in
                        let group = remainingTasks.filter {
                            session.presentedNewKeys.contains(CarryoverEntryKey($0)) == isNew
                        }
                        if !group.isEmpty {
                            Section(isNew ? "새로 들어온 작업" : "이전에 남은 작업") {
                                ForEach(group) { task in carryoverRow(task) }
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let message {
                    MobileNoticeBanner(
                        message: isErrorMessage ? message : "오늘로 이월했어요",
                        tone: isErrorMessage ? .error : .success
                    )
                        .accessibilityLabel(message)
                        .accessibilityIdentifier("carryover-result-notice")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(AppTheme.background)
                }
            }
            .navigationTitle("이월함")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .foregroundStyle(AppTheme.primaryText)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) { FeatureHelpButton(.carryover) }
            }
        }
        .task(id: session.snapshotRevision) { session.didDisplayInbox() }
        .onDisappear { session.endPresentation() }
        .tint(AppTheme.accent)
        .presentationBackground(AppTheme.background)
        .carryoverBatchConfirmation($pendingBatch, onConfirm: applyBatch)
        // On small phones the batch controls can fill a medium sheet before even the first row.
        .presentationDetents(remainingTasks.isEmpty && !dynamicTypeSize.isAccessibilitySize
            ? [.medium, .large] : [.large])
    }

    private func carryoverRow(_ task: TodoTask) -> some View {
        Button {
            moveToToday(task)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    Text(DayKey.date(from: task.plannedDayKey).map(DayKey.display) ?? task.plannedDayKey)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.right.circle")
            }
            .frame(minHeight: PlanBaseControlMetrics.minimumTargetSize)
        }
        .accessibilityLabel("\(task.title), 오늘로 이월")
        .accessibilityValue("원래 날짜 \(DayKey.date(from: task.plannedDayKey).map(DayKey.display) ?? task.plannedDayKey)")
        .accessibilityHint("원래 날짜의 미완료 작업을 오늘 할 일로 옮겨요")
        .listRowBackground(AppTheme.panel)
    }

    private func applyBatch(_ batch: CarryoverBatch) {
        let now = Date()
        do {
            guard let confirmed = try batch.confirmedTasks(in: modelContext, now: now) else {
                session.refresh()
                showError("이월할 작업이 변경됐어요. 목록을 확인한 뒤 다시 시도해 주세요.")
                return
            }
            try PersistenceCommandService.perform(in: modelContext) {
                switch batch.action {
                case .complete:
                    try TaskLifecycleService.completeOnPlannedDays(confirmed, in: modelContext, now: now)
                case .moveToToday:
                    var nextOrder = try BoundedQueryService.nextOrder(
                        in: modelContext, dayKey: DayKey.key(for: now), status: .todo
                    )
                    for task in confirmed {
                        try TaskLifecycleService.bringToToday(task, in: modelContext, order: nextOrder, now: now)
                        nextOrder += 100
                    }
                }
            }
            switch batch.action {
            case .complete:
                TaskNotificationScheduler.shared.cancelNotifications(for: confirmed.map(\.id))
                onApplied("\(confirmed.count)개 작업을 원래 날짜에 완료 처리했어요")
            case .moveToToday:
                onApplied("\(confirmed.count)개 작업을 오늘로 이월했어요")
            }
            dismiss()
        } catch {
            showError(batch.action == .complete ? "이월 작업을 완료하지 못했습니다" : "작업을 이월하지 못했습니다")
        }
    }

    private func moveToToday(_ task: TodoTask) {
        do {
            guard let task = try CarryoverInboxRules.currentTasks(withIDs: [task.id], in: modelContext).first else {
                session.refresh()
                showError("이월할 작업이 변경되었습니다")
                return
            }
            try PersistenceCommandService.perform(in: modelContext) {
                let now = Date()
                let nextOrder = try BoundedQueryService.nextOrder(
                    in: modelContext,
                    dayKey: DayKey.key(for: now),
                    status: .todo
                )
                try TaskLifecycleService.bringToToday(
                    task,
                    in: modelContext,
                    order: nextOrder,
                    now: now
                )
            }
            movedTaskIDs.insert(task.id)
            let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let notice = title.isEmpty ? "작업을 오늘로 이월했어요" : "\(title) · 오늘로 이월했어요"
            isErrorMessage = false
            message = notice
            onApplied(notice)
        } catch {
            showError("작업을 이월하지 못했습니다")
        }
    }

    private func showError(_ errorMessage: String) {
        isErrorMessage = true
        message = errorMessage
    }
}

#endif
