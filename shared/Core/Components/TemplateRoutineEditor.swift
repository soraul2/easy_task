#if os(iOS) || os(macOS)
import SwiftData
import SwiftUI

@available(watchOS 11, *)
struct TemplateEditorRequest: Identifiable {
    let id = UUID()
    var original: TemplateContentSnapshot?
    var name: String
    var drafts: [TemplateTaskDraft]
    var favorite: Bool = false
    var categoryID: UUID?
    var adjustment = false
}

// Each list row hosts its fields independently. Retain focus by draft
// identity when rows are added, removed or reordered.
private enum TemplateRoutineField: Hashable {
    case name, alias
    case title(UUID), note(UUID), checklist(UUID), estimate(UUID), tags(UUID)
}

@available(watchOS 11, *)
struct TemplateRoutineEditor: View {
    private struct SaveFailure: Identifiable {
        let id = UUID()
        let message: String
        let canSaveCopy: Bool
    }

    let request: TemplateEditorRequest
    var onSaved: (String, UUID?) -> Void
    var onAdjusted: ([TemplateTaskDraft]) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var name: String
    @State private var drafts: [TemplateTaskDraft]
    @State private var favorite: Bool
    @State private var categoryID: UUID?
    @State private var quickEntryAlias: String
    @State private var failure: SaveFailure?
    @State private var showsDiscard = false
    @State private var confirmRemoval = false
    @State private var saveAsCopy = false
    @FocusState private var focusedField: TemplateRoutineField?

    init(request: TemplateEditorRequest, onSaved: @escaping (String, UUID?) -> Void,
         onAdjusted: @escaping ([TemplateTaskDraft]) -> Void) {
        self.request = request
        self.onSaved = onSaved
        self.onAdjusted = onAdjusted
        _name = State(initialValue: request.name)
        _drafts = State(initialValue: request.drafts)
        _favorite = State(initialValue: request.favorite)
        _categoryID = State(initialValue: request.categoryID)
        _quickEntryAlias = State(initialValue: request.original?.quickEntryAlias ?? "")
    }

