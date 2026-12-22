#if os(iOS) || os(macOS)
import SwiftData
import SwiftUI

private typealias CategoryService = SavedTaskCategoryService
private typealias CategoryInfo = SavedTaskCategoryInfo

private struct CategoryEdit: Identifiable {
    let id = UUID()
    var original: CategoryInfo?
    var parentID: UUID?
}

/// An editor only changes its draft. The owning sheet commits it with its content.
struct LibraryCategoryPicker: View {
    @Environment(\.modelContext) private var context
    @Binding var selection: UUID?
    let onOpen: () -> Void
    @State private var categories: [SavedTaskCategoryInfo] = []
    @State private var choosing = false

    var body: some View {
        Button {
            onOpen()
            choosing = true
        } label: {
            HStack {
                let path = categories.first { $0.id == selection }?.path
                Label(CategoryInfo.label(id: selection, path: path), systemImage: "folder")
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .refreshVisibleData(key: "category-picker", domains: .templates) {
            categories = try CategoryService.load(in: context)
        }
        .sheet(isPresented: $choosing) { SavedTaskCategoryChooser(selection: $selection) }
    }
}

struct SavedTaskCategoryChooser: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var options: [SavedTaskCategoryInfo] = []
    @State private var editor: CategoryEdit?
    @State private var failure: String?
    @State private var current: SavedTaskCategoryFilter = .all
    @State private var createdID: UUID?
    private enum Target {
        case draft(Binding<UUID?>)
        case savedTasks(Set<UUID>)
        case templates([TemplateCategoryTarget])
    }
    private let target: Target
    private var onAssigned: (() -> Void)?

    init(sourceIDs: Set<UUID>) {
        target = .savedTasks(sourceIDs)
    }

    init(selection: Binding<UUID?>) {
        target = .draft(selection)
    }

    init(templates: [TemplateCategoryTarget], onAssigned: @escaping () -> Void) {
        target = .templates(templates)
        self.onAssigned = onAssigned
    }

    private var title: String {
        switch target {
        case .savedTasks(let ids) where ids.count > 1: "\(ids.count)개 작업 분류"
        case .templates(let rows) where rows.count > 1: "작업 묶음 \(rows.count)개 분류"
        default: "분류 선택"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if case .templates = target {
                    Text("저장한 작업과 연결된 작업 묶음은 분류도 함께 바뀌어요.")
                        .font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                }
                option(nil)
                ForEach(options.filter { $0.parentID == nil }) { parent in
                    Section {
                        option(parent)
                        ForEach(options.filter { $0.parentID == parent.id && !$0.needsReview }) { child in
                            option(child)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("새 분류", systemImage: "folder.badge.plus") { editor = CategoryEdit() }
                        .accessibilityIdentifier("saved-category-create")
                }
            }
            .refreshVisibleData(key: "category-chooser", domains: .templates) {
                options = try CategoryService.load(in: context)
                switch target {
                case .draft(let selection):
                    current = selection.wrappedValue.map(SavedTaskCategoryFilter.category) ?? .unclassified
                case .savedTasks(let ids) where ids.count == 1:
                    guard let id = ids.first else { return }
                    let source = try SavedTaskLibraryService.resolve(id, in: context, includeHidden: true).0
                    current = source.categoryId.map(SavedTaskCategoryFilter.category) ?? .unclassified
                case .templates(let rows) where Set(rows.map(\.categoryID)).count == 1:
                    current = rows.first?.categoryID.map(SavedTaskCategoryFilter.category) ?? .unclassified
                default: current = .all
                }
            }
            .alert("분류를 변경하지 못했어요", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) { Button("확인") {} } message: { Text(failure ?? "") }
            .sheet(item: $editor, onDismiss: {
                // Let the form finish dismissing before closing its parent.
                guard let createdID else { return }
                self.createdID = nil
                choose(createdID)
            }) { edit in
                CategoryForm(edit: edit, categories: options) { id in createdID = id }
            }
        }
        .categorySheetStyle(expanded: true)
    }

    private func option(_ option: CategoryInfo?) -> some View {
        let selected = (option.map { SavedTaskCategoryFilter.category($0.id) } ?? .unclassified) == current
        return Button { choose(option?.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: option?.parentID != nil ? "arrow.turn.down.right" : option?.systemImage ?? "tray")
                    .foregroundStyle(AppTheme.accent).frame(minWidth: 22)
                Text(option?.name ?? "미분류")
                    .fontWeight(option?.parentID == nil ? .semibold : .regular)
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(AppTheme.accent) }
            }
            .padding(.leading, option?.parentID == nil ? 0 : 18)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("saved-category-option-\(option?.path ?? "미분류")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func choose(_ id: UUID?) {
        do {
            switch target {
            case .draft(let selection): selection.wrappedValue = id
            case .savedTasks(let ids): try CategoryService.assign(id, to: ids, in: context)
            case .templates(let rows):
                try CategoryService.assign(id, toTemplates: rows, in: context)
                onAssigned?()
            }
            dismiss()
        } catch { failure = SavedTaskLibraryService.message(for: error) }
    }
}

struct SavedTaskCategoryManager: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var categories: [SavedTaskCategoryInfo] = []
    @State private var editor: CategoryEdit?
    @State private var removal: SavedTaskCategoryInfo?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("저장한 작업과 작업 묶음이 같은 분류 목록을 사용해요. 분야 아래에 세부 분류를 한 단계 더 둘 수 있어요.")
                        .font(.callout).foregroundStyle(AppTheme.secondaryText)
                }
                ForEach(categories.filter { $0.parentID == nil }) { parent in
                    Section {
                        row(parent)
                        ForEach(categories.filter { $0.parentID == parent.id && !$0.needsReview }) { item in
                            row(item)
                        }
                    }
                }
                if categories.contains(where: \.needsReview) {
                    Section("상위 분야 확인 필요") {
                        ForEach(categories.filter(\.needsReview)) { row($0) }
                    }
                }
            }
            .navigationTitle("분류 관리")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("완료") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("새 분류", systemImage: "folder.badge.plus") { editor = CategoryEdit() }
                        .accessibilityIdentifier("saved-category-create")
                }
            }
            .refreshVisibleData(key: "manage-categories", domains: .templates, refresh: load)
            .sheet(item: $editor, onDismiss: reload) { edit in
                CategoryForm(edit: edit, categories: categories) { _ in }
            }
            .sheet(item: $removal, onDismiss: reload) { item in
                CategoryRemoval(item: item, categories: categories)
            }
            .alert("분류를 변경하지 못했어요", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) { Button("확인") { reload() } } message: { Text(error ?? "") }
        }
        .categorySheetStyle(expanded: true)
    }

    private func row(_ item: CategoryInfo) -> some View {
        let siblings = categories.filter { $0.parentID == item.parentID }
        let edit = CategoryEdit(original: item, parentID: item.parentID)
        return HStack {
            Button { editor = edit } label: {
                HStack(spacing: 10) {
                    Image(systemName: item.parentID != nil ? "arrow.turn.down.right" : item.systemImage)
                        .foregroundStyle(AppTheme.accent).frame(minWidth: 22)
                    Text(item.name).fontWeight(item.parentID == nil ? .semibold : .regular)
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button("이름 또는 위치 변경", systemImage: "pencil") { editor = edit }
                if item.parentID == nil {
                    Button("세부 분류 추가", systemImage: "folder.badge.plus") {
                        editor = CategoryEdit(parentID: item.id)
                    }
                }
                if !item.needsReview {
                    Button("위로 이동", systemImage: "arrow.up") { move(item, by: -1) }
                        .disabled(siblings.first?.id == item.id)
                    Button("아래로 이동", systemImage: "arrow.down") { move(item, by: 1) }
                        .disabled(siblings.last?.id == item.id)
                }
                Divider()
                Button("분류 삭제", systemImage: "trash", role: .destructive) { removal = item }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
            }
            .fixedSize()
            .accessibilityLabel("\(item.path) 관리")
        }
        .padding(.leading, item.parentID == nil ? 0 : 16)
    }

    private func move(_ item: CategoryInfo, by amount: Int) {
        do {
            try CategoryService.move(item, by: amount, in: context)
            try load()
        } catch { self.error = SavedTaskLibraryService.message(for: error) }
    }

    private func load() throws { categories = try CategoryService.load(in: context) }
    private func reload() {
        do { try load() } catch { self.error = SavedTaskLibraryService.message(for: error) }
    }
}

