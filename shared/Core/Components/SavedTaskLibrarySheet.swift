#if os(iOS) || os(macOS)
import SwiftData
import SwiftUI

@available(watchOS 11, *)
private struct SavedTaskEditRequest: Identifiable {
    let id = UUID()
    var entry: SavedTaskEntry?
    var suggestedCategory: UUID?
}

private struct CategoryAssignment: Identifiable {
    let id = UUID()
    let sourceIDs: Set<UUID>
}

private struct AddedTaskKey: Hashable {
    let day: String
    let sourceID: UUID
}

private struct CompletionRequest: Equatable {
    var itemIDsBySource: [UUID: UUID] = [:]
    var revision = 0
}

@available(watchOS 11, *)
public struct SavedTaskLibrarySheet: View {
    private let selectedDate: Date
    private let onAdded: (String) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var allEntries: [SavedTaskEntry] = []
    @State private var completionRequest = CompletionRequest()
    @State private var completions: [UUID: SavedTaskCompletionSummary]?
    @State private var completionLoadFailed = false
    @FocusState private var isSearchFocused: Bool
    @State private var query = ""
    @State private var favoritesOnly = false
    @State private var editor: SavedTaskEditRequest?
    @State private var pendingDelete: SavedTaskEntry?
    @State private var added: Set<AddedTaskKey> = []
    @State private var categories: [SavedTaskCategoryInfo] = []
    @State private var filter: SavedTaskCategoryFilter = .all
    @State private var managing = false
    @State private var hidden = false
    @State private var selecting = false
    @State private var selectedIDs = Set<UUID>()
    @State private var assignment: CategoryAssignment?
    @State private var conflict: SavedTaskEntry?
    @State private var scrollID: UUID?
    @State private var notice: String?
    @State private var failure: String?
    @State private var loadFailure: String?
    #if DEBUG
    @State private var didSimulateLoadFailure = false
    #endif

    public init(selectedDate: Date, onAdded: @escaping (String) -> Void) {
        self.selectedDate = selectedDate
        self.onAdded = onAdded
    }

    private var dayKey: String { DayKey.key(for: selectedDate) }
    private var libraryTitle: String { hidden ? "저장 해제한 작업" : "저장한 작업" }

    private var entries: [SavedTaskEntry] {
        SavedTaskLibraryService.matching(allEntries, query: query, favoritesOnly: favoritesOnly,
                                         category: filter, hidden: hidden)
    }

