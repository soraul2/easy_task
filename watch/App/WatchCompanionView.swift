#if os(watchOS)
import PlanBaseCore
import SwiftUI

struct WatchCompanionView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller = WatchCompanionController.shared
    @State private var title = ""
    @State private var pendingCompletion: WatchCompanionTask?
    @State private var pendingBookmark: WatchCompanionTask?

    private var tasks: [WatchCompanionTask] {
        controller.state.snapshot?.dayKey == DayKey.today ? controller.state.projectedTasks : []
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("iPhone 연동 모드").font(.caption)
                            Spacer(minLength: 2)
                            Button { controller.refresh() } label: { Image(systemName: "arrow.clockwise") }
                                .buttonStyle(.plain)
                                .accessibilityLabel("목록 새로 받기")
                        }
                        if let snapshot = controller.state.snapshot {
                            Text("받은 시각 \(snapshot.generatedAt.formatted(date: .omitted, time: .shortened))")
                                .font(.caption2).foregroundStyle(.secondary)
                            if snapshot.dayKey != DayKey.today {
                                Text("오늘 목록이 필요해요. iPhone에서 PlanBase를 열어 주세요.")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        } else {
                            Text("연결된 iPhone에서 PlanBase를 한 번 열어 주세요. 처음 목록을 받은 뒤 사용할 수 있어요.")
                                .font(.caption)
                        }
                        if !controller.state.pending.isEmpty {
                            Text("iPhone 반영 대기 \(controller.state.pending.count)건")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }

                if let issue = controller.issue {
                    Section { Text(issue).font(.caption).foregroundStyle(.orange) }
                }
                if let failure = controller.state.lastFailure {
                    Section("변경 확인 필요") {
                        Text(failure).font(.caption)
                        ForEach(controller.state.failed) { command in
                            switch command.action {
                            case let .addTask(_, title, _): Text("추가 대기였던 작업: \(title)").font(.caption)
                            case .setStatus: Text("작업 상태 변경을 다시 확인해 주세요.").font(.caption2)
                            case .setSaved: Text("작업 저장 상태를 다시 확인해 주세요.").font(.caption2)
                            case let .recordFocus(record):
                                Text("미전송 이전 집중 기록 · \(record.focusedSeconds / 60)분 · \(record.endedAt.formatted(date: .abbreviated, time: .shortened))").font(.caption2)
                            }
                        }
                        Button("확인했어요") { controller.dismissFailure() }
                    }
                }

                Section("빠른 추가") {
                    TextField("할 일 말하기", text: $title).onSubmit(addTask)
                    Button("오늘 할 일 추가", systemImage: "plus", action: addTask)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.state.snapshot?.dayKey != DayKey.today)
                }

                Section("할 일") {
                    ForEach(tasks.filter { $0.status != "done" }) { task in taskRow(task) }
                    if tasks.allSatisfy({ $0.status == "done" }), controller.state.snapshot != nil {
                        Text("남은 할 일이 없어요").foregroundStyle(.secondary)
                    }
                    if controller.state.snapshot?.hasMoreTasks == true {
                        Text("목록은 최대 100개까지 표시해요. 전체 작업은 iPhone에서 확인해 주세요.").font(.caption2)
                    }
                }
                if !tasks.filter({ $0.status == "done" }).isEmpty {
                    Section("완료") {
                        ForEach(tasks.filter { $0.status == "done" }.prefix(20)) { task in taskRow(task) }
                    }
                }
                if controller.state.snapshot?.dayKey == DayKey.today,
                   let events = controller.state.snapshot?.events, !events.isEmpty {
                    Section("일정") { ForEach(events) { Text($0.title).font(.caption) } }
                }
            }
            .navigationTitle("오늘")
            .refreshable { controller.refresh() }
            .alert(item: $pendingCompletion) { task in
                Alert(title: Text("알림이 남아 있어요"),
                    message: Text("완료하면 iPhone에 반영된 뒤 알림이 정리됩니다."),
                    primaryButton: .default(Text("완료")) {
                        controller.setStatus(task, status: "done", confirmedReminderAt: task.reminderAt)
                    }, secondaryButton: .cancel(Text("취소")))
            }
        }
        .task {
            controller.start()
            await LegacyFocusNotifications.clear()
        }
        .alert(item: $pendingBookmark) { task in
            let removed = task.bookmark?.state == .removed
            return Alert(title: Text(removed ? "새 원본으로 저장할까요?" : "저장 해제할까요?"),
                  message: Text(removed ? "삭제된 원본 대신 이 카드로 새 원본을 만들어요. 다른 카드는 바뀌지 않아요."
                                : "연결된 모든 카드에서 저장 표시가 사라져요. 날짜별 작업은 그대로 남아요."),
                  primaryButton: .default(Text(removed ? "새로 저장" : "저장 해제")) { controller.setSaved(task) },
                  secondaryButton: .cancel(Text("취소")))
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { controller.refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in controller.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in controller.refresh() }
    }

    private func taskRow(_ task: WatchCompanionTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(task.title).font(.body).lineLimit(3).strikethrough(task.status == "done")
            Button(task.status == "todo" ? "시작" : task.status == "doing" ? "완료" : "다시 시작") {
                let status = task.status == "doing" ? "done" : "doing"
                if status == "done", let reminder = task.reminderAt, reminder > Date() {
                    pendingCompletion = task
                } else { controller.setStatus(task, status: status) }
            }
            .buttonStyle(.bordered)
            if controller.state.snapshot?.supportsBookmarks == true, let bookmark = task.bookmark {
                let waiting = controller.state.awaitingBookmark(for: task.id)
                Button {
                    if bookmark.isSaved || bookmark.state == .removed { pendingBookmark = task } else { controller.setSaved(task) }
                } label: {
                    Label(waiting ? "전송 대기" : bookmark.isSaved ? "저장됨" :
                          bookmark.state == .removed || bookmark.state == .pending ? bookmark.accessibilityValue : "작업 저장",
                          systemImage: waiting ? "clock" : bookmark.isSaved ? "bookmark.fill" : "bookmark")
                        .font(.caption)
                }
                .disabled(waiting || bookmark.state == .pending)
                .accessibilityValue(waiting ? "전송 대기" : bookmark.accessibilityValue)
            }
        }
        .padding(.vertical, 4)
    }

    private func addTask() { if controller.addTask(title) { title = "" } }
}
#endif
