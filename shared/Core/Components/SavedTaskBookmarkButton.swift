#if os(iOS) || os(macOS)
import SwiftData
import SwiftUI

/// The board owns one value cache, one confirmation and one feedback surface.
/// Lazy rows retain only logical IDs and strings, never a detached model.
@MainActor @Observable
public final class SavedTaskBoardActions {
    fileprivate struct Request {
        let taskID: UUID
        let title: String
        let expected: SavedTaskBookmark
        var desired: Bool { !expected.isSaved }
    }

    fileprivate struct Notice: Identifiable {
        let id = UUID()
        let sourceID: UUID
        let version: Date?
        let listed: Bool
        let message: String
    }

    fileprivate enum Prompt {
        case unlist(Request), replace(Request), retry(Request, String), alias(UUID, Date?, String), error(String)
    }

    fileprivate struct Sheet: Identifiable {
        enum Operation { case classify(UUID), edit(UUID), link(UUID, String) }
        let id = UUID()
        let operation: Operation
    }

    private var bookmarks: [UUID: SavedTaskBookmark] = [:]
    fileprivate var busy: Set<UUID> = []
    @ObservationIgnored private var lastChange: (taskID: UUID, sourceID: UUID, at: ContinuousClock.Instant)?
    fileprivate var prompt: Prompt?
    fileprivate var sheet: Sheet?
    fileprivate var notice: Notice?
    #if DEBUG
    private var simulatedFailure = false
    #endif
    fileprivate static let explainedKey = "planbase.savedTasks.didExplainUnlist.v1"

    public init() {}

    public func bookmark(for id: UUID) -> SavedTaskBookmark {
        bookmarks[id] ?? SavedTaskBookmark(.pending)
    }

    fileprivate func refresh(_ tasks: [Task], in context: ModelContext) throws {
        let valid = tasks.filter { $0.modelContext != nil && !$0.isDeleted }
        let next = try SavedTaskLibraryService.bookmarks(for: valid, in: context)
        if bookmarks != next { bookmarks = next }
    }

    public func saveAfterEditing(taskID: UUID, title: String, in context: ModelContext) {
        execute(.init(taskID: taskID, title: title, expected: .init(.unsaved)), in: context)
    }

    fileprivate func tap(_ id: UUID, title: String, expected state: SavedTaskBookmark, in context: ModelContext) {
        // The action always carries the state that was actually displayed. The
        // second tap of a double-click may arrive after SwiftUI has re-rendered.
        guard state == bookmark(for: id) else { return }
        if let lastChange, lastChange.taskID == id || lastChange.sourceID == state.sourceID,
           lastChange.at.duration(to: .now) < .milliseconds(320) { return }
        let request = Request(taskID: id, title: title, expected: state)
        switch state.state {
        case .pending:
            do {
                bookmarks[id] = try SavedTaskLibraryService.bookmark(taskID: id, in: context)
                if bookmarks[id]?.state == .pending { prompt = .error(SavedTaskLibraryService.Failure.pending.localizedDescription) }
            } catch { prompt = .error(SavedTaskLibraryService.message(for: error)) }
        case .saved where !UserDefaults.standard.bool(forKey: Self.explainedKey):
            prompt = .unlist(request)
        case .removed: prompt = .replace(request)
        default: execute(request, in: context)
        }
    }