private struct CategoryForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let edit: CategoryEdit
    let categories: [CategoryInfo]
    let onSave: (UUID) -> Void
    @State private var name: String
    @State private var parentID: UUID?
    @State private var failure: String?

    init(edit: CategoryEdit, categories: [CategoryInfo], onSave: @escaping (UUID) -> Void) {
        self.edit = edit
        self.categories = categories
        self.onSave = onSave
        _name = State(initialValue: edit.original?.name ?? "")
        _parentID = State(initialValue: edit.original?.needsReview == true ? nil : edit.parentID)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("분류 이름", text: $name)
                        .accessibilityIdentifier("saved-category-name")
                    Picker("상위 분야", selection: $parentID) {
                        Text("없음 · 상위 분야로 사용").tag(UUID?.none)
                        ForEach(categories.filter { $0.parentID == nil && $0.id != edit.original?.id }) {
                            Text($0.name).tag(Optional($0.id))
                        }
                    }
                    .disabled(edit.original.map { item in categories.contains { $0.parentID == item.id } } ?? false)
                } footer: {
                    Text("같은 분야 안에서 구별하기 쉬운 이름을 40자 이내로 입력하세요.")
                }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .navigationTitle(edit.original == nil ? "새 분류" : "분류 편집")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        do {
                            let id = try CategoryService.save(original: edit.original, name: name, parentID: parentID, in: context)
                            onSave(id)
                            dismiss()
                        } catch { failure = SavedTaskLibraryService.message(for: error) }
                    }
                    .accessibilityIdentifier("saved-category-save")
                }
            }
        }
        .categorySheetStyle()
    }
}

