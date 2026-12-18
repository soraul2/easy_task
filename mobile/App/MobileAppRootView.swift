#if os(iOS)
import Combine
import Foundation
import PlanBaseCore
import SwiftData
import SwiftUI
import UIKit

private enum MobileTab: String, CaseIterable, Identifiable {
    case board
    case calendar
    case archive
    case memo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .board: "칸반"
        case .calendar: "캘린더"
        case .archive: "기록"
        case .memo: "메모"
        }
    }

    var symbol: String {
        switch self {
        case .board: "rectangle.3.group"
        case .calendar: "calendar"
        case .archive: "book.pages"
        case .memo: "note.text"
        }
    }
}

struct MobileAppRootView: View {
    var hasCompletedBootstrap = false
    var bootstrapImageMigrationReport: LegacyDiaryAttachmentMigrationReport? = nil
    var takePendingBootstrapImport: () -> CloudKitSyncEventSummary? = { nil }
    var startupOpenURLRevision = 0
    var takePendingStartupOpenURLs: (() -> [URL])? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var selectedTab: MobileTab = .board
    @State private var archiveState = ArchiveScreenState()
    @State private var selectedBoardDate = DayKey.startOfDay(for: Date())
    @State private var boardActionRequest: MobileBoardActionRequest?
    @State private var calendarNavigationDate: Date?
    @State private var activeDayKey = DayKey.today
    @State private var selectedBoardDayKey = DayKey.today
    @State private var isFollowingToday = true
    @State private var isWidgetSnapshotPublisherReady = false
    @State private var showingSyncStatus = false
    @State private var showingThemePicker = false
    @State private var showingFocusMode = false
    @State private var initialFocusTaskID: UUID?
    @State private var syncMonitor = CloudKitSyncMonitor()
    @State private var textInputActivity = MobileTextInputActivity()
    @State private var importReconciliationCoordinator: CloudKitImportReconciliationCoordinator?
    @State private var activityImportCoordinator: TaskActivityImportCoordinator?
    @State private var widgetImportRevision = 0
#if DEBUG
    @State private var typingSyncAuditScheduled = false
    @State private var typingSyncAuditReceived = 0
    @State private var typingSyncAuditCompleted = 0
#endif
    @State private var themePreferences = ThemePreferenceStore.shared
    @AppStorage(AppTheme.storageKey) private var selectedThemeID = AppThemePreset.defaultID
    @AppStorage(MobileCloudKitSyncUI.showsWarningBannerKey)
    private var showsSyncWarningBanner = true

    private var cloudKitEnabled: Bool {
#if DEBUG
        if PlanBaseLaunchEnvironment.isUITesting { return false }
#endif
        return PlanBaseContainerFactory.runtimeAppStoreMode.usesCloudKit
    }

    private var preferredThemeColorScheme: ColorScheme {
        AppThemePreset.preset(for: selectedThemeID).preferredColorScheme
    }