    fileprivate func execute(_ request: Request, in context: ModelContext) {
        let key = request.expected.sourceID ?? request.taskID
        guard busy.insert(key).inserted else { return }
        defer { busy.remove(key) }
        do {
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if !simulatedFailure, arguments.contains("--ui-testing"),
               arguments.contains("--ui-testing-library-save-failure-once") {
                simulatedFailure = true
                throw CocoaError(.fileWriteUnknown)
            }
            #endif
            let source = try SavedTaskLibraryService.setSaved(taskID: request.taskID, desired: request.desired,
                expected: request.expected, replacingDeleted: request.expected.state == .removed, in: context)
            let state = SavedTaskBookmark(request.desired ? .saved : .hidden, sourceID: source.id,
                                          version: source.listingUpdatedAt, itemID: source.savedItemId)
            for id in bookmarks.keys where bookmarks[id]?.sourceID == source.id { bookmarks[id] = state }
            bookmarks[request.taskID] = state
            lastChange = (request.taskID, source.id, .now)
            if !request.desired { UserDefaults.standard.set(true, forKey: Self.explainedKey) }
            notice = Notice(sourceID: source.id, version: state.version, listed: request.desired,
                            message: request.desired ? "작업을 저장했어요" : "저장을 해제했어요. 날짜별 작업은 유지돼요.")
        } catch SavedTaskShortcutRules.Failure.duplicateAlias(let alias) {
            if let id = request.expected.sourceID { prompt = .alias(id, request.expected.version, alias) }
            else { prompt = .error(SavedTaskShortcutRules.Failure.duplicateAlias(alias).localizedDescription) }
        } catch SavedTaskLibraryService.Failure.changed {
            let current = try? SavedTaskLibraryService.bookmark(taskID: request.taskID, in: context)
            bookmarks[request.taskID] = current
            if request.expected.state == .unsaved, let current, current.state == .removed {
                // A dirty detail first commits its draft. Only then can the user
                // confirm making a replacement from the newly saved content.
                prompt = .replace(.init(taskID: request.taskID, title: request.title, expected: current))
            } else {
                prompt = .error(SavedTaskLibraryService.Failure.changed.localizedDescription)
            }
        } catch {
            prompt = .retry(request, SavedTaskLibraryService.message(for: error, fallback: "잠시 후 다시 시도해 주세요."))
        }
    }

    fileprivate func restore(_ id: UUID, version: Date?, clearAlias: String? = nil, in context: ModelContext) {
        do {
            try SavedTaskLibraryService.setListed(id: id, desired: true, expectedVersion: version,
                                                   clearingConflictingAlias: clearAlias, in: context)
            lastChange = nil
            notice = nil
        } catch SavedTaskShortcutRules.Failure.duplicateAlias(let alias) {
            prompt = .alias(id, version, alias)
        } catch { prompt = .error(SavedTaskLibraryService.message(for: error)) }
    }
}

public struct SavedTaskBookmarkButton: View {
    @Environment(SavedTaskBoardActions.self) private var actions
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    private let id: UUID
    private let title: String
    private let expanded: Bool
    private let beforeSaving: () -> Bool

    public init(taskID: UUID, title: String, expanded: Bool = false, beforeSaving: @escaping () -> Bool = { true }) {
        id = taskID
        self.title = title
        self.expanded = expanded
        self.beforeSaving = beforeSaving
    }

