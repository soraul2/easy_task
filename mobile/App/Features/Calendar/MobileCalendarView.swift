#if os(iOS)
import PlanBaseCore
import SwiftData
import SwiftUI

private enum CalendarSheet: Identifiable {
    case addEvent(Date)
    case templates

    var id: String {
        switch self {
        case .addEvent(let date): "add-\(DayKey.key(for: date))"
        case .templates: "templates"
        }
    }
}

struct MobileCalendarView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var navigationDate: Date?
    var onOpenBoardDate: (Date) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var modelContext
    @State private var pendingTemplateItemCount = 0

    @State private var visibleMonth = DayKey.startOfMonth(for: Date())
    @State private var selectedDate = DayKey.startOfDay(for: Date())
    @State private var sheet: CalendarSheet?
    @State private var compactColumn: NavigationSplitViewColumn = .sidebar
    @State private var placementTemplate: TaskTemplate?
    @State private var placementDrafts: [TemplateTaskDraft] = []
    @State private var placementHasEditedDrafts = false
    @State private var showsPlacementDiscardConfirmation = false
    @State private var placementDayKeys: Set<String> = []
    @State private var placementMessage: String?
    @State private var calendarNotice: String?
    @State private var calendarNoticeToken = UUID()
    @State private var pendingEditorNotice: String?
    @State private var placementSummary = TemplateApplicationSummary(totalCount: 0, newCount: 0)
    @State private var showingTemplateApplyConfirmation = false
    @State private var showingPlacementTemplateDeleteConfirmation = false
    @State private var pendingPlacementTemplateDeletion: TaskTemplate?

    var body: some View {
        MobileAdaptiveSplitView(compactColumn: $compactColumn, sidebarIdealWidth: 480) {
            VStack(spacing: 6) {
                CalendarHeader(
                    visibleMonth: visibleMonth,
                    onNavigate: navigate,
                    showsActions: placementTemplate == nil,
                    onShowTemplates: { sheet = .templates },
                    onAddEvent: { sheet = .addEvent(selectedDate) }
                )
                if let placementTemplate {
                    CalendarTemplatePlacementStatus(
                        templateName: placementTemplate.name,
                        selectedCount: placementDayKeys.count,
                        taskCount: placementSummary.newCount,
                        message: placementMessage
                    )
                }
                monthGrid
            }
            .padding(.top, 4)
            .background(AppTheme.background.ignoresSafeArea())
            .overlay(alignment: .bottom) {
                if let calendarNotice {
                    CalendarNoticeBanner(message: calendarNotice)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: calendarNotice)
            .navigationTitle(placementTemplate == nil ? "" : "날짜 선택")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if placementTemplate != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("취소") {
                            if placementHasEditedDrafts || !placementDayKeys.isEmpty {
                                showsPlacementDiscardConfirmation = true
                            } else {
                                cancelTemplatePlacement()
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(placementSummary.duplicateCount > 0 ? "추가 옵션" : "\(placementSummary.newCount)개 추가") {
                            requestTemplatePlacementConfirmation()
                        }
                        .disabled(placementDayKeys.isEmpty || validPlacementDrafts.isEmpty)
                        .accessibilityIdentifier("template-calendar-add")
                    }
                }
            }
            .toolbar(placementTemplate == nil ? .hidden : .visible, for: .navigationBar)
            .planBaseDiscardConfirmation(
                isPresented: $showsPlacementDiscardConfirmation,
                hasUnsavedChanges: placementTemplate != nil && (placementHasEditedDrafts || !placementDayKeys.isEmpty),
                message: "선택한 날짜와 이번 배치를 위해 수정한 작업 내용이 사라집니다.",
                onDiscard: cancelTemplatePlacement
            )
            .sheet(item: $sheet, onDismiss: showPendingEditorNotice) { sheet in
                Group {
                    switch sheet {
                    case .addEvent(let date):
                        MobileEventEditorSheet(
                            initialDate: date,
                            onComplete: { pendingEditorNotice = $0 }
                        )
                    case .templates:
                        MobileTemplatePlacementSheet(
                            onStartPlacement: startTemplatePlacement
                        )
                    }
                }
                .environment(\.dynamicTypeSize, dynamicTypeSize)
            }
            .onChange(of: placementDayKeys) { refreshPlacementSummary() }
            .alert("추가할 작업을 선택하세요", isPresented: $showingTemplateApplyConfirmation) {
                if placementSummary.newCount > 0 {
                    Button("새 작업 \(placementSummary.newCount)개만 추가") { applyTemplatePlacement() }
                }
                Button("전체 \(placementSummary.totalCount)개 다시 추가") { applyTemplatePlacement(skipDuplicates: false) }
                Button("취소", role: .cancel) {}
            } message: {
                Text("선택한 \(placementDayKeys.count)일에 같은 제목의 작업이 \(placementSummary.duplicateCount)개 있어요. 기존 작업은 유지됩니다.")
            }
            .alert("작업 묶음을 삭제할까요?", isPresented: $showingPlacementTemplateDeleteConfirmation, presenting: pendingPlacementTemplateDeletion) { template in
                Button("취소", role: .cancel) {
                    pendingPlacementTemplateDeletion = nil
                }
                Button("삭제", role: .destructive) {
                    deletePlacementTemplate(template)
                }
            } message: { template in
                Text("\"\(template.name)\" 작업 묶음과 저장된 작업 \(pendingTemplateItemCount)개를 삭제합니다. 이미 보드에 추가된 작업은 삭제되지 않습니다.")
            }
        } detail: {
            MobileCalendarDayQueryHost(
                dayKey: DayKey.key(for: selectedDate),
                date: selectedDate,
                onOpenBoard: { onOpenBoardDate(selectedDate) },
                onClose: { compactColumn = .sidebar }
            )
            .accessibilityIdentifier("calendar-day-detail")
        }
        .onAppear { consumeNavigationDateIfNeeded() }
        .onChange(of: navigationDate) { consumeNavigationDateIfNeeded() }
    }

    private var monthGrid: some View {
        GeometryReader { proxy in
            let headerHeight: CGFloat = dynamicTypeSize.isAccessibilitySize ? 38 : 28
            let viewport = CGSize(width: proxy.size.width, height: max(0, proxy.size.height - headerHeight))
            VStack(spacing: 0) {
                CalendarWeekdayHeader()
                    .frame(height: headerHeight)
                CalendarMonthPager(month: visibleMonth, viewport: viewport, onNavigate: navigate) { month in
                    MobileCalendarMonthPage(
                        month: month,
                        viewport: viewport,
                        selectedDate: month == visibleMonth ? selectedDate : month,
                        placementDayKeys: placementTemplate == nil ? nil : placementDayKeys,
                        onSelect: selectDay
                    )
                }
            }
            .overlay {
                Rectangle().stroke(AppTheme.border.opacity(0.62), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
    }

    private func navigate(to date: Date) {
        visibleMonth = DayKey.startOfMonth(for: date)
        selectedDate = DayKey.startOfDay(for: date)
    }

    private func selectDay(_ date: Date) {
        let day = DayKey.startOfDay(for: date)
        selectedDate = day
        if placementTemplate == nil {
            compactColumn = .detail
        } else {
            togglePlacementDate(day)
        }
    }

    private var validPlacementDrafts: [TemplateTaskDraft] {
        placementDrafts.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func startTemplatePlacement(_ template: TaskTemplate, drafts: [TemplateTaskDraft]) {
        compactColumn = .sidebar
        placementTemplate = template
        placementDrafts = drafts
        let storedDrafts = try? TemplateEditingService.snapshot(id: template.id, in: modelContext).drafts
        placementHasEditedDrafts = storedDrafts == nil || drafts != storedDrafts
        placementDayKeys = []
        placementMessage = nil
    }

    private func cancelTemplatePlacement() {
        placementTemplate = nil
        placementDrafts = []
        placementHasEditedDrafts = false
        placementDayKeys = []
        placementMessage = nil
        showingTemplateApplyConfirmation = false
        showingPlacementTemplateDeleteConfirmation = false
        pendingPlacementTemplateDeletion = nil
    }

    private func togglePlacementDate(_ date: Date) {
        let key = DayKey.key(for: date)
        if placementDayKeys.contains(key) {
            placementDayKeys.remove(key)
        } else {
            placementDayKeys.insert(key)
        }
        placementMessage = nil
    }

    private func requestTemplatePlacementConfirmation() {
        guard placementTemplate != nil else { return }
        guard !validPlacementDrafts.isEmpty else {
            placementMessage = "적용할 작업을 남겨두세요"
            return
        }
        guard !placementDayKeys.isEmpty else {
            placementMessage = "날짜를 선택하세요"
            return
        }
        guard refreshPlacementSummary() else { return }
        if placementSummary.duplicateCount > 0 { showingTemplateApplyConfirmation = true }
        else { applyTemplatePlacement() }
    }

    @discardableResult
    private func refreshPlacementSummary() -> Bool {
        do {
            let tasks = try placementDayKeys.sorted().flatMap { key in
                try BoundedQueryService.tasks(from: key, through: key, in: modelContext)
            }
            placementSummary = TemplateApplicationRules.summary(drafts: validPlacementDrafts,
                dates: placementDayKeys.compactMap(DayKey.date(from:)), tasks: tasks)
            placementMessage = placementDayKeys.isEmpty ? "추가할 날짜를 선택하세요" :
                "\(placementDayKeys.count)일에 작업 \(placementSummary.newCount)개 추가" +
                (placementSummary.duplicateCount > 0 ? " · 같은 제목 \(placementSummary.duplicateCount)개 있음" : "")
            return true
        } catch {
            placementMessage = "작업 수를 확인하지 못했어요. 추가 버튼을 눌러 다시 확인해 주세요."
            return false
        }
    }

    private func applyTemplatePlacement(skipDuplicates: Bool = true) {
        guard let placementTemplate else { return }
        do {
            _ = try TemplateEditingService.snapshot(id: placementTemplate.id, in: modelContext)
            let createdCount = try PersistenceCommandService.perform(in: modelContext) {
                let existingTasks = try placementDayKeys.sorted().flatMap { dayKey in
                    try BoundedQueryService.tasks(
                        from: dayKey,
                        through: dayKey,
                        in: modelContext
                    )
                }
                return TemplateService.applyTemplate(
                    placementTemplate,
                    drafts: validPlacementDrafts,
                    selectedDates: placementDayKeys.sorted().compactMap(DayKey.date(from:)),
                    existingTasks: existingTasks,
                    in: modelContext,
                    skipDuplicateTitles: skipDuplicates
                )
            }
            guard createdCount > 0 else {
                placementMessage = "추가할 새 작업이 없어요"
                return
            }

            let selectedDayCount = placementDayKeys.count
            cancelTemplatePlacement()
            showCalendarNotice("\"\(placementTemplate.name)\" 작업 묶음으로 \(createdCount)개 작업을 \(selectedDayCount)일에 배치했어요")
        } catch {
            placementMessage = "작업 묶음을 적용하지 못했어요"
        }
    }

    private func templateItems(for template: TaskTemplate) throws -> [TaskTemplateItem] {
        let templateID = template.id
        return try modelContext.fetch(FetchDescriptor<TaskTemplateItem>(
            predicate: #Predicate { $0.templateId == templateID }
        ))
    }

    private func requestPlacementTemplateDeletion(_ template: TaskTemplate) {
        do {
            let items = try templateItems(for: template)
            pendingTemplateItemCount = TemplateListRules.itemsForTemplate(template, in: items).count
            pendingPlacementTemplateDeletion = template
            showingPlacementTemplateDeleteConfirmation = true
        } catch {
            placementMessage = "작업 묶음을 불러오지 못했어요"
        }
    }

    private func deletePlacementTemplate(_ template: TaskTemplate) {
        let templateName = template.name
        do {
            let deletedItemCount = try PersistenceCommandService.perform(in: modelContext) {
                TemplateService.deleteTemplate(
                    template,
                    items: try templateItems(for: template),
                    in: modelContext
                )
            }
            cancelTemplatePlacement()
            showCalendarNotice("\"\(templateName)\" 작업 묶음과 작업 \(deletedItemCount)개를 삭제했어요")
        } catch {
            placementMessage = "작업 묶음을 삭제하지 못했어요"
        }
    }

    private func showPendingEditorNotice() {
        guard let message = pendingEditorNotice else { return }
        pendingEditorNotice = nil
        showCalendarNotice(message)
    }

    private func showCalendarNotice(_ message: String) {
        let token = UUID()
        calendarNoticeToken = token
        calendarNotice = message

        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            guard calendarNoticeToken == token else { return }
            calendarNotice = nil
        }
    }

    private func consumeNavigationDateIfNeeded() {
        guard let navigationDate else { return }
        if placementTemplate != nil {
            cancelTemplatePlacement()
        }
        navigate(to: navigationDate)
        compactColumn = .detail
        self.navigationDate = nil
    }
}

// Each page keeps the bounded query for its own 5 or 6 weeks. The incoming
// page retains the same SwiftUI identity when it becomes the current month.
private struct MobileCalendarMonthPage: View {
    @ScaledMetric(relativeTo: .caption2) private var eventFontSize: CGFloat = 11
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var modelContext
    @State private var events: [CalendarEvent] = []
    @State private var templatePlacements: [TemplatePlacement] = []

    let month: Date
    let viewport: CGSize
    let selectedDate: Date
    let placementDayKeys: Set<String>?
    let onSelect: (Date) -> Void

    private static let specialDayStore = SpecialDayStore.load()

    var body: some View {
        let dates = DayKey.adaptiveMonthGridDates(for: month)
        let startDayKey = DayKey.key(for: dates.first ?? month)
        let endDayKey = DayKey.key(for: dates.last ?? month)
        let selectedDayKey = DayKey.key(for: selectedDate)
        let rowCount = max(1, dates.count / 7)
        let isPlacementMode = placementDayKeys != nil
        let activeEvents = isPlacementMode ? [] : events.filter { $0.modelContext != nil && $0.supersededAt == nil }
        let cellCounts = CalendarMonthCountProjection.make(
            dates: dates,
            events: activeEvents,
            templatePlacements: isPlacementMode ? [] : templatePlacements.filter { $0.modelContext != nil }
        )
        let usesGraphicEventBars = dynamicTypeSize.isAccessibilitySize
        let gridHeight = max(
            viewport.height,
            CGFloat(rowCount) * 54
        )
        let needsVerticalScroll = gridHeight > viewport.height
        let cellHeight = gridHeight / CGFloat(rowCount)
        let cellWidth = viewport.width / 7
        let eventTopInset = usesGraphicEventBars
            ? min(max(cellHeight * 0.24, 40), 46)
            : min(max(cellHeight * 0.24, 26), 34)
        let laneHeight: CGFloat = usesGraphicEventBars ? 8
            : max(18, CalendarEventTitleMetrics.lineHeight(fontSize: eventFontSize) + 4)
        let barHeight: CGFloat = usesGraphicEventBars ? 6 : laneHeight - 1
        let maxEventLanes = max(
            1,
            min(
                usesGraphicEventBars ? 5 : 4,
                Int((cellHeight - eventTopInset - 5) / laneHeight)
            )
        )
        let eventsByRenderID = Dictionary(
            activeEvents.map { ($0.instanceID, $0) },
            uniquingKeysWith: { current, _ in current }
        )
        let layout = CalendarEventGridLayout.make(
            items: activeEvents.map {
                CalendarEventGridLayoutItem(
                    renderID: $0.instanceID,
                    eventID: $0.id,
                    title: $0.title,
                    startDayKey: $0.startDayKey,
                    endDayKey: $0.endDayKey,
                    updatedAt: $0.updatedAt
                )
            },
            dates: dates,
            visibleMonth: month,
            maximumLanes: maxEventLanes,
            expandedTitleRenderIDs: usesGraphicEventBars ? [] : Set(activeEvents.filter {
                $0.startDayKey == $0.endDayKey
                    && CalendarEventTitleMetrics.needsTwoLines(
                        $0.title, width: cellWidth - 4, fontSize: eventFontSize
                    )
            }.map(\.instanceID))
        )

        ScrollView(.vertical) {
            ZStack(alignment: .topLeading) {
                // The whole month is at most 42 cells. Lay out every week at its
                // final height so a five-to-six-week change or a split-view resize
                // cannot shift the first row relative to the weekday header.
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(0..<rowCount, id: \.self) { week in
                        GridRow {
                            ForEach(0..<7) { column in
                                let date = dates[week * 7 + column]
                                let dayKey = DayKey.key(for: date)
                                MobileMonthDayCell(
                                    date: date,
                                    visibleMonth: month,
                                    isSelected: !isPlacementMode && dayKey == selectedDayKey,
                                    isPlacementSelected: placementDayKeys?.contains(dayKey) == true,
                                    eventCount: cellCounts.eventCount(onDayKey: dayKey),
                                    templatePlacementCount: cellCounts.placementCount(onDayKey: dayKey),
                                    hiddenEventCount: isPlacementMode
                                        ? 0
                                        : layout.hiddenEventCountByDayKey[dayKey] ?? 0,
                                    // The 40pt accessibility date badge and count fit side by side in wide cells.
                                    showsInlineOverflowCount: !usesGraphicEventBars || cellWidth >= 72,
                                    specialDays: Self.specialDayStore.days(on: dayKey),
                                    showsTrailingDivider: column < 6,
                                    showsBottomDivider: week < rowCount - 1
                                )
                                .frame(width: cellWidth, height: cellHeight)
                                .onTapGesture { onSelect(date) }
                            }
                        }
                    }
                }

                ForEach(layout.segments) { segment in
                    if let event = eventsByRenderID[segment.renderID] {
                        MobileCalendarEventSpanBar(
                            event: event,
                            visibleDaySpan: segment.span,
                            isDimmed: segment.isDimmed,
                            usesGraphicStyle: usesGraphicEventBars,
                            titleLineCount: segment.laneSpan,
                            fontSize: eventFontSize
                        )
                        .frame(width: max(cellWidth * CGFloat(segment.span), 24),
                               height: barHeight + CGFloat(segment.laneSpan - 1) * laneHeight)
                        .offset(
                            x: cellWidth * CGFloat(segment.startColumn),
                            y: CGFloat(segment.weekIndex) * cellHeight + eventTopInset + CGFloat(segment.lane) * laneHeight
                        )
                        .allowsHitTesting(false)
                    }
                }
            }
            .frame(width: viewport.width, height: gridHeight, alignment: .topLeading)
        }
        .contentMargins(.bottom, needsVerticalScroll ? MobileLayout.bottomTabClearance : 0, for: .scrollContent)
        .accessibilityIdentifier("calendar-month-scroll")
        .scrollDisabled(!needsVerticalScroll)
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .refreshVisibleData(
            key: "\(startDayKey):\(endDayKey):\(isPlacementMode)", domains: [.calendar, .tasks, .templates]
        ) {
            // Choosing dates only needs the selection set. On exit, refresh
            // the same page to include the newly created placements.
            guard !isPlacementMode else { return }
            let newEvents = try BoundedQueryService.events(
                overlappingStartDayKey: startDayKey, endDayKey: endDayKey,
                in: modelContext)
            let placements = try modelContext.fetch(BoundedQueryService.templatePlacementsDescriptor(
                from: startDayKey, through: endDayKey
            ))
            events = newEvents
            templatePlacements = placements
        }
    }
}
#endif