    private var focusLauncher: some View {
        FocusModeLauncher {
            initialFocusTaskID = nil
            showingFocusMode = true
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var cloudKitWarning: some View {
        if cloudKitEnabled,
           showsSyncWarningBanner,
           let errorDescription = syncMonitor.lastErrorDescription {
            HStack(spacing: 4) {
                Button {
                    showingSyncStatus = true
                } label: {
                    Label(errorDescription, systemImage: "exclamationmark.icloud")
                        .font(.caption.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.leading, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityHint("iCloud 상태 상세 보기")

                Button {
                    showsSyncWarningBanner = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("iCloud 경고 배너 숨기기")
            }
            .foregroundStyle(AppTheme.primaryText)
            .background(AppTheme.input)
            .overlay(alignment: .bottom) {
                Rectangle().fill(AppTheme.border).frame(height: 1)
            }
        }
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            MobileBoardView(
                selectedDate: $selectedBoardDate,
                actionRequest: $boardActionRequest,
                onStartFocus: presentFocusMode,
                onShowTheme: { showingThemePicker = true }
            )
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { focusLauncher }
            .tabItem {
                Label(MobileTab.board.title, systemImage: MobileTab.board.symbol)
            }
            .tag(MobileTab.board)
            .environment(\.planBaseContentIsActive, selectedTab == .board)

            MobileCalendarView(
                navigationDate: $calendarNavigationDate,
                onOpenBoardDate: { date in
                    selectedBoardDate = date
                    selectedTab = .board
                },
                onShowTheme: { showingThemePicker = true }
            )
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { focusLauncher }
            .tabItem {
                Label(MobileTab.calendar.title, systemImage: MobileTab.calendar.symbol)
            }
            .tag(MobileTab.calendar)
            .environment(\.planBaseContentIsActive, selectedTab == .calendar)

            MobileArchiveView(
                state: archiveState,
                onOpenBoardDate: { date in
                    selectedBoardDate = date
                    selectedTab = .board
                },
                onShowTheme: { showingThemePicker = true }
            )
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { focusLauncher }
            .tabItem {
                Label(MobileTab.archive.title, systemImage: MobileTab.archive.symbol)
            }
            .tag(MobileTab.archive)
            .environment(\.planBaseContentIsActive, selectedTab == .archive)

            MobileMemoView(onShowTheme: { showingThemePicker = true })
                .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { focusLauncher }
                .tabItem {
                    Label(MobileTab.memo.title, systemImage: MobileTab.memo.symbol)
                }
                .tag(MobileTab.memo)
                .environment(\.planBaseContentIsActive, selectedTab == .memo)
        }
    }

    var body: some View {
        // Reserve actual space above the tab controller. An inset on TabView
        // can cover the navigation header when a task sheet is dismissed.
        VStack(spacing: 0) {
            cloudKitWarning
            ReminderStatusView()
            tabs
        }
        .tint(AppTheme.accent)
        #if DEBUG
        .modifier(MobileAdaptiveLayoutTestModifier())
        .overlay(alignment: .topLeading) {
            if PlanBaseLaunchEnvironment.isUITesting,
               ProcessInfo.processInfo.arguments.contains("--ui-testing-live-card-audit") {
                TaskLiveActivityAuditView()
            }
        }
        #endif
        .background(AppTheme.background)
        .background {
            if isWidgetSnapshotPublisherReady {
                CalendarWidgetSnapshotPublisher(importRevision: widgetImportRevision) { error in
                    if error as? CalendarWidgetSnapshotStore.StoreError == .appGroupContainerUnavailable {
                        syncMonitor.recordIssue("위젯 일정 공유 권한을 사용할 수 없습니다. 앱 빌드 권한을 확인해 주세요.")
                    } else {
                        print("위젯 데이터를 갱신하지 못했습니다.")
                    }
                }
            }
        }
        .toolbarBackground(AppTheme.floatingBar, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .preferredColorScheme(preferredThemeColorScheme)
        .environment(syncMonitor)
        .environment(\.planBaseDefersDataRefresh, textInputActivity.isEditing)
#if DEBUG
        .overlay(alignment: .topTrailing) {
            if let fixture = ReminderSchedulingFixture.shared {
                VStack(alignment: .trailing) {
                    Text(verbatim: fixture.audit)
                        .font(.system(size: 8))
                        .accessibilityIdentifier("reminder-schedule-audit")
                        .allowsHitTesting(false)
                    if fixture.scenario == .replacement, TaskNotificationScheduler.shared.report.isClear {
                        Button("시간대 변경 검사") { fixture.changeSchedulingZone() }
                            .font(.caption2)
                            .accessibilityIdentifier("reminder-zone-change")
                    }
                }
            } else if usesTypingSyncAudit {
                Text(verbatim: "editing=\(textInputActivity.isEditing) imports=\(typingSyncAuditCompleted) received=\(typingSyncAuditReceived)")
                    .font(.system(size: 8))
                    .accessibilityIdentifier("typing-sync-audit-status")
                    .allowsHitTesting(false)
            }
        }
#endif
        .task {
            start()
            if let summary = takePendingBootstrapImport() {
                handleCloudKitSummary(summary)
            }
            handlePendingStartupOpenURLs()
            if cloudKitEnabled {
                await syncMonitor.refreshAccountStatus()
            }
            await TaskNotificationScheduler.shared.reconcile(context: modelContext)
            await FocusNotificationScheduler.shared.reconcile()
            await TaskLiveActivityCoordinator.shared.reconcile(context: modelContext)
            handlePendingNotificationRoute()
            await handlePendingFocusNotificationRoutes()
        }
        .onChange(of: textInputActivity.isEditing) { _, _ in
#if DEBUG
            scheduleTypingSyncAuditIfNeeded()
#endif
        }
        .onChange(of: selectedTab) {
            persistArchiveIfNeeded()
        }
        .onChange(of: startupOpenURLRevision) {
            handlePendingStartupOpenURLs()
        }
        .onChange(of: selectedBoardDate) { _, newDate in
            selectedBoardDayKey = DayKey.key(for: newDate)
            isFollowingToday = selectedBoardDayKey == activeDayKey
        }
        .onChange(of: selectedThemeID) {
            AppTheme.activate(selectedThemeID, colorScheme: colorScheme)
            Swift.Task {
                await TaskLiveActivityCoordinator.shared.reconcile(context: modelContext)
            }
        }
        .onChange(of: scenePhase) {
            textInputActivity.sceneIsActive = scenePhase == .active
            guard scenePhase == .active else { return }
            let syncedThemeID = themePreferences.refreshFromCloud()
            if syncedThemeID != selectedThemeID {
                selectedThemeID = syncedThemeID
            }
            refreshCurrentDay()
            Swift.Task {
                if cloudKitEnabled {
                    await syncMonitor.refreshAccountStatus()
                }
                await TaskNotificationScheduler.shared.reconcile(context: modelContext)
                await FocusNotificationScheduler.shared.reconcile()
                await TaskLiveActivityCoordinator.shared.reconcile(context: modelContext)
                handlePendingNotificationRoute()
                await handlePendingFocusNotificationRoutes()
            }
        }
        .onChange(of: colorScheme) {
            AppTheme.activate(selectedThemeID, colorScheme: colorScheme)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: CloudKitSyncService.eventChangedNotification
        )) { notification in
            handleCloudKitEvent(notification)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSUbiquitousKeyValueStore.didChangeExternallyNotification
        )) { notification in
            let keys = notification.userInfo?[
                NSUbiquitousKeyValueStoreChangedKeysKey
            ] as? [String]
            let syncedThemeID = themePreferences.applyCloudChanges(changedKeys: keys)
            if syncedThemeID != selectedThemeID {
                selectedThemeID = syncedThemeID
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshCurrentDay()
            reconcileTaskNotifications()
            reconcileLiveActivity()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            refreshCurrentDay()
            reconcileTaskNotifications()
            reconcileLiveActivity()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: PersistenceCommandService.dataChangedNotification
        )) { notification in
            guard PersistenceCommandService.affects(.tasks, in: notification) else { return }
            reconcileTaskNotifications()
            reconcileLiveActivity()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: FocusActiveSessionStore.didChangeNotification
        )) { _ in
            Swift.Task {
#if DEBUG
                if PlanBaseLaunchEnvironment.isUITesting {
                    if ReminderSchedulingFixture.focus != nil {
                        await FocusNotificationScheduler.shared.reconcile()
                    }
                    return
                }
#endif
                if await TaskNotificationScheduler.shared.authorizationState() == .notDetermined {
                    _ = await TaskNotificationScheduler.shared.requestAuthorization()
                }
                await FocusNotificationScheduler.shared.reconcile()
            }
            reconcileLiveActivity()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: FocusNotificationRouteStore.didReceiveRoute
        )) { _ in
            Swift.Task {
                await handlePendingFocusNotificationRoutes()
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: TaskNotificationRouteStore.didReceiveRoute
        )) { _ in
            handlePendingNotificationRoute()
        }
        .onOpenURL { url in
            // App-managed roots consume the shared buffer; standalone roots
            // retain their existing direct URL handler.
            if case nil = takePendingStartupOpenURLs { handleDeepLink(url) }
        }
        .sheet(isPresented: $showingSyncStatus) {
            MobileCloudKitSyncStatusSheet(monitor: syncMonitor)
                .environment(\.dynamicTypeSize, dynamicTypeSize)
        }
        .sheet(isPresented: $showingThemePicker) {
            MobileThemePickerSheet(selectedThemeID: $selectedThemeID)
                .environment(\.dynamicTypeSize, dynamicTypeSize)
        }
        .fullScreenCover(
            isPresented: $showingFocusMode,
            onDismiss: { initialFocusTaskID = nil }
        ) {
            FocusModeView(initialTaskID: initialFocusTaskID) {
                Swift.Task {
                    await TaskLiveActivityCoordinator.shared.reconcile(context: modelContext, explicitStart: true)
                }
            }
                .environment(\.dynamicTypeSize, dynamicTypeSize)
#if DEBUG
                .overlay(alignment: .topTrailing) {
                    if let fixture = ReminderSchedulingFixture.focus {
                        Text(verbatim: fixture.focusAudit)
                            .font(.caption2)
                            .accessibilityIdentifier("focus-notification-audit")
                            .allowsHitTesting(false)
                    }
                }
#endif
        }
    }

    private func presentFocusMode(taskID: UUID) {
        FocusModeSelectionRequest.post(taskID: taskID)
        initialFocusTaskID = taskID
        showingFocusMode = true
    }

    private func start() {
        textInputActivity.start()
        prepareActivityImportCoordinatorIfNeeded()
        defer {
            // Widget publication is best-effort and must not remain disabled when
            // an unrelated startup reconciliation or migration fails.
            isWidgetSnapshotPublisherReady = true
        }
        let migratedThemeID = AppTheme.migrateStoredDefaultIfNeeded(selectedThemeID)
        if migratedThemeID != selectedThemeID {
            selectedThemeID = migratedThemeID
        }
        var syncedThemeID = themePreferences.start(
            syncsWithICloud: themePreferenceCloudSyncEnabled
        )
#if DEBUG
        if let themeFixtureID = PlanBaseLaunchEnvironment.themeFixtureID {
            syncedThemeID = themeFixtureID
            themePreferences.setSelectedThemeID(syncedThemeID)
        }
#endif
        if syncedThemeID != selectedThemeID {
            selectedThemeID = syncedThemeID
        }
        AppTheme.activate(syncedThemeID, colorScheme: colorScheme)
        do {
            if !hasCompletedBootstrap {
                try PersistenceCommandService.perform(in: modelContext) {
                    _ = try DataIntegrityService.reconcile(
                        context: modelContext,
                        saveChanges: false
                    )
                }
            }
            let migration: LegacyDiaryAttachmentMigrationReport
            if let bootstrapImageMigrationReport {
                migration = bootstrapImageMigrationReport
            } else {
                migration = try LegacyDiaryAttachmentMigrationService.migrateIfNeeded(
                    context: modelContext,
                    appSupportFolder: MobileImageStorage.appSupportFolder
                )
            }
            if !migration.missingFileNames.isEmpty ||
                !migration.rejectedFileNames.isEmpty ||
                !migration.deferredFileNames.isEmpty {
                syncMonitor.recordIssue(
                    "이전 회고 이미지 정리가 필요합니다. " +
                        "누락 \(migration.missingFileNames.count)개, " +
                        "거부 \(migration.rejectedFileNames.count)개, " +
                        "보류 \(migration.deferredFileNames.count)개"
                )
            }
            try PersistenceCommandService.perform(in: modelContext) {
                try seedLiveActivityDurationFixtureIfNeeded()
                try seedDemoDataIfNeeded()
                try seedReminderCompletionFixturesIfNeeded()
                try seedEventHistoryFixturesIfNeeded()
                try seedReviewImageFixturesIfNeeded()
                try archiveTasksIfNeeded()
            }
        } catch {
            syncMonitor.recordStartupFailure(error)
        }
    }

    private var themePreferenceCloudSyncEnabled: Bool {
#if DEBUG
        !PlanBaseLaunchEnvironment.isUITesting
#else
        true
#endif
    }

    private func seedDemoDataIfNeeded() throws {
#if DEBUG
        if PlanBaseLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-discovery-fixtures") { return }
        if PlanBaseLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-performance") { return }
        if PlanBaseLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-daily-activity-fixtures") {
            try DailyActivityPreviewFixtures.seed(in: modelContext)
            if PlanBaseLaunchEnvironment.usesTaskRecordEdgeFixtures {
                try DailyActivityPreviewFixtures.seedTaskRecordEdgeCases(
                    in: modelContext
                )
            }
            return
        }
#endif
        guard !PlanBaseLaunchEnvironment.usesEmptyBoardFixture else { return }
        let policy = SeedPolicy.appStartup(
            cloudKitEnabled: cloudKitEnabled &&
                !PlanBaseLaunchEnvironment.isUITesting
        )
        guard case .demo = policy else { return }

        let tasks = try modelContext.fetch(FetchDescriptor<TodoTask>())
        let events = try modelContext.fetch(FetchDescriptor<CalendarEvent>())
        let templates = try modelContext.fetch(FetchDescriptor<TaskTemplate>())
        let reviews = try modelContext.fetch(FetchDescriptor<DailyReview>())
        SeedService.seedIfNeeded(
            context: modelContext,
            tasks: tasks,
            events: events,
            templates: templates,
            reviews: reviews,
            policy: policy
        )
    }

