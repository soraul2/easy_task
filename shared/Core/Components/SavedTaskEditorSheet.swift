#if os(iOS) || os(macOS)
import SwiftData
import SwiftUI

@available(watchOS 11, *)
struct SavedTaskEditorSheet: View {
    let entry: SavedTaskEntry?
    private let initialCategoryID: UUID?
    @State private var categoryID: UUID?
    @State private var categories: [SavedTaskCategoryInfo] = []
    @State private var choosingCategory = false
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private enum Field: Hashable { case title, note, estimate, alias, checklist, tags }
    @FocusState private var focusedField: Field?
    @State private var draft: TemplateTaskDraft
    @State private var estimatedText: String
    @State private var checklistText: String
    @State private var tagsText: String
    @State private var favorite: Bool
    @State private var quickEntryAlias: String
    @State private var failure: String?
    @State private var showsDiscardConfirmation = false

    init(entry: SavedTaskEntry?, categoryID: UUID? = nil) {
        self.initialCategoryID = entry?.categoryID ?? categoryID
        _categoryID = State(initialValue: entry?.categoryID ?? categoryID)
        self.entry = entry
        let draft = entry?.draft ?? TemplateTaskDraft(title: "", order: 100)
        _draft = State(initialValue: draft)
        _estimatedText = State(initialValue: draft.estimatedMinutes.map(String.init) ?? "")
        _checklistText = State(initialValue: draft.checklistTitles.joined(separator: "\n"))
        _tagsText = State(initialValue: draft.tags.joined(separator: ", "))
        _favorite = State(initialValue: entry?.isFavorite ?? false)
        _quickEntryAlias = State(initialValue: entry?.quickEntryAlias ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("작업 제목", text: $draft.title, axis: dynamicTypeSize.isAccessibilitySize ? .vertical : .horizontal)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1...4 : 1...1)
                        .accessibilityIdentifier("saved-task-title")
                        .focused($focusedField, equals: .title)
                    Button { focusedField = nil; choosingCategory = true } label: {
                        HStack {
                            Label(categories.first { $0.id == categoryID }?.path ??
                                  (categoryID == nil ? "미분류" : "분류 확인 중"), systemImage: "folder")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("saved-task-category-picker")
                    .accessibilityHint("이 작업의 분류를 선택합니다")
                    TextField("메모", text: $draft.note, axis: .vertical)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1...6 : 3...6)
                        .focused($focusedField, equals: .note)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("예상 시간")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            TextField("선택 입력", text: $estimatedText)
                                .focused($focusedField, equals: .estimate)
                                .accessibilityLabel("예상 시간, 분")
                                .accessibilityIdentifier("saved-task-estimate")
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                            Text("분")
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    Toggle("즐겨찾기", isOn: $favorite)
                } footer: {
                    if entry?.isShared == true {
                        Text("수정한 내용은 연결된 템플릿 항목에도 반영돼요. 이미 추가한 날짜별 작업은 그대로예요.")
                    } else if entry != nil {
                        Text("바꾼 내용은 다음에 추가하는 작업부터 적용돼요.")
                    }
                }
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("/").foregroundStyle(AppTheme.secondaryText)
                        TextField("예: 운동, weekly", text: $quickEntryAlias)
                            .focused($focusedField, equals: .alias)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .accessibilityLabel("빠른 입력어")
                            .accessibilityIdentifier("saved-task-alias")
                    }
                } header: {
                    Text("빠른 입력어 · 선택")
                } footer: {
                    Text("할 일 입력창에서 /운동처럼 입력하면 바로 추가할 수 있어요. 문자·숫자·밑줄·하이픈 1~24자이며, 비우면 입력어를 해제해요.")
                }
                Section {
                    TextField("항목을 한 줄에 하나씩 입력", text: $checklistText, axis: .vertical)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1...10 : 4...10)
                        .focused($focusedField, equals: .checklist)
                        .accessibilityIdentifier("saved-task-checklist")
                } header: {
                    Text("체크리스트")
                } footer: {
                    Text("보드에 추가할 때마다 모든 항목이 미완료 상태로 시작해요.")
                }
                Section("추가 정보") {
                    Picker("우선순위", selection: $draft.priority) {
                        Text("없음").tag(nil as String?)
                        ForEach(TaskPriority.allCases) { priority in
                            Text(priority.title).tag(Optional(priority.rawValue))
                        }
                    }
                    TextField("태그(쉼표로 구분)", text: $tagsText)
                        .focused($focusedField, equals: .tags)
                }
            }
            .formStyle(.grouped)
            .refreshVisibleData(key: "saved-task-editor", domains: .templates) {
                categories = try SavedTaskCategoryService.load(in: context)
            }
            .sheet(isPresented: $choosingCategory) { SavedTaskCategoryChooser(selection: $categoryID) }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top) {
                if let failure {
                    Label {
                        Text(failure)
                            .font(.subheadline)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 18, weight: .semibold))
                    }
                        .foregroundStyle(AppTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(AppTheme.panel)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(failure)
                        .accessibilityIdentifier("saved-task-editor-error")
                }
            }
            .navigationTitle(entry == nil ? "새로 저장" : "저장 내용 편집")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .planBaseKeyboardActions(isPresented: focusedField != nil) {
                Button("키보드 닫기") { focusedField = nil }
                    .accessibilityIdentifier("saved-task-keyboard-dismiss")
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", action: requestDismiss) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", action: save)
                        .fontWeight(.semibold)
                        .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("saved-task-editor-save")
                }
            }
        }
        .planBaseDiscardConfirmation(
            isPresented: $showsDiscardConfirmation,
            hasUnsavedChanges: hasUnsavedChanges,
            onDiscard: { dismiss() }
        )
        .tint(AppTheme.accent)
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 500, minHeight: 540, idealHeight: 620)
        #endif
    }

    private var hasUnsavedChanges: Bool {
        draft.title != (entry?.draft.title ?? "") ||
            draft.note != (entry?.draft.note ?? "") ||
            draft.priority != entry?.draft.priority ||
            estimatedText != (entry?.draft.estimatedMinutes.map(String.init) ?? "") ||
            checklistText != (entry?.draft.checklistTitles.joined(separator: "\n") ?? "") ||
            tagsText != (entry?.draft.tags.joined(separator: ", ") ?? "") ||
            favorite != (entry?.isFavorite ?? false) ||
            categoryID != initialCategoryID || quickEntryAlias != (entry?.quickEntryAlias ?? "")
    }

    private func requestDismiss() {
        focusedField = nil
        if hasUnsavedChanges { showsDiscardConfirmation = true }
        else { dismiss() }
    }

    private func save() {
        do {
            draft.estimatedMinutes = try TaskEstimateRules.parse(estimatedText)
            draft.checklistTitles = checklistText.components(separatedBy: .newlines)
            draft.tags = tagsText.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty }
            if let entry {
                try SavedTaskLibraryService.update(
                    id: entry.id, draft: draft, isFavorite: favorite, quickEntryAlias: quickEntryAlias,
                    category: categoryID == initialCategoryID ? .all :
                        categoryID.map(SavedTaskCategoryFilter.category) ?? .unclassified,
                    expected: entry, in: context)
            } else {
                try SavedTaskLibraryService.create(draft: draft, isFavorite: favorite,
                                                  quickEntryAlias: quickEntryAlias, categoryID: categoryID, in: context)
            }
            dismiss()
        } catch {
            focusedField = nil
            failure = error.localizedDescription
        }
    }
}
#endif
