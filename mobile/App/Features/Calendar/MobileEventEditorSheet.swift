#if os(iOS)
import PlanBaseCore
import SwiftData
import SwiftUI

enum MobileEventEditorRoute: Identifiable {
    case add(Date)
    case edit(CalendarEventEditSnapshot)
    case duplicate(CalendarEventReuseDraft)

    var id: String {
        switch self {
        case .add(let date): "add-\(DayKey.key(for: date))"
        case .edit(let event): "edit-\(event.instanceID.uuidString)"
        case .duplicate(let draft):
            "duplicate-\(draft.sourceEventID?.uuidString ?? "")-\(DayKey.key(for: draft.startAt))"
        }
    }
}

private enum MobileEventDurationPreset: Int, CaseIterable, Identifiable {
    case one = 1
    case three = 3
    case five = 5
    case seven = 7

    var id: Int { rawValue }
    var title: String { "\(rawValue)일" }
}

private enum MobileEventEditorField: Hashable {
    case title, note, duration
}

struct MobileEventEditorSheet: View {
    private static let saveFailureAnchor = "event-save-failure-anchor"

    let original: CalendarEventEditSnapshot?
    @State private var conflict: CalendarEventEditConflict?
    var onComplete: ((String) -> Void)?
    private let isDuplicating: Bool
    private let excludedRecommendationEventID: UUID?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var note: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var color: String
    @State private var message: String?
    @State private var saveFailureMessage: String?
    @State private var initialDraft: CalendarEventReuseDraft
    @State private var showsDiscardConfirmation = false
    @State private var showingDeleteConfirmation = false
    @State private var linkedTaskCount = 0
    @State private var recommendationSession: CalendarEventRecommendationSession?
    @FocusState private var focusedField: MobileEventEditorField?

