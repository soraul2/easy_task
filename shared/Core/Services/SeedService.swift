import Foundation
import SwiftData

@available(watchOS 11, *)
public enum SeedPolicy: Sendable {
    case release
    case demo

    public static var appStartup: Self {
#if DEBUG
        .demo
#else
        .release
#endif
    }

    public static func appStartup(cloudKitEnabled: Bool) -> Self {
        cloudKitEnabled ? .release : appStartup
    }
}

@available(watchOS 11, *)
public enum SeedService {
    @MainActor
    public static func seedIfNeeded(
        context: ModelContext,
        tasks: [Task],
        events: [CalendarEvent],
        templates: [TaskTemplate],
        reviews: [DailyReview],
        policy: SeedPolicy = .appStartup
    ) {
        guard policy == .demo else { return }

        let activeTasks = tasks.filter { $0.supersededAt == nil }
        let activeEvents = events.filter { $0.supersededAt == nil }
        let activeTemplates = templates.filter { $0.supersededAt == nil }
        let activeReviews = reviews.filter { $0.supersededAt == nil }

        migrateLegacySampleReviews(activeReviews)
        migrateLegacyDemoTerminology(
            tasks: activeTasks,
            events: activeEvents,
            reviews: activeReviews
        )
        ensureRoutineTemplates(context: context, templates: activeTemplates)
        ensureArchiveSearchSamples(context: context, tasks: activeTasks, reviews: activeReviews)
        guard activeTasks.isEmpty, activeEvents.isEmpty else { return }

        let today = DayKey.startOfDay(for: Date())
        let yesterday = DayKey.addingDays(-1, to: today)
        let tomorrow = DayKey.addingDays(1, to: today)
        let afterTomorrow = DayKey.addingDays(2, to: today)

        let planningEvent = CalendarEvent(
            title: "할 일 앱 기본 기능 설계",
            startAt: today,
            endAt: afterTomorrow,
            note: "칸반, 달력, 기록 화면 이동 확인",
            color: "blue"
        )
        context.insert(planningEvent)

        context.insert(Task(
            title: "오늘 처리할 작업 빠르게 추가해보기",
            status: .todo,
            plannedAt: today,
            order: 100,
            eventId: planningEvent.id,
            priority: .medium,
            estimatedMinutes: 30
        ))

        context.insert(Task(
            title: "카드 상태 컨트롤 확인",
            status: .doing,
            plannedAt: today,
            order: 100,
            priority: .high,
            estimatedMinutes: 45
        ))

        context.insert(Task(
            title: "어제 미완료되어 오늘 보드에 표시되는 작업",
            status: .todo,
            plannedAt: yesterday,
            order: 200,
            estimatedMinutes: 20
        ))

        let doneTask = Task(
            title: "완료 영역 접힘 확인",
            status: .done,
            plannedAt: today,
            order: 100,
            estimatedMinutes: 15
        )
        doneTask.completedAt = today
        doneTask.completedDayKey = DayKey.key(for: today)
        context.insert(doneTask)
        insertActivityFixture(for: doneTask, occurredAt: today, context: context)

        context.insert(CalendarEvent(
            title: "다음 버전 아이디어 정리",
            startAt: tomorrow,
            endAt: afterTomorrow,
            note: "기간 일정이 달력에 띠처럼 보이는지 확인",
            color: "green"
        ))
    }