    private func seedLiveActivityDurationFixtureIfNeeded() throws {
#if DEBUG
        guard PlanBaseLaunchEnvironment.usesLiveActivityDurationFixture
                || PlanBaseLaunchEnvironment.usesLiveActivityTwoDoingFixture
                || PlanBaseLaunchEnvironment.usesLiveTimerAudit else { return }
        let fixtureTitle = "Live Activity 7시간 숫자 타이머 검증"
        let existing = try modelContext.fetch(FetchDescriptor<TodoTask>())
        guard !existing.contains(where: { $0.title == fixtureTitle }) else { return }

        let now = Date()
        let task = TodoTask(
            title: fixtureTitle,
            plannedAt: DayKey.startOfDay(for: now),
            order: 100
        )
        modelContext.insert(task)
        let nextTask = TodoTask(
            title: "다음 작업 전환 검증",
            plannedAt: DayKey.startOfDay(for: now),
            order: 200
        )
        modelContext.insert(nextTask)
        let arguments = ProcessInfo.processInfo.arguments
        let auditElapsed = arguments.first { $0.hasPrefix("--ui-testing-live-timer-elapsed=") }
            .flatMap { Double($0.split(separator: "=").last ?? "") }
        let elapsed = PlanBaseLaunchEnvironment.usesLiveTimerAudit
            ? min(360_000, max(0, auditElapsed?.isFinite == true ? auditElapsed! : 120)) : 26_494
        try TaskLifecycleService.applyStatus(
            .doing,
            to: task,
            in: modelContext,
            now: now.addingTimeInterval(-elapsed)
        )
        if PlanBaseLaunchEnvironment.usesLiveTimerAudit {
            if arguments.contains("--ui-testing-live-timer-mode=focus") {
                _ = try FocusSessionService.beginFocus(taskID: task.id, focusSeconds: 300,
                                                       now: now, in: modelContext)
            } else if arguments.contains("--ui-testing-live-timer-mode=break") {
                _ = try FocusSessionService.beginBreak(taskID: task.id, taskTitle: task.title,
                                                       breakSeconds: 180, now: now)
            }
        }
        if PlanBaseLaunchEnvironment.usesLiveActivityTwoDoingFixture {
            try TaskLifecycleService.applyStatus(
                .doing,
                to: nextTask,
                in: modelContext,
                now: now.addingTimeInterval(-1_234)
            )
        }
#endif
    }