    private var isEditing: Bool {
        original != nil
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedStartDate: Date {
        DayKey.startOfDay(for: min(startDate, endDate))
    }

    private var normalizedEndDate: Date {
        DayKey.startOfDay(for: max(startDate, endDate))
    }

    init(
        initialDate: Date,
        original: CalendarEventEditSnapshot? = nil,
        duplicateDraft: CalendarEventReuseDraft? = nil,
        onComplete: ((String) -> Void)? = nil
    ) {
        self.original = original
        self.onComplete = onComplete
        isDuplicating = duplicateDraft != nil
        excludedRecommendationEventID = original?.id ?? duplicateDraft?.sourceEventID
        let source = duplicateDraft ?? original?.draft
        let initial = CalendarEventReuseDraft(
            title: source?.title ?? "", startAt: source?.startAt ?? initialDate,
            endAt: source?.endAt ?? initialDate, note: source?.note ?? "",
            color: source?.color ?? CalendarEventPalette.defaultColor
        )
        _title = State(initialValue: initial.title)
        _note = State(initialValue: initial.note ?? "")
        _startDate = State(initialValue: initial.startAt)
        _endDate = State(initialValue: initial.endAt)
        _color = State(initialValue: initial.color ?? CalendarEventPalette.defaultColor)
        _initialDraft = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scrollProxy in
                Form {
                    if let conflict {
                        Section {
                            CalendarEventConflictView(conflict: conflict, canSave: !trimmedTitle.isEmpty) {
                                if saveEvent(asCopy: true) { dismiss() }
                            }
                            .id("event-conflict")
                        }
                        .listRowBackground(AppTheme.panel)
                    }
                    if let message {
                        Section {
                            Label(message, systemImage: "exclamationmark.circle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .listRowBackground(AppTheme.panel)
                    }
                    Section("일정 이름") {
                        if isDuplicating {
                            Label("복제한 일정", systemImage: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .accessibilityHint("원본과 연결되지 않는 새 일정입니다")
                        }
                        TextField("어떤 일정인가요?", text: recommendationTitleBinding)
                            .font(.title3.weight(.semibold))
                            .padding(.vertical, 8)
                            .focused($focusedField, equals: .title)
                            .accessibilityLabel("일정 이름")
                            .accessibilityIdentifier("event-title-field")
                            .id("event-editor-title")
                        if let session = recommendationSession, session.isPresented || session.feedback != nil {
                            CalendarEventRecommendationContent(
                                session: session,
                                onApply: applyRecommendation,
                                onReplaceNote: {
                                    if let draft = session.replacePreservedNote(in: currentDraft) { setDraft(draft) }
                                },
                                onUndo: {
                                    if let draft = session.undo(in: currentDraft) { setDraft(draft) }
                                }
                            )
                        }
                    }
                    .listRowBackground(AppTheme.panel)

                    if let saveFailureMessage {
                        Section {
                            MobileNoticeBanner(
                                message: saveFailureMessage + ". 입력한 내용은 이 화면에 그대로 남아 있어요.",
                                tone: .error
                            )
                            .accessibilityIdentifier("event-save-failure")
                            .id(Self.saveFailureAnchor)
                        }
                        .listRowBackground(AppTheme.panel)
                    }

                    Section("날짜와 기간") {
                        MobileEventDateRangeEditor(startDate: $startDate, endDate: $endDate,
                                                   focusedField: $focusedField)
                    }
                    .listRowBackground(AppTheme.panel)
                    Section("일정 색상") {
                        MobileEventColorSelector(selection: $color)
                    }
                    .listRowBackground(AppTheme.panel)
                    Section {
                        TextField("장소나 준비할 내용을 적어 주세요", text: $note, axis: .vertical)
                            .focused($focusedField, equals: .note)
                            .lineLimit(4...8)
                            .padding(.vertical, 8)
                            .accessibilityLabel("메모")
                            .accessibilityIdentifier("event-note-field")
                    } header: {
                        HStack {
                            Text("메모")
                            Spacer()
                            Text("선택")
                                .font(.caption)
                        }
                    }
                    .listRowBackground(AppTheme.panel)
                    if isEditing {
                        Section {
                            Button(role: .destructive) {
                                requestEventDeletion()
                            } label: {
                                Label("일정 삭제", systemImage: "trash")
                            }
                        }
                        .listRowBackground(AppTheme.panel)
                    }
                }
                .scrollContentBackground(.hidden)
                .accessibilityIdentifier("event-editor-form")
                .scrollDismissesKeyboard(.interactively)
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .listSectionSpacing(20)
                .textCase(nil)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .background(AppTheme.background)
                .foregroundStyle(AppTheme.primaryText)
                .tint(AppTheme.accent)
                .navigationBarTitleDisplayMode(.inline)
                .navigationTitle(
                    isEditing ? "일정 편집" : (isDuplicating ? "일정 복제" : "일정 추가")
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("취소", action: requestDismiss)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isEditing ? "저장" : "추가") {
                            focusedField = nil
                            if saveEvent() { dismiss() }
                        }
                        .fontWeight(.semibold)
                        .disabled(trimmedTitle.isEmpty)
                    }
                }
                .alert("일정을 삭제할까요?", isPresented: $showingDeleteConfirmation) {
                    Button("취소", role: .cancel) {}
                    Button("삭제", role: .destructive) {
                        deleteEvent()
                    }
                } message: {
                    if linkedTaskCount > 0 {
                        Text("연결된 작업 \(linkedTaskCount)개의 일정 연결도 함께 해제됩니다.")
                    } else {
                        Text("삭제한 일정은 되돌릴 수 없습니다.")
                    }
                }
                .onChange(of: recommendationSession?.state) { _, state in
                    if state == .applied { scrollProxy.scrollTo("event-editor-title", anchor: .top) }
                }
                .onChange(of: conflict?.id) {
                    if conflict != nil { scrollProxy.scrollTo("event-conflict", anchor: .top) }
                }
                .onChange(of: saveFailureMessage) { _, newValue in
                    guard newValue != nil else { return }
                    Swift.Task { @MainActor in
                        await Swift.Task.yield()
                        withAnimation {
                            scrollProxy.scrollTo(Self.saveFailureAnchor, anchor: .center)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if saveFailureMessage != nil {
                        Button {
                            focusedField = nil
                            if saveEvent() { dismiss() }
                        } label: {
                            Label("다시 시도", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PlanBaseButtonStyle(.primary))
                        .accessibilityIdentifier("event-save-retry")
                        .accessibilityLabel("일정 저장 다시 시도")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(AppTheme.background)
                        .overlay(alignment: .top) {
                            Rectangle()
                                .fill(AppTheme.border)
                                .frame(height: 1)
                        }
                    }
                }
                .planBaseKeyboardActions(isPresented: focusedField != nil) {
                    Button("키보드 닫기") { focusedField = nil }
                        .accessibilityIdentifier("event-editor-keyboard-dismiss")
                }
            }
        }
        .planBaseDiscardConfirmation(
            isPresented: $showsDiscardConfirmation,
            hasUnsavedChanges: currentDraft != initialDraft,
            onDiscard: { dismiss() }
        )
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(AppTheme.background)
        .task {
            guard recommendationSession == nil else { return }
            let session = CalendarEventRecommendationSession(context: modelContext)
            recommendationSession = session
            session.update(
                title: title,
                excludingEventID: excludedRecommendationEventID
            )
        }
        .onChange(of: currentDraft) {
            recommendationSession?.invalidateApplication(ifEdited: currentDraft)
        }
    }

    private var recommendationTitleBinding: Binding<String> {
        Binding(get: { title }, set: { value in
            guard title != value else { return }
            title = value
            recommendationSession?.update(title: value, excludingEventID: excludedRecommendationEventID)
        })
    }

    private var currentDraft: CalendarEventReuseDraft {
        CalendarEventReuseDraft(title: title, startAt: startDate, endAt: endDate, note: note, color: color)
    }

    private func requestDismiss() {
        focusedField = nil
        if currentDraft != initialDraft { showsDiscardConfirmation = true }
        else { dismiss() }
    }

    @discardableResult
    private func saveEvent(asCopy: Bool = false) -> Bool {
        message = nil
        saveFailureMessage = nil

#if DEBUG
        if MobileEventEditorUITestFixture.consumeSaveFailure() {
            saveFailureMessage = saveFailureDescription
            return false
        }
#endif

        do {
            if let original, !asCopy {
#if DEBUG
                try MobileEventEditorUITestFixture.simulateConcurrentChange(original, in: modelContext)
#endif
                try CalendarEventEditing.save(currentDraft, original: original, in: modelContext)
                onComplete?("일정을 저장했어요")
            } else {
                try CalendarEventEditing.saveCopy(currentDraft, in: modelContext)
                onComplete?(isDuplicating || asCopy ? "독립된 복제 일정을 추가했어요" : "일정을 추가했어요")
            }
            return true
        } catch let failure as CalendarEventEditConflict {
            conflict = failure
        } catch is CalendarEventEditing.ValidationError {
            message = "일정 내용을 확인해 주세요"
        } catch {
            if asCopy { message = "복제 일정을 추가하지 못했어요" }
            else { saveFailureMessage = saveFailureDescription }
        }
        return false
    }

    private var saveFailureDescription: String {
        isEditing
            ? "일정을 저장하지 못했어요"
            : (isDuplicating
                ? "복제 일정을 추가하지 못했어요"
                : "일정을 추가하지 못했어요")
    }

    private func deleteEvent() {
        guard let original else { return }
        message = nil
        do {
            let detachedCount = try CalendarEventEditing.delete(original, in: modelContext)
            if detachedCount > 0 {
                onComplete?("일정을 삭제하고 작업 \(detachedCount)개의 연결을 해제했어요")
            } else {
                onComplete?("일정을 삭제했어요")
            }
            dismiss()
        } catch let failure as CalendarEventEditConflict {
            conflict = failure
        } catch {
            message = "일정을 삭제하지 못했어요"
        }
    }

    private func requestEventDeletion() {
        guard let original else { return }
        do {
            linkedTaskCount = try BoundedQueryService.tasksLinked(
                toEventID: original.id,
                in: modelContext
            ).count
            showingDeleteConfirmation = true
        } catch {
            message = "일정 정보를 불러오지 못했어요"
        }
    }

    private func applyRecommendation(_ recommendation: CalendarEventRecommendation) {
        guard let draft = recommendationSession?.apply(id: recommendation.id, to: currentDraft) else { return }
        setDraft(draft)
    }

    private func setDraft(_ draft: CalendarEventReuseDraft) {
        title = draft.title
        startDate = draft.startAt
        endDate = draft.endAt
        note = draft.note ?? ""
        color = draft.color ?? CalendarEventPalette.defaultColor
    }

}

#if DEBUG
@MainActor
private enum MobileEventEditorUITestFixture {
    private static var didFailSave = false
    private static var didChange = false

    static func simulateConcurrentChange(_ original: CalendarEventEditSnapshot, in context: ModelContext) throws {
        let arguments = ProcessInfo.processInfo.arguments
        guard !didChange, arguments.contains("--ui-testing"),
              arguments.contains("--ui-testing-event-history-fixtures"),
              arguments.contains("--ui-testing-event-conflict") else { return }
        let writer = ModelContext(context.container)
        let id = original.id
        guard let row = try writer.fetch(FetchDescriptor<CalendarEvent>(
            predicate: #Predicate { $0.id == id }
        )).first else { return }
        row.title = "다른 기기의 일정"
        row.updatedAt = Date()
        try writer.save()
        didChange = true
    }


    static func consumeSaveFailure() -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard !didFailSave,
              arguments.contains("--ui-testing"),
              arguments.contains("--ui-testing-event-save-failure-once")
        else {
            return false
        }
        didFailSave = true
        return true
    }
}
#endif

private struct MobileEventDateRangeEditor: View {
    @Binding var startDate: Date
    @Binding var endDate: Date
    var focusedField: FocusState<MobileEventEditorField?>.Binding
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var customDurationText = ""

    private var includedDayCount: Int {
        CalendarEventReuseRules.includedDayCount(from: startDate, through: endDate)
    }

    private var selectedPreset: MobileEventDurationPreset? {
        MobileEventDurationPreset(rawValue: includedDayCount)
    }

    private var customDuration: Int? {
        guard let duration = Int(customDurationText), duration > 0 else { return nil }
        return min(duration, 365)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if dynamicTypeSize.isAccessibilitySize {
                stackedDates
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        startDateField
                        endDateField
                    }
                    stackedDates
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("기간 선택")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 8)
                    Text("총 \(includedDayCount)일")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .accessibilityIdentifier("event-duration-summary")
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                        count: dynamicTypeSize.isAccessibilitySize ? 2 : 4), spacing: 8) {
                    ForEach(MobileEventDurationPreset.allCases) { preset in
                        Button {
                            applyPreset(preset)
                        } label: {
                            Text(preset.title)
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: PlanBaseControlMetrics.minimumTargetSize)
                                .foregroundStyle(selectedPreset == preset ? AppTheme.accent : AppTheme.primaryText)
                                .background(selectedPreset == preset ? AppTheme.selectedTab : AppTheme.input,
                                            in: RoundedRectangle(cornerRadius: 12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(selectedPreset == preset ? AppTheme.accent : AppTheme.border, lineWidth: 1)
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(selectedPreset == preset ? "선택됨" : "")
                        .accessibilityAddTraits(selectedPreset == preset ? .isSelected : [])
                        .accessibilityIdentifier("event-duration-\(preset.rawValue)")
                    }
                }

                HStack(spacing: 8) {
                    TextField("직접 입력", text: $customDurationText)
                        .keyboardType(.numberPad)
                        .focused(focusedField, equals: .duration)
                        .frame(maxWidth: .infinity, minHeight: PlanBaseControlMetrics.minimumTargetSize)
                        .accessibilityLabel("일정 기간, 일 단위")
                        .accessibilityIdentifier("event-custom-duration")
                        .onChange(of: customDurationText) {
                            customDurationText = sanitizedDurationText(customDurationText)
                        }
                    Text("일")
                        .foregroundStyle(AppTheme.secondaryText)
                    Button {
                        applyCustomDuration()
                    } label: {
                        Text("적용")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: PlanBaseControlMetrics.minimumTargetSize,
                                   minHeight: PlanBaseControlMetrics.minimumTargetSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(customDuration == nil ? AppTheme.secondaryText : AppTheme.accent)
                    .accessibilityIdentifier("event-apply-duration")
                    .disabled(customDuration == nil)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12).stroke(AppTheme.border, lineWidth: 1)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var stackedDates: some View {
        VStack(alignment: .leading, spacing: 16) {
            startDateField
            endDateField
        }
    }

    private var startDateField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("시작")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)
            DatePicker("시작", selection: $startDate, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                .frame(minHeight: PlanBaseControlMetrics.minimumTargetSize)
                .accessibilityIdentifier("event-start-date")
                .onChange(of: startDate) {
                    if endDate < startDate { endDate = startDate }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var endDateField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("종료")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.secondaryText)
            DatePicker("종료", selection: $endDate, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                .frame(minHeight: PlanBaseControlMetrics.minimumTargetSize)
                .accessibilityIdentifier("event-end-date")
                .onChange(of: endDate) {
                    if endDate < startDate { startDate = endDate }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func applyPreset(_ preset: MobileEventDurationPreset) {
        let normalizedStart = DayKey.startOfDay(for: startDate)
        startDate = normalizedStart
        endDate = DayKey.addingDays(preset.rawValue - 1, to: normalizedStart)
    }

    private func applyCustomDuration() {
        guard let customDuration else { return }
        let normalizedStart = DayKey.startOfDay(for: startDate)
        startDate = normalizedStart
        endDate = DayKey.addingDays(customDuration - 1, to: normalizedStart)
        customDurationText = String(customDuration)
        focusedField.wrappedValue = nil
    }

    private func sanitizedDurationText(_ value: String) -> String {
        let digits = value.filter(\.isNumber)
        guard digits.count > 3 else { return digits }
        return String(digits.prefix(3))
    }
}

private struct MobileEventColorSelector: View {
    @Binding var selection: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                colorGrid
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        ForEach(CalendarEventColor.allCases) { option in
                            colorButton(option)
                                .frame(width: PlanBaseControlMetrics.minimumTargetSize)
                        }
                    }
                    colorGrid
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var colorGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(CalendarEventColor.allCases) { option in
                colorButton(option)
            }
        }
    }

    private func colorButton(_ option: CalendarEventColor) -> some View {
        let selected = selection == option.rawValue
        return Button {
            selection = option.rawValue
        } label: {
            VStack(spacing: 8) {
                Circle()
                    .fill(option.color)
                    .frame(width: 30, height: 30)
                    .overlay {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(option.foregroundColor)
                        }
                    }
                    .padding(4)
                    .overlay {
                        Circle()
                            .stroke(selected ? AppTheme.primaryText : .clear, lineWidth: 2)
                    }
                Text(option.title)
                    .font(.caption)
                    .foregroundStyle(selected ? AppTheme.primaryText : AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: PlanBaseControlMetrics.minimumTargetSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.title)
        .accessibilityValue(selected ? "선택됨" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("event-color-\(option.rawValue)")
    }
}
#endif