    private static func ensureArchiveSearchSamples(
        context: ModelContext,
        tasks: [Task],
        reviews: [DailyReview]
    ) {
        let samplePrefix = "샘플:"
        let today = DayKey.startOfDay(for: Date())
        let threeDaysAgo = DayKey.addingDays(-3, to: today)
        let twoDaysAgo = DayKey.addingDays(-2, to: today)
        let yesterday = DayKey.addingDays(-1, to: today)

        if !tasks.contains(where: { $0.title.hasPrefix(samplePrefix) }) {
            insertArchivedSampleTask(
                title: "샘플: 고객 미팅 준비 자료 정리",
                note: "검색 키워드: 고객사, 회의록, 요구사항",
                day: threeDaysAgo,
                order: 100,
                estimatedMinutes: 60,
                context: context
            )
            insertArchivedSampleTask(
                title: "샘플: 결제 오류 재현 로그 확인",
                note: "결제 알림이 도착하지 않은 사례와 특이 사항을 확인하기",
                day: threeDaysAgo,
                order: 200,
                estimatedMinutes: 45,
                context: context
            )
            insertArchivedSampleTask(
                title: "샘플: 달력의 기간 일정 색상 조정",
                note: "기간 일정이 이어진 막대로 보이는지 확인",
                day: twoDaysAgo,
                order: 100,
                estimatedMinutes: 30,
                context: context
            )
            insertArchivedSampleTask(
                title: "샘플: 운동 기록 정리",
                note: "하체 루틴, 유산소, 스트레칭 기록",
                day: yesterday,
                order: 100,
                estimatedMinutes: 50,
                context: context
            )
        }

        applySampleEstimatedMinutes(to: tasks)

        ensureSampleReview(
            day: threeDaysAgo,
            title: "샘플: 고객 미팅 정리",
            weather: "맑음",
            mood: "차분함",
            content: "고객 미팅 자료와 결제 오류 기록을 정리했다. ‘고객사’나 ‘결제’로 다시 찾을 수 있게 했다.",
            existingReviews: reviews,
            context: context
        )
        ensureSampleReview(
            day: twoDaysAgo,
            title: "샘플: 달력 화면 점검",
            weather: "흐림",
            mood: "집중",
            content: "달력의 기간 일정 색상과 표시 방법을 확인했다. 화면이 조화롭고 읽기 쉬운지도 점검했다.",
            existingReviews: reviews,
            context: context
        )
        ensureSampleReview(
            day: yesterday,
            title: "샘플: 운동 기록 정리",
            weather: "비",
            mood: "개운함",
            content: "운동 기록을 정리하고 다음 작업 묶음에 반영할 항목을 확인했다.",
            existingReviews: reviews,
            context: context
        )
    }