    private func seedReminderCompletionFixturesIfNeeded() throws {
#if DEBUG
        if let fixture = ReminderSchedulingFixture.shared {
            guard try modelContext.fetchCount(FetchDescriptor<TodoTask>()) == 0 else { return }
            modelContext.insert(TodoTask(
                title: "예약 확인 작업", plannedAt: DayKey.startOfDay(for: Date()), order: 100,
                reminderAt: fixture.scenario == .replacement
                    ? TaskReminderRules.normalizedDate(Date().addingTimeInterval(3_600)) : nil
            ))
            return
        }
        guard PlanBaseLaunchEnvironment.usesReminderCompletionFixtures else { return }
        let fixturePrefix = "알림 완료 테스트:"
        let existing = try modelContext.fetch(FetchDescriptor<TodoTask>())
        guard !existing.contains(where: { $0.title.hasPrefix(fixturePrefix) }) else { return }

        let now = Date()
        let today = DayKey.startOfDay(for: now)
        let yesterday = DayKey.addingDays(-1, to: today)
        let pastReminder = TaskReminderRules.normalizedDate(
            now.addingTimeInterval(-3_600)
        )
        let futureReminder = TaskReminderRules.normalizedDate(
            now.addingTimeInterval(3_600)
        )

        modelContext.insert(TodoTask(
            title: "\(fixturePrefix) 알림 없음",
            status: .todo,
            plannedAt: today,
            order: 900
        ))
        modelContext.insert(TodoTask(
            title: "\(fixturePrefix) 지난 알림",
            status: .todo,
            plannedAt: today,
            order: 1_000,
            reminderAt: pastReminder
        ))
        modelContext.insert(TodoTask(
            title: "\(fixturePrefix) 미래 알림",
            status: .todo,
            plannedAt: today,
            order: 1_100,
            reminderAt: futureReminder
        ))
        modelContext.insert(TodoTask(
            title: "\(fixturePrefix) 이월 미래 알림",
            status: .doing,
            plannedAt: yesterday,
            order: 1_200,
            reminderAt: futureReminder
        ))
#endif
    }