private struct CategoryRemoval: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let item: CategoryInfo
    let categories: [CategoryInfo]
    @State private var destination: UUID?
    @State private var sourceIDs: Set<UUID>?
    @State private var error: String?

    private var impact: Set<UUID> { CategoryService.impact(of: item.id, in: categories) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("‘\(item.name)’ 분류를 삭제할까요?").font(.headline)
                    if impact.count > 1 { Text("하위 분류 \(impact.count - 1)개도 함께 삭제돼요.") }
                    if let sourceIDs { Text("저장한 작업과 작업 묶음의 원본 \(sourceIDs.count)개를 옮겨요. 저장 해제한 작업도 포함돼요.") }
                    Picker("이동할 분류", selection: $destination) {
                        Text("미분류").tag(UUID?.none)
                        ForEach(categories.filter { !impact.contains($0.id) && !$0.needsReview }) {
                            Text($0.path).tag(Optional($0.id))
                        }
                    }
                } footer: {
                    Text("작업 묶음과 저장한 작업은 삭제되지 않으며 날짜별 카드와 완료 기록은 그대로 남아요.")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .navigationTitle("분류 삭제")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("이동 후 삭제", role: .destructive) {
                        do {
                            try CategoryService.remove(item, movingTo: destination, expectedIDs: impact,
                                                       expectedSourceIDs: sourceIDs, in: context)
                            dismiss()
                        } catch { self.error = SavedTaskLibraryService.message(for: error) }
                    }.disabled(sourceIDs == nil)
                }
            }
            .task {
                do { sourceIDs = try CategoryService.affectedSourceIDs(in: context, categoryIDs: impact) }
                catch { self.error = SavedTaskLibraryService.message(for: error) }
            }
        }
        .categorySheetStyle()
    }
}

private extension View {
    @ViewBuilder func categorySheetStyle(expanded: Bool = false) -> some View {
        #if os(macOS)
        frame(minWidth: 410, idealWidth: 460, minHeight: 340, idealHeight: 520)
        #else
        self.presentationDetents(expanded ? [.large] : [.medium, .large])
        #endif
    }
}
#endif