    private static func migrateLegacySampleReviews(_ reviews: [DailyReview]) {
        for review in reviews where review.content.hasPrefix("샘플 회고:") {
            let migratedContent = review.content
                .replacingOccurrences(of: "샘플 회고: ", with: "")
                .replacingOccurrences(of: "샘플 회고:", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if review.title.isEmpty {
                if migratedContent.contains("고객 미팅") {
                    review.title = "샘플: 고객 미팅 정리"
                    review.weather = review.weather.isEmpty ? "맑음" : review.weather
                    review.mood = review.mood.isEmpty ? "차분함" : review.mood
                } else if migratedContent.contains("캘린더") {
                    review.title = "샘플: 달력 화면 점검"
                    review.weather = review.weather.isEmpty ? "흐림" : review.weather
                    review.mood = review.mood.isEmpty ? "집중" : review.mood
                } else if migratedContent.contains("운동") {
                    review.title = "샘플: 운동 기록 정리"
                    review.weather = review.weather.isEmpty ? "비" : review.weather
                    review.mood = review.mood.isEmpty ? "개운함" : review.mood
                } else {
                    review.title = "샘플: 일기"
                }
            }

            review.content = migratedContent
            review.updatedAt = Date()
        }
    }

    private static func migrateLegacyDemoTerminology(
        tasks: [Task],
        events: [CalendarEvent],
        reviews: [DailyReview]
    ) {
        let now = Date()

        for task in tasks where
            task.title == "샘플: 캘린더 띠 이벤트 색상 조정" &&
            task.note == "기간 이벤트가 이어진 막대로 보이는지 확인"
        {
            task.title = "샘플: 달력의 기간 일정 색상 조정"
            task.note = "기간 일정이 이어진 막대로 보이는지 확인"
            task.updatedAt = now
        }

        for event in events where
            event.title == "다음 릴리즈 아이디어 정리" &&
            event.note == "기간 이벤트가 캘린더에 띠처럼 보이는지 확인"
        {
            event.note = "기간 일정이 달력에 띠처럼 보이는지 확인"
            event.updatedAt = now
        }

        for review in reviews where
            (review.title == "샘플: 캘린더 UI 점검" || review.title == "샘플: 달력 화면 점검") &&
            review.content == "캘린더 띠 이벤트 색상과 기간 표시를 확인했다. UI 조화와 가독성을 추가로 점검했다."
        {
            review.title = "샘플: 달력 화면 점검"
            review.content = "달력의 기간 일정 색상과 표시 방법을 확인했다. 화면이 조화롭고 읽기 쉬운지도 점검했다."
            review.updatedAt = now
        }
    }

    private static func insertArchivedSampleTask(
        title: String,
        note: String,
        day: Date,
        order: Double,
        estimatedMinutes: Int,
        context: ModelContext
    ) {
        let now = Date()
        let task = Task(
            title: title,
            note: note,
            status: .done,
            plannedAt: day,
            order: order,
            estimatedMinutes: estimatedMinutes,
            createdAt: day,
            updatedAt: now
        )
        task.completedAt = day
        task.completedDayKey = DayKey.key(for: day)
        task.archivedAt = now
        task.archivedDayKey = DayKey.today
        context.insert(task)
        insertActivityFixture(for: task, occurredAt: day, context: context)
    }

    /// Only for a newly inserted synthetic task with no previous completion.
    static func insertActivityFixture(
        for task: Task,
        occurredAt: Date,
        context: ModelContext
    ) {
        let dayKey = DayKey.key(for: occurredAt)
        context.insert(TaskCompletionActivity(
            id: TaskActivityRules.logicalID(
                taskID: task.id,
                activityDayKey: dayKey
            ),
            taskId: task.id,
            activityDayKey: dayKey,
            occurredAt: occurredAt,
            origin: .captured,
            createdAt: occurredAt,
            updatedAt: occurredAt
        ))
    }

    private static func applySampleEstimatedMinutes(to tasks: [Task]) {
        let estimatesByTitle = [
            "샘플: 고객 미팅 준비 자료 정리": 60,
            "샘플: 결제 오류 재현 로그 확인": 45,
            "샘플: 캘린더 띠 이벤트 색상 조정": 30,
            "샘플: 캘린더 띠 일정 색상 조정": 30,
            "샘플: 달력의 기간 일정 색상 조정": 30,
            "샘플: 운동 기록 정리": 50
        ]

        for task in tasks {
            guard task.estimatedMinutes == nil,
                  let estimatedMinutes = estimatesByTitle[task.title] else { continue }

            task.estimatedMinutes = estimatedMinutes
            task.updatedAt = Date()
        }
    }

    private static func ensureSampleReview(
        day: Date,
        title: String,
        weather: String,
        mood: String,
        content: String,
        existingReviews: [DailyReview],
        context: ModelContext
    ) {
        let dayKey = DayKey.key(for: day)
        guard !existingReviews.contains(where: {
            $0.dayKey == dayKey &&
                ($0.title.hasPrefix("샘플:") || $0.content.hasPrefix("샘플 회고:") || $0.content.hasPrefix("샘플 일기:"))
        }) else { return }

        context.insert(DailyReview(
            dayKey: dayKey,
            title: title,
            weather: weather,
            mood: mood,
            content: content,
            createdAt: day,
            updatedAt: day
        ))
    }

    private static func ensureRoutineTemplates(
        context: ModelContext,
        templates: [TaskTemplate]
    ) {
        ensureTemplate(
            seedKey: "morning-routine",
            named: "아침 루틴",
            items: [
                "메일 확인",
                "오늘 일정 훑기",
                "우선 작업 1개 정하기"
            ],
            existingTemplates: templates,
            context: context
        )

        ensureTemplate(
            seedKey: "workout-routine",
            named: "운동 루틴",
            items: [
                "스트레칭 10분",
                "근력 운동 30분",
                "유산소 20분",
                "운동 기록 남기기"
            ],
            existingTemplates: templates,
            context: context
        )

        ensureTemplate(
            seedKey: "work-review-routine",
            named: "업무 정리 루틴",
            items: [
                "오늘 처리할 업무 나열",
                "진행 중 작업 상태 업데이트",
                "막힌 이슈 정리",
                "내일 첫 작업 정하기"
            ],
            existingTemplates: templates,
            context: context
        )

        ensureTemplate(
            seedKey: "weekly-review-routine",
            named: "주간 회고 루틴",
            items: [
                "이번 주 완료 작업 확인",
                "다음 주 일정 훑기",
                "반복할 작업 묶음 다듬기"
            ],
            existingTemplates: templates,
            context: context
        )
    }

    private static func ensureTemplate(
        seedKey: String,
        named name: String,
        items: [String],
        existingTemplates: [TaskTemplate],
        context: ModelContext
    ) {
        if let existingTemplate = existingTemplates.first(where: {
            $0.supersededAt == nil && ($0.seedKey == seedKey || $0.name == name)
        }) {
            existingTemplate.seedKey = seedKey
            return
        }

        let template = TaskTemplate(seedKey: seedKey, name: name)
        context.insert(template)

        for (index, title) in items.enumerated() {
            context.insert(TaskTemplateItem(
                seedKey: "\(seedKey).\(index)",
                templateId: template.id,
                title: title,
                order: Double(index + 1) * 100
            ))
        }
    }
}