    public var body: some View {
        let state = actions.bookmark(for: id)
        let busy = actions.busy.contains(state.sourceID ?? id)
        let text = state.isSaved ? "저장됨" : state.state == .pending || state.state == .removed
            ? state.accessibilityValue : "작업 저장"
        let symbol = state.isSaved ? "bookmark.fill" : state.state == .pending ? "arrow.clockwise" :
            state.state == .removed ? "bookmark.slash" : "bookmark"
        let wide = expanded || typeSize.isAccessibilitySize
        Button {
            if beforeSaving() { actions.tap(id, title: title, expected: state, in: context) }
        } label: {
            HStack(spacing: 7) {
                if busy { ProgressView().controlSize(.small) }
                else { Image(systemName: symbol).font(.body.weight(.semibold)) }
                if wide { Text(text).font(.subheadline.weight(.semibold)) }
            }
            .foregroundStyle(state.isSaved ? AppTheme.accent : AppTheme.secondaryText)
            .frame(minWidth: 44, maxWidth: wide ? .infinity : 44, minHeight: 44)
            .background(state.isSaved ? AppTheme.accent.opacity(0.14) : AppTheme.input.opacity(0.62),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                if state.isSaved { RoundedRectangle(cornerRadius: 11).stroke(AppTheme.accent.opacity(0.42)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .help(state.isSaved ? "저장 해제 · 날짜별 작업은 유지돼요" : text)
        .accessibilityIdentifier("\(title) 저장")
        .accessibilityLabel("\(title) 저장")
        .accessibilityValue(state.accessibilityValue)
        .accessibilityAddTraits(state.isSaved ? .isSelected : [])
        .accessibilityHint(state.isSaved ? "같은 원본을 쓰는 모든 카드에서 저장을 해제합니다" :
                                state.state == .pending ? "저장 상태를 다시 확인합니다" : "저장한 작업에서 다시 사용할 수 있습니다")
    }
}

public struct SavedTaskManagementActions: View {
    @Environment(SavedTaskBoardActions.self) private var actions
    private let taskID: UUID
    private let title: String

    public init(taskID: UUID, title: String) { self.taskID = taskID; self.title = title }

    public var body: some View {
        let bookmark = actions.bookmark(for: taskID)
        if let id = bookmark.sourceID, bookmark.state == .saved || bookmark.state == .hidden {
            Button("분류 변경", systemImage: "folder") { actions.sheet = .init(operation: .classify(id)) }
            if bookmark.isSaved {
                Button("저장한 원본 편집", systemImage: "square.and.pencil") { actions.sheet = .init(operation: .edit(id)) }
            }
        } else if bookmark.state == .unsaved {
            Button("기존 원본에 연결", systemImage: "link") { actions.sheet = .init(operation: .link(taskID, title)) }
        }
    }
}

public extension View {
    func savedTaskBookmarks(for tasks: [Task], dayKey: String, actions: SavedTaskBoardActions) -> some View {
        modifier(SavedTaskBoardModifier(tasks: tasks, dayKey: dayKey, actions: actions))
    }
}

private struct SavedTaskBoardModifier: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    let tasks: [Task]
    let dayKey: String
    @Bindable var actions: SavedTaskBoardActions

    func body(content: Content) -> some View {
        let key = dayKey + tasks.compactMap { row in
            guard row.modelContext != nil, !row.isDeleted else { return nil as String? }
            return row.id.uuidString + (row.savedTaskId?.uuidString ?? "")
        }.joined()
        content
            .environment(actions)
            .refreshVisibleData(key: key, domains: .templates) { try actions.refresh(tasks, in: context) }
            .overlay(alignment: .bottom) {
                if let notice = actions.notice { feedback(notice) }
            }
            .alert(promptTitle, isPresented: Binding(get: { actions.prompt != nil },
                set: { if !$0 { actions.prompt = nil } }), presenting: actions.prompt) { prompt in
                promptButtons(prompt)
                Button("닫기", role: .cancel) {}
            } message: { prompt in
                Text(message(prompt))
            }
            .sheet(item: $actions.sheet) { sheet in
                switch sheet.operation {
                case .classify(let id):
                    SavedTaskCategoryChooser(sourceIDs: [id])
                case .edit(let id):
                    SavedTaskOriginalEditor(sourceID: id)
                case let .link(taskID, title):
                    SavedTaskLinkSheet(taskID: taskID, title: title)
                }
            }
    }

    private var promptTitle: String {
        switch actions.prompt {
        case .unlist: "저장을 해제할까요?"
        case .replace: "원본이 삭제됐어요"
        case .retry: "작업을 저장하지 못했어요"
        case .alias: "이미 사용 중인 입력어예요"
        default: "저장 상태 확인"
        }
    }

    private func message(_ prompt: SavedTaskBoardActions.Prompt) -> String {
        switch prompt {
        case .unlist: "연결된 모든 카드에서 저장 표시가 사라져요. 날짜별 작업과 기록은 남고, 관리에서 다시 등록할 수 있어요."
        case .replace: "이 카드의 현재 내용으로 새 원본을 만들 수 있어요. 다른 카드의 연결은 바뀌지 않아요."
        case let .retry(request, reason): "‘\(request.title)’ 작업은 그대로 남아 있어요. \(reason)"
        case .alias(_, _, let alias): SavedTaskShortcutRules.restoreConflictMessage(alias)
        case .error(let reason): reason
        }
    }

    @ViewBuilder private func promptButtons(_ prompt: SavedTaskBoardActions.Prompt) -> some View {
        switch prompt {
        case .unlist(let request):
            Button("저장 해제") { actions.execute(request, in: context) }
        case .replace(let request):
            Button("새로 저장") { actions.execute(request, in: context) }
        case .retry(let request, _):
            Button("다시 시도") { actions.execute(request, in: context) }
        case .alias(let id, let version, let alias):
            Button("입력어 없이 등록") { actions.restore(id, version: version, clearAlias: alias, in: context) }
        case .error: EmptyView()
        }
    }

    private func feedback(_ notice: SavedTaskBoardActions.Notice) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: notice.listed ? "bookmark.fill" : "bookmark.slash")
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityHidden(true)
                Text(notice.message).font(.callout).foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Button {
                    actions.notice = nil
                    if notice.listed { actions.sheet = .init(operation: .classify(notice.sourceID)) }
                    else { actions.restore(notice.sourceID, version: notice.version, in: context) }
                } label: {
                    Text(notice.listed ? "분류하기" : "실행 취소")
                        .font(.callout.bold()).foregroundStyle(AppTheme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("bookmark-notice-action")
                if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button { actions.notice = nil } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("안내 닫기")
            }
            .layoutPriority(1)
        }
        .buttonStyle(.plain)
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
        .frame(maxWidth: 540)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(AppTheme.border) }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .padding(.horizontal, 16).padding(.bottom, 78)
        .task(id: notice.id) {
            guard !voiceOver else { return }
            try? await Swift.Task.sleep(for: .seconds(6))
            if !Swift.Task.isCancelled, actions.notice?.id == notice.id { actions.notice = nil }
        }
    }
}