    private func seedEventHistoryFixturesIfNeeded() throws {
#if DEBUG
        guard PlanBaseLaunchEnvironment.usesEventHistoryFixtures else { return }
        let fixturePrefix = "UI 검증:"
        let existingTasks = try modelContext.fetch(FetchDescriptor<TodoTask>())
        guard !existingTasks.contains(where: {
            $0.title.hasPrefix(fixturePrefix)
        }) else {
            return
        }

        let now = Date()
        let today = DayKey.startOfDay(for: now)
        let plannedDay = DayKey.addingDays(-2, to: today)
        let delayed = TodoTask(
            title: "\(fixturePrefix) 지연 완료",
            plannedAt: plannedDay,
            order: 2_000
        )
        modelContext.insert(delayed)
        try TaskLifecycleService.applyStatus(
            .done,
            to: delayed,
            in: modelContext,
            now: now,
            completionDayKey: DayKey.key(for: today)
        )

        let sameDay = TodoTask(
            title: "\(fixturePrefix) 같은 날 완료",
            plannedAt: today,
            order: 2_100
        )
        modelContext.insert(sameDay)
        try TaskLifecycleService.applyStatus(
            .done,
            to: sameDay,
            in: modelContext,
            now: now,
            completionDayKey: DayKey.key(for: today)
        )

        let baseUpdatedAt = now.addingTimeInterval(-600)
        let eventDrafts: [(String, Int, CalendarEventColor, String?)] = [
            ("공장", 3, .red, "설비 점검 메모"),
            ("공장 정기 점검", 2, .green, "정기 점검 메모"),
            ("공장", 1, .blue, nil),
            ("공장 야간", 4, .purple, "야간 작업 메모"),
            ("공장 출하", 5, .orange, "출하 메모")
        ]
        for (index, eventDraft) in eventDrafts.enumerated() {
            modelContext.insert(CalendarEvent(
                title: eventDraft.0,
                startAt: today,
                endAt: DayKey.addingDays(eventDraft.1 - 1, to: today),
                note: eventDraft.3,
                color: eventDraft.2.rawValue,
                createdAt: baseUpdatedAt,
                updatedAt: baseUpdatedAt.addingTimeInterval(Double(index))
            ))
        }

        let transientID = UUID()
        modelContext.insert(CalendarEvent(
            id: transientID,
            instanceID: UUID(
                uuidString: "00000000-0000-0000-0000-000000000001"
            )!,
            title: "공장 임시 중복",
            startAt: today,
            endAt: today,
            note: "이전 중복",
            color: CalendarEventColor.blue.rawValue,
            createdAt: baseUpdatedAt,
            updatedAt: baseUpdatedAt.addingTimeInterval(10)
        ))
        modelContext.insert(CalendarEvent(
            id: transientID,
            instanceID: UUID(
                uuidString: "00000000-0000-0000-0000-000000000002"
            )!,
            title: "공장 최신 중복",
            startAt: today,
            endAt: DayKey.addingDays(1, to: today),
            note: "최신 중복",
            color: CalendarEventColor.teal.rawValue,
            createdAt: baseUpdatedAt,
            updatedAt: baseUpdatedAt.addingTimeInterval(20)
        ))
#endif
    }