    private var hasChanges: Bool {
        name != request.name || drafts != request.drafts || favorite != request.favorite ||
            categoryID != request.categoryID || quickEntryAlias != (request.original?.quickEntryAlias ?? "")
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !drafts.isEmpty &&
        drafts.allSatisfy { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            TaskEstimateRules.isValid($0.estimatedMinutes) }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                editorList
                    .onChange(of: failure?.id) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .top) }
                    }
            }
        }
        .alert("저장한 원본도 삭제할까요?", isPresented: $confirmRemoval) {
            Button("원본도 삭제", role: .destructive) { commit(allowRemoval: true) }
            Button("취소", role: .cancel) {}
        } message: {
            Text("보관함과 연결된 항목을 지우면 저장한 원본도 삭제돼요. 날짜별 작업은 남아요.")
        }
        .tint(AppTheme.accent)
        .planBaseDiscardConfirmation(isPresented: $showsDiscard, hasUnsavedChanges: hasChanges,
                                    onDiscard: { dismiss() })
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 580, minHeight: 540, idealHeight: 680)
        #else
        .presentationDetents([.large])
        #endif
    }

    private var editorList: some View {
        List {
            if let failure {
                Section {
                    Label(failure.message, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("template-editor-error")
                        .id(failure.id)
                    Button("다시 시도", action: save)
                        .accessibilityIdentifier("template-save-retry")
                    if failure.canSaveCopy {
                        Button(quickEntryAlias.isEmpty ? "새 작업 묶음으로 저장" : "입력어 없이 새 작업 묶음으로 저장") {
                            saveAsCopy = true
                            save()
                        }
                    }
                }
            }
            Section {
                if request.adjustment {
                    Text(name).font(.headline)
                    Text("이번에 추가할 작업만 조정합니다. 저장된 작업 묶음은 그대로 유지돼요.")
                        .font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                } else {
                    TextField("작업 묶음 이름", text: $name)
                        .focused($focusedField, equals: .name)
                        .accessibilityIdentifier("template-draft-name")
                    LibraryCategoryPicker(selection: $categoryID) { focusedField = nil }
                        .accessibilityIdentifier("template-category-picker")
                        .accessibilityHint("이 작업 묶음의 분류를 선택합니다")
                    Toggle("즐겨찾기", isOn: $favorite)
                    if request.original?.canSetRoutineAlias != false { aliasField }
                }
            } footer: {
                if !request.adjustment {
                    if request.original?.canSetRoutineAlias == false {
                        if request.original?.savedItemID != nil {
                            Text("분류를 바꾸거나 보관함과 연결된 항목을 수정하면 저장한 작업에도 반영돼요.")
                        }
                        Text("묶음 전체에 빠른 입력어를 쓰려면 복제한 뒤 설정해 주세요.")
                    } else if focusedField == .alias {
                        Text("문자·숫자·밑줄·하이픈 1~24자를 쓸 수 있어요. 입력어를 비우면 해제돼요.")
                    } else if failure == nil, let alias = SavedTaskShortcutRules.aliasKey(quickEntryAlias) {
                        Text("저장하면 ‘/\(alias)’ 입력으로 묶음을 추가할 수 있어요. 같은 날짜에 이미 있는 제목은 건너뛰어요.")
                    }
                }
            }
            Section {
                ForEach($drafts) { $draft in
                    TemplateRoutineDraftRow(draft: $draft, focusedField: $focusedField,
                        canMoveUp: drafts.first?.id != draft.id,
                        canMoveDown: drafts.last?.id != draft.id,
                        onMove: { offset in move(draft.id, by: offset) },
                        onRemove: { drafts.removeAll { $0.id == draft.id } })
                }
                Button {
                    drafts.append(TemplateTaskDraft(title: "", order: Double(drafts.count + 1) * 100))
                } label: {
                    Label("작업 추가", systemImage: "plus")
                }
                .accessibilityIdentifier("template-editor-add-task")
            } header: {
                Text("작업 \(drafts.count)개")
            } footer: {
                Text(request.adjustment
                     ? "추가되는 작업과 체크리스트는 미완료 상태로 시작해요."
                     : "수정한 작업 묶음은 다음에 추가할 때부터 사용돼요. 이미 보드에 추가한 작업은 유지됩니다.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.background)
        .foregroundStyle(AppTheme.primaryText)
        .navigationTitle(request.adjustment ? "이번에만 조정" : request.original == nil ? "작업 묶음 만들기" : "작업 묶음 편집")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .planBaseKeyboardActions(isPresented: focusedField != nil) {
            Button("키보드 닫기") { focusedField = nil }
                .accessibilityIdentifier("template-editor-keyboard-dismiss")
        }
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("취소") {
                    if hasChanges { showsDiscard = true } else { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(request.adjustment ? "계속" : "저장", action: save)
                    .disabled(!isValid)
                    .accessibilityIdentifier("template-draft-save")
            }
        }
    }

    private var aliasField: some View {
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
        return layout {
            Text("빠른 입력어").accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("/").foregroundStyle(AppTheme.secondaryText).accessibilityHidden(true)
                TextField("예: 아침 (선택)", text: $quickEntryAlias)
                    .focused($focusedField, equals: .alias)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .accessibilityLabel("빠른 입력어")
                    .accessibilityHint("선택 사항입니다. 보드에서 입력어 앞에 슬래시를 붙여 묶음을 추가합니다.")
                    .accessibilityIdentifier("template-draft-alias")
            }
        }
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = drafts.firstIndex(where: { $0.id == id }),
              drafts.indices.contains(index + offset) else { return }
        drafts.swapAt(index, index + offset)
    }

    private func save() {
        if !request.adjustment, !saveAsCopy, let id = request.original?.savedItemID,
           !drafts.contains(where: { $0.id == id }) {
            confirmRemoval = true
            return
        }
        commit(allowRemoval: false)
    }

    private func commit(allowRemoval: Bool) {
        guard isValid else { return }
        if request.adjustment {
            let ordered = drafts.enumerated().map { index, draft in
                var draft = draft
                draft.order = Double(index + 1) * 100
                return draft
            }
            onAdjusted(ordered)
            dismiss()
            return
        }
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-template-save-failure-once"),
               !TemplateRoutineEditorFixture.didFailSave {
                TemplateRoutineEditorFixture.didFailSave = true
                throw CocoaError(.fileWriteUnknown)
            }
            #endif
            let original = saveAsCopy ? nil : request.original
            let category: SavedTaskCategoryFilter = categoryID == original?.categoryID
                ? .all : categoryID.map(SavedTaskCategoryFilter.category) ?? .unclassified
            // Compare the original positions before the service normalizes edited content.
            let alias = saveAsCopy || original?.canSetRoutineAlias == false ? nil : quickEntryAlias
            let saved = try TemplateEditingService.save(original: original,
                name: name, drafts: drafts, isFavorite: favorite, category: category,
                quickEntryAlias: alias, allowRemovingSavedItem: allowRemoval, in: context)
            onSaved("‘\(saved.name)’ 작업 묶음을 저장했어요", saved.categoryId)
            dismiss()
        } catch {
            saveAsCopy = false
            focusedField = nil
            let message = SavedTaskLibraryService.message(for: error, fallback: "작업 묶음을 저장하지 못했어요.")
            failure = SaveFailure(message: message + "\n작성한 내용은 그대로 유지됩니다.",
                                  canSaveCopy: request.original != nil && !(error is SavedTaskShortcutRules.Failure))
        }
    }
}

@available(watchOS 11, *)
private struct TemplateRoutineDraftRow: View {
    @Binding var draft: TemplateTaskDraft
    let focusedField: FocusState<TemplateRoutineField?>.Binding
    var canMoveUp: Bool
    var canMoveDown: Bool
    var onMove: (Int) -> Void
    var onRemove: () -> Void
    @State private var expanded = false
    @State private var estimatedText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("작업 제목", text: $draft.title)
                .focused(focusedField, equals: .title(draft.id))
                .font(.headline)
                .accessibilityIdentifier("template-editor-task-title")
            HStack {
                Button { onMove(-1) } label: { Image(systemName: "arrow.up").frame(minWidth: 44, minHeight: 44) }
                    .disabled(!canMoveUp)
                    .accessibilityLabel("\(draft.title) 위로 이동")
                Button { onMove(1) } label: { Image(systemName: "arrow.down").frame(minWidth: 44, minHeight: 44) }
                    .disabled(!canMoveDown)
                    .accessibilityLabel("\(draft.title) 아래로 이동")
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44)
                }
                    .accessibilityLabel("\(draft.title) 목록에서 제외")
            }
            .buttonStyle(.borderless)
            .controlSize(.large)
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("메모", text: $draft.note, axis: .vertical).lineLimit(2...5)
                        .focused(focusedField, equals: .note(draft.id))
                    TextField("체크리스트 · 한 줄에 하나씩", text: Binding(
                        get: { draft.checklistTitles.joined(separator: "\n") },
                        set: { draft.checklistTitles = $0.components(separatedBy: .newlines) }
                    ), axis: .vertical).lineLimit(2...8)
                        .focused(focusedField, equals: .checklist(draft.id))
                    HStack {
                        Text("예상 시간")
                        TextField("선택 입력", text: $estimatedText)
                            .focused(focusedField, equals: .estimate(draft.id))
                            .accessibilityLabel("\(draft.title) 예상 시간, 분")
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                        Text("분")
                    }
                    if !TaskEstimateRules.isValid(draft.estimatedMinutes) {
                        Text("예상 시간은 0 이상의 숫자로 입력해 주세요.")
                            .font(.caption).foregroundStyle(AppTheme.secondaryText)
                    }
                    Picker("우선순위", selection: $draft.priority) {
                        Text("없음").tag(nil as String?)
                        ForEach(TaskPriority.allCases) { Text($0.title).tag(Optional($0.rawValue)) }
                    }
                    #if os(iOS)
                    // In a List the automatic picker can claim taps anywhere
                    // in the row, including the disclosure label above it.
                    .pickerStyle(.menu)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("template-editor-priority")
                    #endif
                    TextField("태그 · 쉼표로 구분", text: Binding(
                        get: { draft.tags.joined(separator: ", ") },
                        set: { draft.tags = $0.components(separatedBy: ",") }
                    ))
                    .focused(focusedField, equals: .tags(draft.id))
                }.padding(.top, 10)
            } label: {
                Text("메모·체크리스트·추가 정보")
                    #if os(iOS)
                    .frame(maxWidth: .infinity, minHeight: PlanBaseControlMetrics.minimumTargetSize,
                           alignment: .leading)
                    .contentShape(Rectangle())
                    #endif
            }
            .font(.subheadline)
        }
        .padding(.vertical, 8)
        .onAppear { estimatedText = draft.estimatedMinutes.map(String.init) ?? "" }
        .onChange(of: estimatedText) { _, value in
            let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            do { draft.estimatedMinutes = try TaskEstimateRules.parse(value) }
            catch { draft.estimatedMinutes = -1 }
        }
    }
}

#if DEBUG
@MainActor private enum TemplateRoutineEditorFixture {
    static var didFailSave = false
}
#endif
#endif
