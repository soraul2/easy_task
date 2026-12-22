#if os(iOS) || os(macOS)
import SwiftData
import SwiftUI

/// A shared library for the board and calendar: choosing a saved routine always comes first.
@available(watchOS 11, *)
public struct TemplateLibraryView: View {
    private let selectedDate: Date?
    private let boardTasks: [Task]
    private let onApplied: (String) -> Void
    private let onChooseDates: ((TaskTemplate, [TemplateTaskDraft]) -> Void)?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(filter: #Predicate<TaskTemplate> { $0.supersededAt == nil }) private var templateRows: [TaskTemplate]
    private var templates: [TaskTemplate] {
        SavedTaskMetadata.representatives(templateRows).filter { !$0.isLibraryOnly }
    }
    @Query(filter: #Predicate<TaskTemplateItem> { $0.supersededAt == nil }) private var items: [TaskTemplateItem]
    @State private var searchText = ""
    #if os(iOS)
    @FocusState private var searchFocused: Bool
    #endif
    @State private var categoryFilter: SavedTaskCategoryFilter = .all
    @State private var categories: [SavedTaskCategoryInfo] = []
    @State private var favoritesOnly = false
    @State private var managingCategories = false
    @State private var selecting = false
    @State private var selected: [UUID: TemplateCategoryTarget] = [:]
    @State private var assignment: TemplateCategoryAssignment?
    @State private var path: [UUID] = []
    @State private var editor: TemplateEditorRequest?
    @State private var notice: String?
    @State private var failure: String?
    @State private var pendingDelete: TemplateContentSnapshot?
    @State private var pendingApply: RoutineApplyRequest?
    @State private var adjustedRequest: RoutineApplyRequest?

    public init(selectedDate: Date, currentBoardTasks: [Task], onApplied: @escaping (String) -> Void) {
        self.selectedDate = selectedDate
        boardTasks = currentBoardTasks
        self.onApplied = onApplied
        onChooseDates = nil
    }

    public init(onChooseDates: @escaping (TaskTemplate, [TemplateTaskDraft]) -> Void) {
        selectedDate = nil
        boardTasks = []
        onApplied = { _ in }
        self.onChooseDates = onChooseDates
    }

    private var sourceTasks: [Task] {
        guard let selectedDate else { return [] }
        let selectedDayKey = DayKey.key(for: selectedDate)
        return boardTasks.filter {
            $0.supersededAt == nil && $0.archivedAt == nil && $0.plannedDayKey == selectedDayKey
        }.sorted { $0.order < $1.order }
    }

    public var body: some View {
        let sources = sourceTasks
        let routines = templates
        NavigationStack(path: $path) {
            GeometryReader { geometry in
                let wide = geometry.size.width >= 650 && !dynamicTypeSize.isAccessibilitySize
                HStack(spacing: 0) {
                    if wide {
                        filters(sidebar: true)
                        Divider()
                    }
                    libraryList(routines, sources: sources, wide: wide)
                }
            }
            .background(AppTheme.background)
            .safeAreaInset(edge: .bottom) {
                if selecting {
                    Button("선택한 작업 묶음 \(selected.count)개 분류 변경", systemImage: "folder") {
                        assignment = TemplateCategoryAssignment(targets: Array(selected.values))
                    }
                    .buttonStyle(PlanBaseButtonStyle(.primary))
                    .disabled(selected.isEmpty)
                    .accessibilityIdentifier("template-bulk-classify")
                    .padding().frame(maxWidth: .infinity).background(AppTheme.panel)
                }
            }
            .navigationTitle("작업 묶음")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .planBaseKeyboardActions(isPresented: searchFocused) {
                Button("키보드 닫기") { searchFocused = false }
                    .accessibilityIdentifier("template-editor-keyboard-dismiss")
            }
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                    FeatureHelpButton(selectedDate == nil ? .calendarTemplates : .boardTemplates)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if selecting {
                        Button("취소", action: endSelection)
                    } else {
                        Menu {
                            Button("여러 작업 묶음 분류", systemImage: "checkmark.circle") {
                                notice = nil
                                selecting = true
                            }
                            .disabled(routines.isEmpty)
                            Button("분류 관리", systemImage: "folder") { managingCategories = true }
                        } label: { Label("관리", systemImage: "ellipsis.circle") }
                        .accessibilityIdentifier("template-manage")
                        Menu {
                            Button("직접 만들기", action: createEmpty)
                            if !sources.isEmpty { Button("현재 보드에서 만들기", action: createFromBoard) }
                        } label: { Label("만들기", systemImage: "plus") }
                        .accessibilityIdentifier("template-create-menu")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let template = routines.first(where: { $0.id == id }) {
                    detail(template)
                } else {
                    ContentUnavailableView("작업 묶음을 찾을 수 없어요", systemImage: "square.on.square")
                }
            }
        }
        .foregroundStyle(AppTheme.primaryText)
        .tint(AppTheme.accent)
        .refreshVisibleData(key: "template-library", domains: .templates, refresh: loadCategories)
        .sheet(isPresented: $managingCategories, onDismiss: reloadCategories) {
            SavedTaskCategoryManager()
        }
        .sheet(item: $assignment, onDismiss: reloadCategories) { request in
            SavedTaskCategoryChooser(templates: request.targets) {
                endSelection()
                notice = "작업 묶음 \(request.targets.count)개의 분류를 저장했어요"
            }
        }
        .sheet(item: $editor, onDismiss: {
            if let request = adjustedRequest {
                adjustedRequest = nil
                requestApply(id: request.id, drafts: request.drafts)
            }
        }) { request in
            TemplateRoutineEditor(request: request, onSaved: { message, categoryID in
                notice = message
                searchText = ""
                favoritesOnly = false
                reloadCategories()
                let parent = categories.first { $0.id == categoryID }?.parentID
                if !categoryFilter.includes(categoryID, parentID: parent) {
                    categoryFilter = categoryID.map(SavedTaskCategoryFilter.category) ?? .unclassified
                }
            }, onAdjusted: { drafts in
                guard let original = request.original else { return }
                adjustedRequest = RoutineApplyRequest(id: original.id, name: original.name, drafts: drafts,
                    summary: TemplateApplicationSummary(totalCount: drafts.count, newCount: drafts.count))
            })
            .id(request.id)
            .environment(\.dynamicTypeSize, dynamicTypeSize)
        }
        .alert("추가할 작업을 선택하세요", isPresented: Binding(
            get: { pendingApply != nil }, set: { if !$0 { pendingApply = nil } }
        ), presenting: pendingApply) { request in
            if request.summary.newCount > 0 {
                Button("새 작업 \(request.summary.newCount)개만 추가") { apply(request, skipDuplicates: true) }
            }
            Button("전체 \(request.summary.totalCount)개 다시 추가") { apply(request, skipDuplicates: false) }
            Button("취소", role: .cancel) { pendingApply = nil }
        } message: { request in
            Text("\(selectedDate.map(DayKey.display) ?? "")에 같은 제목의 작업이 \(request.summary.duplicateCount)개 있어요. 기존 작업은 유지됩니다.")
        }
        .alert("작업 묶음을 삭제할까요?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { value in
            if value.savedItemID != nil {
                Button("저장한 작업은 유지") { delete(value, keepingSaved: true) }
                Button("저장한 원본도 삭제", role: .destructive) { delete(value, keepingSaved: false) }
            } else {
                Button("삭제", role: .destructive) { delete(value, keepingSaved: true) }
            }
            Button("취소", role: .cancel) {}
        } message: { value in
            Text("‘\(value.name)’ 작업 묶음을 삭제해도 보드에 추가한 작업은 유지됩니다." +
                 (value.savedItemID != nil ? " 보관함과 연결된 원본을 남길 수 있어요." : ""))
        }
        .alert("처리하지 못했어요", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("확인", role: .cancel) {} } message: { Text(failure ?? "") }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 820, minHeight: 540, idealHeight: 680)
        #else
        .presentationSizing(.page)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.background)
        #endif
    }