    private func seedReviewImageFixturesIfNeeded() throws {
#if DEBUG
        guard PlanBaseLaunchEnvironment.usesReviewImageFixtures else { return }
        let fixtureTitle = "UI 검증: 여러 회고 사진"
        var descriptor = FetchDescriptor<DailyReview>(
            predicate: #Predicate { $0.title == fixtureTitle }
        )
        descriptor.fetchLimit = 1
        guard try modelContext.fetch(descriptor).isEmpty else { return }

        let now = Date()
        let firstData = reviewFixtureImageData(
            size: CGSize(width: 480, height: 300),
            color: UIColor(red: 0.85, green: 0.34, blue: 0.29, alpha: 1)
        )
        let secondData = reviewFixtureImageData(
            size: CGSize(width: 300, height: 480),
            color: UIColor(red: 0.22, green: 0.49, blue: 0.72, alpha: 1)
        )
        let legacyData = reviewFixtureImageData(
            size: CGSize(width: 420, height: 320),
            color: UIColor(red: 0.30, green: 0.64, blue: 0.43, alpha: 1)
        )
        let legacyFileName = try DiaryImageFileStore.writeImageData(
            legacyData,
            preferredExtension: "png",
            appSupportFolder: MobileImageStorage.appSupportFolder
        )
        let review = DailyReview(
            dayKey: DayKey.today,
            title: fixtureTitle,
            content: "새 첨부와 이전 방식의 사진을 같은 기록에서 확인합니다.",
            imageFileNames: [
                legacyFileName,
                "ui-testing-missing-review-image.png"
            ],
            createdAt: now,
            updatedAt: now
        )
        modelContext.insert(review)

        for (index, data) in [firstData, secondData].enumerated() {
            let metadata = try DiaryAttachmentService.inspect(data)
            modelContext.insert(DiaryAttachment(
                reviewId: review.id,
                order: Double(index) * 100,
                originalFileName: "ui-testing-review-\(index + 1).png",
                mimeType: metadata.mediaType.rawValue,
                byteCount: metadata.byteCount,
                sha256: metadata.sha256,
                data: data,
                createdAt: now,
                updatedAt: now
            ))
        }
#endif
    }

#if DEBUG
    private func reviewFixtureImageData(size: CGSize, color: UIColor) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            let bounds = CGRect(origin: .zero, size: size)
            context.cgContext.setFillColor(color.cgColor)
            context.cgContext.fill(bounds)
            context.cgContext.setStrokeColor(UIColor.white.cgColor)
            context.cgContext.setLineWidth(12)
            context.cgContext.stroke(bounds.insetBy(dx: 24, dy: 24))
            context.cgContext.setFillColor(UIColor.white.cgColor)
            context.cgContext.fillEllipse(in: CGRect(
                x: size.width / 2 - 45,
                y: size.height / 2 - 45,
                width: 90,
                height: 90
            ))
        }
    }