    public var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let wide = geometry.size.width >= 650 && !dynamicTypeSize.isAccessibilitySize
                HStack(spacing: 0) {
                    if wide {
                        filters(sidebar: true)
                        Divider()
                    }
                    VStack(spacing: 0) {
                        dateHeader
                        Divider()
                        results(wide: wide)
                    }
                }
            }
            .background(AppTheme.background)
            .navigationTitle(libraryTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .refreshVisibleData(key: "saved-library", domains: .templates, refresh: reload)
            .refreshVisibleData(key: "saved-library-completions", domains: .tasks) {
                completionRequest.revision &+= 1
            }
            .task(id: completionRequest) { await loadCompletions() }
            .onChange(of: dayKey) { _, _ in notice = nil }
            .onChange(of: hidden) { _, _ in
                selecting = false
                selectedIDs.removeAll()
                filter = .all
                favoritesOnly = false
                query = ""
                notice = nil
            }
            .toolbar { libraryToolbar }
            .sheet(item: $editor, onDismiss: reload) { request in
                SavedTaskEditorSheet(entry: request.entry, categoryID: request.suggestedCategory)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
            }
            .sheet(isPresented: $managing, onDismiss: reload) {
                SavedTaskCategoryManager()
            }
            .sheet(item: $assignment, onDismiss: {
                selecting = false
                selectedIDs.removeAll()
                reload()
            }) { assignment in
                SavedTaskCategoryChooser(sourceIDs: assignment.sourceIDs)
            }
            .alert("이미 사용 중인 입력어예요", isPresented: Binding(
                get: { conflict != nil }, set: { if !$0 { conflict = nil } }), presenting: conflict) { entry in
                Button("입력어 없이 등록") { restore(entry, clearingAlias: true) }
                Button("취소", role: .cancel) {}
            } message: { entry in
                Text(SavedTaskShortcutRules.restoreConflictMessage(entry.quickEntryAlias))
            }
            .alert(
                "저장한 작업을 삭제할까요?",
                isPresented: Binding(
                    get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
                ), presenting: pendingDelete
            ) { entry in
                Button("취소", role: .cancel) {}
                Button("삭제", role: .destructive) {
                    perform { try SavedTaskLibraryService.delete(id: entry.id, expected: entry, in: context) }
                    pendingDelete = nil
                }
            } message: { entry in
                Text(entry.isShared
                     ? "‘\(entry.draft.title)’의 저장 연결을 영구 삭제해요. 작업 묶음과 날짜별 작업은 남아요."
                     : "‘\(entry.draft.title)’ 원본과 입력어를 삭제해요. 날짜별 작업과 기록은 그대로 남아요.")
            }
            .alert(
                "처리하지 못했어요",
                isPresented: Binding(
                    get: { failure != nil }, set: { if !$0 { failure = nil } }
                )
            ) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(failure ?? "다시 시도해 주세요.")
            }
        }
        .tint(AppTheme.accent)
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 820, minHeight: 480, idealHeight: 680)
        #else
        .presentationSizing(.page)
        .presentationDetents([.large])
        #endif
    }

    @ToolbarContentBuilder private var libraryToolbar: some ToolbarContent {
        #if os(iOS)
        // The default inline title truncates between four controls on small phones.
        ToolbarItem(placement: .principal) {
            Text(libraryTitle)
                .font(.headline)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .accessibilityAddTraits(.isHeader)
        }
        #endif
        ToolbarItemGroup(placement: .cancellationAction) {
            Button {
                if hidden { hidden = false } else { dismiss() }
            } label: {
                #if os(iOS)
                Label(hidden ? "돌아가기" : "닫기", systemImage: hidden ? "chevron.left" : "xmark")
                    .labelStyle(.iconOnly)
                #else
                Text(hidden ? "돌아가기" : "닫기")
                #endif
            }
            FeatureHelpButton(.savedTasks)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if selecting {
                Button("취소") { selecting = false; selectedIDs.removeAll() }
            } else {
                Menu {
                    Button("여러 작업 분류", systemImage: "checkmark.circle") { selecting = true }
                        .disabled(entries.isEmpty)
                    Button("분류 관리", systemImage: "folder") { managing = true }
                    Button(hidden ? "저장한 작업" : "저장 해제한 작업", systemImage: hidden ? "bookmark" : "bookmark.slash") {
                        hidden.toggle()
                    }
                } label: {
                    Label("관리", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("saved-task-manage")
                if !hidden {
                    Button {
                        editor = SavedTaskEditRequest(suggestedCategory: filter.categoryID)
                    } label: {
                        Label("새로 저장", systemImage: "plus")
                    }
                    .accessibilityIdentifier("saved-task-create")
                }
            }
        }
    }

    private var dateHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            if selecting {
                Button("선택한 작업 \(selectedIDs.count)개 분류 변경", systemImage: "folder") {
                    assignment = CategoryAssignment(sourceIDs: selectedIDs)
                }
                .buttonStyle(PlanBaseButtonStyle(.primary))
                .disabled(selectedIDs.isEmpty)
                .accessibilityIdentifier("saved-task-bulk-classify")
            } else if hidden {
                Label("다시 등록하면 연결된 카드에도 저장 표시가 돌아와요.", systemImage: "bookmark.slash")
                    .font(.subheadline)
            } else {
                LibraryTargetDateLabel(selectedDate: selectedDate)
                    .accessibilityIdentifier("saved-task-target-date")
            }
            if let notice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.subheadline).foregroundStyle(AppTheme.accent)
                    .lineLimit(2)
                    .accessibilityIdentifier("saved-task-notice")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(AppTheme.panel)
    }

    private func filters(sidebar: Bool) -> some View {
        LibraryCategoryFilters(categories: categories, sidebar: sidebar, selection: $filter,
                                favoritesOnly: $favoritesOnly, onManage: { managing = true })
    }

    private func results(wide: Bool) -> some View {
        ScrollView {
                if let loadFailure {
                    VStack(spacing: 16) {
                        Label {
                            Text("저장한 작업을 불러오지 못했어요")
                                .foregroundStyle(AppTheme.primaryText)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .accessibilityHidden(true)
                        }
                        .font(.title3.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.center)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue("오류")
                        .accessibilityIdentifier("saved-task-load-error")

                        Text(loadFailure)
                            .font(.body)
                            .foregroundStyle(AppTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.center)

                        Button("다시 시도") { reload() }
                            .buttonStyle(PlanBaseButtonStyle(.primary))
                            .accessibilityIdentifier("saved-task-load-retry")
                    }
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                    .padding(24)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.secondaryText)
                            TextField("제목·입력어·메모·분류 검색", text: $query,
                                      prompt: Text("제목·입력어·메모·분류 검색").foregroundStyle(AppTheme.secondaryText))
                                .textFieldStyle(.plain)
                                .focused($isSearchFocused)
                                .accessibilityIdentifier("saved-task-search")
                            if !query.isEmpty {
                                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.plain).accessibilityLabel("검색어 지우기")
                            }
                        }
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 12))
                        if !wide { filters(sidebar: false) }
                        if completionLoadFailed {
                            Label("완료 기록을 불러오지 못했어요", systemImage: "exclamationmark.triangle")
                                .font(.subheadline)
                            Button("다시 시도") { completionRequest.revision &+= 1 }
                                .buttonStyle(PlanBaseButtonStyle(.secondary))
                        }
                        let results = entries
                        if results.isEmpty { emptyResults }
                        LazyVStack(spacing: 12) {
                            ForEach(results) { entry in row(entry).id(entry.id) }
                        }
                        .scrollTargetLayout()
                    }
                    .padding(16)
                }
        }
        .scrollPosition(id: $scrollID)
        .accessibilityIdentifier("saved-task-list")
    }

    private var emptyResults: some View {
        VStack(spacing: 14) {
            let empty = !allEntries.contains { $0.isHidden == hidden }
            Image(systemName: hidden ? "bookmark.slash" : "bookmark").font(.largeTitle)
            Text(empty ? (hidden ? "저장 해제한 작업이 없어요" : "자주 쓰는 일을 저장해 보세요") : "해당하는 작업이 없어요")
                .font(.headline)
            if !hidden && empty {
                Text("카드의 책갈피를 누르거나 ‘새로 저장’으로 직접 만들 수 있어요.").font(.subheadline)
            } else if filter != .all || favoritesOnly {
                Button("전체에서 검색") { filter = .all; favoritesOnly = false }
                    .buttonStyle(PlanBaseButtonStyle(.secondary))
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(AppTheme.secondaryText)
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }

    private func row(_ entry: SavedTaskEntry) -> some View {
        let addedHere = added.contains(AddedTaskKey(day: dayKey, sourceID: entry.id))
        return VStack(alignment: .leading, spacing: 10) {
            if dynamicTypeSize.isAccessibilitySize {
                HStack {
                    leadingControl(entry)
                    Spacer()
                    if !selecting { menu(entry, addedHere: addedHere) }
                }
                summary(entry)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    leadingControl(entry)
                    summary(entry)
                    if !selecting { menu(entry, addedHere: addedHere) }
                }
            }
            if entry.draft.estimatedMinutes != nil || completions != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { metrics(entry) }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 6) { metrics(entry) }
                }
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
            }
            if !entry.draft.tags.isEmpty {
                Text(entry.draft.tags.map { "#" + $0 }.joined(separator: "  "))
                    .font(.caption).lineLimit(2).foregroundStyle(AppTheme.secondaryText)
            }
            if !entry.draft.checklistTitles.isEmpty {
                Label("체크리스트 \(entry.draft.checklistTitles.count)개", systemImage: "checklist")
                    .font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                Text(entry.draft.checklistTitles.prefix(3).joined(separator: " · "))
                    .font(.caption).foregroundStyle(AppTheme.secondaryText).lineLimit(2)
            }
            if !selecting {
                if hidden {
                    Button("다시 등록", systemImage: "bookmark") { restore(entry) }
                        .buttonStyle(PlanBaseButtonStyle(.secondary))
                        .accessibilityLabel("\(entry.draft.title) 다시 등록")
                } else {
                    Button { add(entry) } label: {
                        Label(addedHere ? "추가됨" : "이 날짜에 추가", systemImage: addedHere ? "checkmark" : "plus")
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(PlanBaseButtonStyle())
                    .disabled(addedHere)
                    .accessibilityLabel("\(entry.draft.title) \(addedHere ? "추가됨" : "추가")")
                }
            }
        }
        .padding(14)
        .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(AppTheme.border, lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("saved-task-row-\(entry.id)")
    }

    @ViewBuilder private func metrics(_ entry: SavedTaskEntry) -> some View {
        if let minutes = entry.draft.estimatedMinutes {
            Label("예상 \(EstimatedTimeFormatter.short(minutes))", systemImage: "clock")
        }
        if let completions {
            let summary = completions[entry.id] ?? .init()
            let day = summary.lastDayLabel(relativeTo: Date())
            let text = "완료 \(summary.count)회" + (day.map { " · 마지막 완료 \($0)" } ?? "")
            HStack(spacing: 6) {
                Image(systemName: summary.count > 0 ? "checkmark.circle.fill" : "checkmark.circle")
                    .foregroundStyle(summary.count > 0 ? AppTheme.accent : AppTheme.secondaryText)
                    .accessibilityHidden(true)
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("saved-task-completion-\(entry.id)")
            }
        }
    }

    @ViewBuilder private func leadingControl(_ entry: SavedTaskEntry) -> some View {
        if selecting {
            Button {
                if !selectedIDs.insert(entry.id).inserted { selectedIDs.remove(entry.id) }
            } label: {
                Image(systemName: selectedIDs.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title2).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(entry.draft.title) 선택")
            .accessibilityAddTraits(selectedIDs.contains(entry.id) ? .isSelected : [])
        } else if !hidden {
            favorite(entry)
        }
    }

    private func summary(_ entry: SavedTaskEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.draft.title).font(.headline).foregroundStyle(AppTheme.primaryText)
            Label(entry.categoryLabel, systemImage: "folder")
                .font(.caption.weight(.medium)).foregroundStyle(AppTheme.secondaryText)
            if let alias = entry.quickEntryAlias, !alias.isEmpty {
                Text("/\(alias)").font(.subheadline.monospaced()).foregroundStyle(AppTheme.accent)
            }
            if !entry.draft.note.isEmpty {
                Text(entry.draft.note).font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func favorite(_ entry: SavedTaskEntry) -> some View {
        Button {
            perform { try SavedTaskLibraryService.toggleFavorite(id: entry.id, in: context) }
        } label: {
            Image(systemName: entry.isFavorite ? "star.fill" : "star")
                .foregroundStyle(entry.isFavorite ? AppTheme.accent : AppTheme.secondaryText)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.draft.title) 즐겨찾기 \(entry.isFavorite ? "해제" : "추가")")
    }

    private func menu(_ entry: SavedTaskEntry, addedHere: Bool) -> some View {
        Menu {
            if !hidden {
                Button("저장 내용 편집", systemImage: "pencil") { editor = SavedTaskEditRequest(entry: entry) }
                if addedHere { Button("한 번 더 추가", systemImage: "plus") { add(entry, again: true) } }
            }
            Button("분류 변경", systemImage: "folder") { assignment = CategoryAssignment(sourceIDs: [entry.id]) }
            Divider()
            Button("저장 목록에서 삭제", systemImage: "trash", role: .destructive) { pendingDelete = entry }
        } label: {
            Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("\(entry.draft.title) 저장 메뉴")
    }

    private func restore(_ entry: SavedTaskEntry, clearingAlias: Bool = false) {
        do {
            try SavedTaskLibraryService.setListed(id: entry.id, desired: true, expectedVersion: entry.listingVersion,
                                                 clearingConflictingAlias: clearingAlias
                                                    ? SavedTaskShortcutRules.aliasKey(entry.quickEntryAlias) : nil,
                                                 in: context)
            notice = "‘\(entry.draft.title)’ 다시 등록했어요"
            reload()
        } catch SavedTaskShortcutRules.Failure.duplicateAlias { conflict = entry }
        catch { failure = SavedTaskLibraryService.message(for: error) }
    }

    private func reload() {
        do {
            #if DEBUG
            if !didSimulateLoadFailure,
                ProcessInfo.processInfo.arguments.contains("--ui-testing"),
                ProcessInfo.processInfo.arguments.contains("--ui-testing-saved-task-load-failure-once")
            {
                didSimulateLoadFailure = true
                throw CocoaError(.fileReadUnknown)
            }
            #endif
            let catalog = try SavedTaskLibraryService.loadCatalog(in: context, includeHidden: true)
            categories = catalog.categories
            if let id = filter.categoryID, !categories.contains(where: { $0.id == id && !$0.needsReview }) { filter = .all }
            allEntries = catalog.entries
            completionRequest.itemIDsBySource = Dictionary(
                allEntries.map { ($0.id, $0.draft.id) }, uniquingKeysWith: { first, _ in first })
            selectedIDs.formIntersection(allEntries.lazy.filter { $0.isHidden == hidden }.map(\.id))
            loadFailure = nil
        } catch {
            loadFailure = "잠시 후 다시 시도해 주세요."
        }
    }

    private func loadCompletions() async {
        let request = completionRequest
        guard !request.itemIDsBySource.isEmpty else {
            completions = nil
            completionLoadFailed = false
            return
        }
        do {
            let summaries = try await SavedTaskCompletionService.summaries(
                itemIDsBySource: request.itemIDsBySource, in: context.container)
            guard !Swift.Task.isCancelled, request == completionRequest else { return }
            completions = summaries
            completionLoadFailed = false
        } catch {
            guard !Swift.Task.isCancelled, request == completionRequest else { return }
            completions = nil
            completionLoadFailed = true
        }
    }

    private func add(_ entry: SavedTaskEntry, again: Bool = false) {
        let key = AddedTaskKey(day: dayKey, sourceID: entry.id)
        guard again || !added.contains(key) else { return }
        perform {
            isSearchFocused = false
            let task = try SavedTaskLibraryService.add(id: entry.id, on: selectedDate, expectedItemID: entry.draft.id, in: context)
            added.insert(key)
            let message = "‘\(task.title)’ 추가했어요"
            notice = message
            onAdded(message)
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { failure = SavedTaskLibraryService.message(for: error) }
    }
}
#endif