    private func loadCategories() throws {
        categories = try SavedTaskCategoryService.load(in: context)
        if let id = categoryFilter.categoryID, !categories.contains(where: { $0.id == id && !$0.needsReview }) {
            categoryFilter = .all
        }
    }

    private func reloadCategories() {
        do { try loadCategories() } catch { failure = SavedTaskLibraryService.message(for: error) }
    }

    private func endSelection() {
        selected.removeAll()
        selecting = false
    }

    private func filters(sidebar: Bool) -> some View {
        LibraryCategoryFilters(categories: categories, sidebar: sidebar, selection: $categoryFilter,
                               favoritesOnly: $favoritesOnly, identifierPrefix: "template",
                               onManage: { managingCategories = true })
    }

    private func libraryList(_ routines: [TaskTemplate], sources: [Task], wide: Bool) -> some View {
        let index = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        let currentItems = SavedTaskMetadata.representatives(items)
        let visible = TemplateListRules.matching(routines, items: currentItems, query: searchText,
            favoritesOnly: favoritesOnly, category: categoryFilter, categories: index)
        let groupedItems = visible.isEmpty ? [:] : TemplateListRules.itemsByTemplate(in: currentItems)
        return List {
            Section {
                if !selecting {
                    if let selectedDate {
                        LibraryTargetDateLabel(selectedDate: selectedDate)
                            .accessibilityIdentifier("template-target-date")
                    } else {
                        Label("작업 묶음을 고른 뒤 날짜를 선택하세요", systemImage: "calendar")
                            .font(.headline)
                    }
                }
                if !routines.isEmpty {
                    TemplateSearchField(text: $searchText)
                        .accessibilityHint("묶음 이름, 입력어, 작업 제목, 분류로 검색합니다")
                        #if os(iOS)
                        .focused($searchFocused)
                        #endif
                    if !wide { filters(sidebar: false) }
                }
                if let notice {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .accessibilityIdentifier("template-library-notice")
                }
            }
            .listRowBackground(AppTheme.panel)
            if routines.isEmpty {
                Section {
                    ContentUnavailableView("첫 작업 묶음을 만들어 보세요", systemImage: "square.on.square",
                        description: Text("아침 준비나 운동처럼 자주 하는 작업을 묶어 저장하세요."))
                    Button("직접 만들기", action: createEmpty)
                        .accessibilityIdentifier("template-create-empty")
                    if !sources.isEmpty {
                        Button("현재 보드에서 만들기", action: createFromBoard)
                            .accessibilityIdentifier("template-create-from-board")
                    }
                }
            } else if visible.isEmpty {
                Section {
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView("검색 결과가 없어요", systemImage: "magnifyingglass",
                            description: Text("검색어나 선택한 분류를 바꿔 보세요."))
                    } else if favoritesOnly {
                        ContentUnavailableView("즐겨찾기한 작업 묶음이 없어요", systemImage: "star")
                    } else {
                        ContentUnavailableView("이 분류에 작업 묶음이 없어요", systemImage: "folder",
                            description: Text("새 작업 묶음을 만들거나 기존 작업 묶음의 분류를 변경하세요."))
                        if !selecting { Button("직접 만들기", action: createEmpty) }
                    }
                    Button("전체 작업 묶음 보기") {
                        searchText = ""
                        favoritesOnly = false
                        categoryFilter = .all
                    }
                }
            } else {
                Section("저장한 작업 묶음 \(visible.count)개") {
                    ForEach(visible, id: \.id) { template in
                        let category = template.categoryId.flatMap { index[$0] }
                        let label = SavedTaskCategoryInfo.label(id: template.categoryId, path: category?.path)
                        routineRow(template, items: groupedItems[template.id] ?? [], sourceTasks: sources, category: label)
                    }
                }
                .listRowBackground(AppTheme.panel)
            }
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder private func routineRow(
        _ template: TaskTemplate, items: [TaskTemplateItem], sourceTasks: [Task], category: String
    ) -> some View {
        let drafts = TemplateService.drafts(from: template, items: items)
        if selecting {
            let isSelected = selected[template.id] != nil
            Button {
                selected[template.id] = isSelected ? nil : TemplateCategoryTarget(template)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(AppTheme.accent)
                    summary(template, drafts: drafts, category: category)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44).padding(.vertical, 8).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(template.name) 선택")
            .accessibilityValue(category)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            routineActions(template, drafts: drafts, sourceTasks: sourceTasks, category: category)
        }
    }

    private func summary(_ template: TaskTemplate, drafts: [TemplateTaskDraft], category: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if template.isFavorite { Image(systemName: "star.fill").foregroundStyle(AppTheme.accent) }
                Text(template.name).font(.headline).lineLimit(2)
            }
            if let alias = template.routineAlias {
                Text("/\(alias)").font(.caption.monospaced()).foregroundStyle(AppTheme.accent)
            }
            Label("\(category) · 작업 \(drafts.count)개" + estimatedSummary(drafts), systemImage: "folder")
                .font(.caption).foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(drafts.prefix(3).map(\.title).joined(separator: " · "))
                .font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                .lineLimit(2)
            if !selecting {
                Text("작업 전체 보기")
                    .font(.caption.weight(.semibold)).foregroundStyle(AppTheme.accent)
            }
        }
    }

    private func routineActions(
        _ template: TaskTemplate, drafts: [TemplateTaskDraft], sourceTasks: [Task], category: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: template.id) {
                summary(template, drafts: drafts, category: category)
            }
            .accessibilityIdentifier("template-detail-\(template.name)")
            if let selectedDate {
                let summary = TemplateApplicationRules.summary(drafts: drafts, dates: [selectedDate], tasks: sourceTasks)
                if summary.duplicateCount > 0 {
                    Label("같은 제목의 작업 \(summary.duplicateCount)개 있음", systemImage: "checkmark.circle")
                        .font(.caption).foregroundStyle(AppTheme.secondaryText)
                }
            }
            let actionLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            actionLayout {
                Menu { managementActions(template) } label: {
                    Label("관리", systemImage: "ellipsis")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("\(template.name) 관리")
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                Button(selectedDate == nil ? "날짜 선택" : "작업 \(drafts.count)개 추가") {
                    requestApply(id: template.id)
                }
                .buttonStyle(PlanBaseButtonStyle(.primary))
                .disabled(drafts.isEmpty)
                .accessibilityLabel("\(template.name) \(selectedDate == nil ? "날짜 선택" : "추가")")
                .accessibilityIdentifier("template-apply-\(template.name)")
            }
        }
        .padding(.vertical, 8)
        .listRowBackground(AppTheme.panel)
    }

    private func detail(_ template: TaskTemplate) -> some View {
        let drafts = TemplateService.drafts(from: template, items: items)
        let connected = template.libraryItem(
            in: TemplateListRules.itemsForTemplate(template, in: SavedTaskMetadata.representatives(items)),
            includeHidden: true)
        return List {
            Section {
                Text(template.name).font(.title2.bold())
                if let alias = template.routineAlias {
                    Text("빠른 입력어 /\(alias)").foregroundStyle(AppTheme.accent)
                }
                let category = categories.first { $0.id == template.categoryId }
                Label(SavedTaskCategoryInfo.label(id: template.categoryId, path: category?.path), systemImage: "folder")
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("template-detail-category")
                Text("작업 \(drafts.count)개" + estimatedSummary(drafts)).foregroundStyle(AppTheme.secondaryText)
                if let connected {
                    Text("‘\(connected.title)’ 항목을 수정하면 연결된 보관함 원본에도 반영돼요. 날짜별 작업은 그대로예요.")
                        .font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                }
                if let selectedDate {
                    LibraryTargetDateLabel(selectedDate: selectedDate)
                }
            }
            ForEach(drafts) { draft in
                Section {
                    Text(draft.title).font(.headline)
                    if !draft.note.isEmpty { Text(draft.note) }
                    if let minutes = draft.estimatedMinutes {
                        Label(EstimatedTimeFormatter.short(minutes), systemImage: "clock")
                    }
                    if let priority = draft.priority.flatMap(TaskPriority.init(rawValue:)) {
                        Label(priority.title, systemImage: "flag")
                    }
                    if !draft.tags.isEmpty { Text(draft.tags.map { "#\($0)" }.joined(separator: " ")) }
                    ForEach(Array(draft.checklistTitles.enumerated()), id: \.offset) { _, title in
                        Label(title, systemImage: "square").font(.subheadline)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.background)
        .navigationTitle("작업 묶음 상세")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu { managementActions(template) } label: { Label("관리", systemImage: "ellipsis") }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button(selectedDate == nil ? "날짜 선택" : "작업 \(drafts.count)개 추가") {
                    requestApply(id: template.id)
                }
                .buttonStyle(PlanBaseButtonStyle(.primary))
                .disabled(drafts.isEmpty)
                Button("이번에만 조정") { openEditor(template.id, adjustment: true) }
                    .buttonStyle(PlanBaseButtonStyle(.secondary))
                    .disabled(drafts.isEmpty)
            }
            .frame(maxWidth: .infinity)
            .padding(16).background(AppTheme.panel)
        }
    }

    @ViewBuilder private func managementActions(_ template: TaskTemplate) -> some View {
        Button("작업 묶음 편집", systemImage: "pencil") { openEditor(template.id) }
        Button("분류 변경", systemImage: "folder") {
            assignment = TemplateCategoryAssignment(targets: [TemplateCategoryTarget(template)])
        }
        Button("복제", systemImage: "plus.square.on.square") { openEditor(template.id, copy: true) }
        Button(template.isFavorite ? "즐겨찾기 해제" : "즐겨찾기 추가", systemImage: "star") {
            do {
                try PersistenceCommandService.perform(in: context) {
                    template.isFavorite.toggle()
                    template.updatedAt = Date()
                }
            } catch { failure = SavedTaskLibraryService.message(for: error) }
        }
        Divider()
        Button("삭제", systemImage: "trash", role: .destructive) {
            do { pendingDelete = try TemplateEditingService.snapshot(id: template.id, in: context) }
            catch { failure = SavedTaskLibraryService.message(for: error) }
        }
    }

    private func estimatedSummary(_ drafts: [TemplateTaskDraft]) -> String {
        let estimates = drafts.compactMap(\.estimatedMinutes)
        guard !estimates.isEmpty else { return "" }
        guard let total = TaskEstimateRules.totalMinutes(estimates) else {
            return " · 예상 시간 합계가 매우 커요"
        }
        return " · \(estimates.count == drafts.count ? "예상" : "입력된 시간") \(EstimatedTimeFormatter.short(total))"
    }

    private func createEmpty() {
        editor = TemplateEditorRequest(name: "", drafts: [TemplateTaskDraft(title: "", order: 100)],
                                       categoryID: categoryFilter.categoryID)
    }

    private func createFromBoard() {
        do {
            let checklist = try TaskChecklistService.items(for: sourceTasks.map(\.id), in: context)
            editor = TemplateEditorRequest(name: "", drafts: TemplateService.drafts(from: sourceTasks, checklistItems: checklist),
                                           categoryID: categoryFilter.categoryID)
        } catch { failure = SavedTaskLibraryService.message(for: error, fallback: "현재 보드의 작업을 불러오지 못했어요.") }
    }

    private func openEditor(_ id: UUID, copy: Bool = false, adjustment: Bool = false) {
        do {
            let value = try TemplateEditingService.snapshot(id: id, in: context)
            editor = TemplateEditorRequest(original: copy ? nil : value,
                name: value.name + (copy ? " 복사본" : ""), drafts: value.drafts,
                favorite: copy ? false : value.isFavorite, categoryID: value.categoryID, adjustment: adjustment)
        } catch { failure = SavedTaskLibraryService.message(for: error) }
    }

    private func requestApply(id: UUID, drafts: [TemplateTaskDraft]? = nil) {
        do {
            let value = try TemplateEditingService.snapshot(id: id, in: context)
            let drafts = drafts ?? value.drafts
            guard !drafts.isEmpty else { notice = "추가할 작업이 없어요"; return }
            if let onChooseDates, let template = templates.first(where: { $0.id == id }) {
                onChooseDates(template, drafts)
                dismiss()
                return
            }
            guard let selectedDate else { return }
            let key = DayKey.key(for: selectedDate)
            let tasks = try BoundedQueryService.tasks(from: key, through: key, in: context)
            let summary = TemplateApplicationRules.summary(drafts: drafts, dates: [selectedDate], tasks: tasks)
            let request = RoutineApplyRequest(id: id, name: value.name, drafts: drafts, summary: summary)
            if summary.duplicateCount > 0 { pendingApply = request }
            else { apply(request, skipDuplicates: true) }
        } catch { failure = SavedTaskLibraryService.message(for: error) }
    }

    private func apply(_ request: RoutineApplyRequest, skipDuplicates: Bool) {
        pendingApply = nil
        guard let selectedDate else { return }
        do {
            _ = try TemplateEditingService.snapshot(id: request.id, in: context)
            guard let template = templates.first(where: { $0.id == request.id && $0.supersededAt == nil })
            else { throw TemplateEditingService.Failure.unavailable }
            let count = try PersistenceCommandService.perform(in: context) {
                let key = DayKey.key(for: selectedDate)
                let tasks = try BoundedQueryService.tasks(from: key, through: key, in: context)
                return TemplateService.applyTemplate(template, drafts: request.drafts,
                    selectedDates: [selectedDate], existingTasks: tasks, in: context, skipDuplicateTitles: skipDuplicates)
            }
            guard count > 0 else { notice = "같은 제목의 작업이 모두 있어요. 다시 추가하려면 작업 묶음의 추가 버튼을 누르세요."; return }
            onApplied("\(DayKey.display(selectedDate))요일에 ‘\(request.name)’ 작업 \(count)개를 추가했어요")
            dismiss()
        } catch { failure = SavedTaskLibraryService.message(for: error) }
    }

    private func delete(_ snapshot: TemplateContentSnapshot, keepingSaved: Bool) {
        let id = snapshot.id
        do {
            try TemplateEditingService.delete(id: id, keepingSaved: keepingSaved, expected: snapshot, in: context)
            pendingDelete = nil
            path.removeAll { $0 == id }
            notice = "작업 묶음을 삭제했어요"
        } catch { failure = SavedTaskLibraryService.message(for: error) }
    }
}

@available(watchOS 11, *)
private struct TemplateCategoryAssignment: Identifiable {
    let id = UUID()
    let targets: [TemplateCategoryTarget]
}

@available(watchOS 11, *)
private struct RoutineApplyRequest: Identifiable {
    var id: UUID
    var name: String
    var drafts: [TemplateTaskDraft]
    var summary: TemplateApplicationSummary
}
#endif