#endif

    private func archiveTasksIfNeeded(todayKey: String = DayKey.today) throws {
        let candidates = try modelContext.fetch(
            BoundedQueryService.tasksNeedingArchiveDescriptor(before: todayKey)
        )
        TaskRules.archiveIfNeeded(candidates, todayKey: todayKey)
    }

    private func handleCloudKitEvent(_ notification: Notification) {
        guard let summary = CloudKitSyncService.summary(from: notification) else { return }
        handleCloudKitSummary(summary)
    }

    private func handleCloudKitSummary(_ summary: CloudKitSyncEventSummary) {
        syncMonitor.record(summary)
        prepareActivityImportCoordinatorIfNeeded()
        activityImportCoordinator?.schedule(after: summary)
        importReconciliationCoordinator?.schedule(after: summary)
    }

    private func prepareActivityImportCoordinatorIfNeeded() {
        if activityImportCoordinator == nil {
            activityImportCoordinator = TaskActivityImportCoordinator(
                context: modelContext,
                onFailure: { error in syncMonitor.recordReconciliationFailure(error) }
            )
        }
        if importReconciliationCoordinator == nil {
            importReconciliationCoordinator = CloudKitImportReconciliationCoordinator(
                context: modelContext,
                activityCoordinator: activityImportCoordinator,
                onCompletion: { _ in
#if DEBUG
                    if usesTypingSyncAudit { typingSyncAuditCompleted += 1 }
#endif
                    // Publish imported data even when its local cleanup reports a failure.
                    widgetImportRevision &+= 1
                },
                onFailure: { error in syncMonitor.recordReconciliationFailure(error) }
            )
        }
        textInputActivity.sceneIsActive = scenePhase == .active
        let imports = importReconciliationCoordinator
        let activities = activityImportCoordinator
        textInputActivity.onImportDeferralChange = { [weak imports, weak activities] shouldDefer in
            imports?.setDefersProcessing(shouldDefer)
            activities?.setDefersProcessing(shouldDefer)
        }
    }