private struct SavedTaskOriginalEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let sourceID: UUID
    @State private var entry: SavedTaskEntry?
    @State private var error: String?

    var body: some View {
        Group {
            if let entry { SavedTaskEditorSheet(entry: entry) }
            else if let error {
                VStack {
                    ContentUnavailableView(error, systemImage: "bookmark.slash")
                    Button("닫기") { dismiss() }
                }.padding()
            }
            else { ProgressView() }
        }.task {
            do {
                let (template, item) = try SavedTaskLibraryService.resolve(sourceID, in: context)
                entry = SavedTaskLibraryService.entries(templates: [template], items: [item],
                    categories: try SavedTaskCategoryService.load(in: context)).first
                if entry == nil { error = "저장한 작업을 찾을 수 없어요" }
            } catch { self.error = SavedTaskLibraryService.message(for: error) }
        }
    }
}

private struct SavedTaskLinkSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let taskID: UUID
    let title: String
    @State private var entries: [SavedTaskEntry] = []
    @State private var query = ""
    @State private var error: String?
    @State private var selected: SavedTaskEntry?
    private var results: [SavedTaskEntry] {
        SavedTaskLibraryService.matching(entries, query: query, favoritesOnly: false, category: .all)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("‘\(title)’에 연결할 원본") {
                    ForEach(results) { entry in
                        Button { selected = entry } label: {
                            VStack(alignment: .leading) {
                                Text(entry.draft.title).foregroundStyle(AppTheme.primaryText)
                                Text(entry.categoryLabel).font(.caption).foregroundStyle(AppTheme.secondaryText)
                            }
                        }
                        .accessibilityIdentifier("saved-link-\(entry.draft.title)")
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .searchable(text: $query, prompt: "제목 또는 분류")
            .navigationTitle("기존 원본에 연결")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
            .overlay {
                if entries.isEmpty && error == nil { ContentUnavailableView("저장한 작업이 없어요", systemImage: "bookmark") }
            }
            .refreshVisibleData(key: "saved-task-link", domains: .templates) {
                entries = try SavedTaskLibraryService.load(in: context)
            }
            .alert("이 원본에 연결할까요?", isPresented: Binding(
                get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected) { entry in
                Button("연결") {
                    do {
                        try SavedTaskLibraryService.link(taskID: taskID, to: entry.id, expected: entry, in: context)
                        dismiss()
                    } catch { self.error = SavedTaskLibraryService.message(for: error) }
                }
                Button("취소", role: .cancel) {}
            } message: { entry in
                Text("\(entry.categoryLabel) · \(entry.draft.title)\n날짜별 작업 내용은 바뀌지 않아요.")
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        #endif
    }
}
#endif