#if DEBUG
    private var usesTypingSyncAudit: Bool {
        PlanBaseLaunchEnvironment.isUITesting &&
            ProcessInfo.processInfo.arguments.contains("--ui-testing-typing-sync-audit")
    }

    private func scheduleTypingSyncAuditIfNeeded() {
        guard usesTypingSyncAudit, textInputActivity.isEditing, !typingSyncAuditScheduled else { return }
        typingSyncAuditScheduled = true
        Swift.Task { @MainActor in
            // Exercise the production post-import path using only the UI fixture's
            // local store. No CloudKit requests or user records are involved.
            for _ in 0..<3 {
                do { try await Swift.Task.sleep(for: .milliseconds(300)) } catch { return }
                handleCloudKitSummary(CloudKitSyncEventSummary(
                    kind: .import, isCompleted: true, succeeded: true
                ))
                typingSyncAuditReceived += 1
            }
        }
    }
#endif

    private func persistArchiveIfNeeded() {
        let performanceInterval = PlanBasePerformanceTrace.begin("TabArchive")
        defer { PlanBasePerformanceTrace.end("TabArchive", performanceInterval) }

        do {
            try ArchiveMaintenanceService.archiveCompletedTasks(in: modelContext)
        } catch {
            syncMonitor.recordStartupFailure(error)
        }
    }

    private func refreshCurrentDay() {
        let nextDayKey = DayKey.today
        let targetDayKey = isFollowingToday ? nextDayKey : selectedBoardDayKey
        activeDayKey = nextDayKey
        selectedBoardDayKey = targetDayKey
        isFollowingToday = targetDayKey == nextDayKey
        if let reconstructedDate = DayKey.date(from: targetDayKey) {
            selectedBoardDate = reconstructedDate
        }
        persistArchiveIfNeeded()
    }

    private func reconcileTaskNotifications() {
        Swift.Task {
            await TaskNotificationScheduler.shared.reconcile(context: modelContext)
        }
    }

    private func reconcileLiveActivity() {
        Swift.Task {
            await TaskLiveActivityCoordinator.shared.reconcile(context: modelContext)
        }
    }

    private func handlePendingNotificationRoute() {
        guard let route = TaskNotificationRouteStore.shared.consume() else { return }
        let currentTask = try? modelContext.fetch(
            BoundedQueryService.taskDescriptor(id: route.taskID)
        ).first
        let dayKey = currentTask?.plannedDayKey ?? route.fallbackDayKey
        guard let dayKey, let date = DayKey.date(from: dayKey) else { return }
        selectedBoardDate = date
        selectedTab = .board
    }

    @MainActor
    private func handlePendingFocusNotificationRoutes() async {
        let routes = FocusNotificationRouteStore.shared.consumeAll()
        guard !routes.isEmpty else { return }

        for route in routes {
            if route.action == .open {
                initialFocusTaskID = nil
                showingFocusMode = true
                continue
            }

            do {
                _ = try FocusNotificationActionService.perform(
                    action: route.action,
                    tokenID: route.tokenID,
                    sessionID: route.sessionID,
                    revision: route.revision,
                    phase: route.phase,
                    deadline: route.deadline,
                    in: modelContext
                )
                FocusNotificationScheduler.shared.removeDeliveredNotification(
                    identifier: route.requestIdentifier
                )
                await FocusNotificationScheduler.shared.reconcile()
                await TaskLiveActivityCoordinator.shared.reconcile(context: modelContext)
                if route.action != .dismiss, scenePhase == .active {
                    initialFocusTaskID = nil
                    showingFocusMode = true
                }
            } catch {
                if route.action != .dismiss, scenePhase == .active {
                    initialFocusTaskID = nil
                    showingFocusMode = true
                }
            }
        }
    }

    private func handlePendingStartupOpenURLs() {
        for url in takePendingStartupOpenURLs?() ?? [] { handleDeepLink(url) }
    }

    private func handleDeepLink(_ url: URL) {
        if let route = PlanBaseDeepLink.focusRoute(from: url) {
            if let sessionID = route.sessionID {
                guard let active = try? FocusSessionService.activeSnapshot(),
                      active.sessionID == sessionID else { return }
            }
            initialFocusTaskID = nil
            showingFocusMode = true
            return
        }
        if let route = PlanBaseDeepLink.calendarRoute(from: url),
           let date = DayKey.date(from: route.resolvedDayKey()) {
            calendarNavigationDate = date
            selectedTab = .calendar
            return
        }
        if let route = PlanBaseDeepLink.boardNavigationRoute(from: url),
           let date = DayKey.date(from: route.destination.resolvedDayKey()) {
            selectedBoardDate = date
            selectedTab = .board
            if let action = route.action {
                boardActionRequest = MobileBoardActionRequest(action: action)
            }
        }
    }
}
#endif
