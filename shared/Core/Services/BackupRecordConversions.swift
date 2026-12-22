import Foundation

@available(watchOS 11, *)
extension TaskDTO {
    init(task: Task) {
        id = task.id
        title = task.title
        note = task.note
        status = task.status
        plannedAt = task.plannedAt
        plannedDayKey = task.plannedDayKey
        order = task.order
        eventId = task.eventId
        templatePlacementId = task.templatePlacementId
        priority = task.priority
        tags = task.tags
        estimatedMinutes = task.estimatedMinutes
        reminderAt = task.reminderAt
        createdAt = task.createdAt
        updatedAt = task.updatedAt
        completedAt = task.completedAt
        completedDayKey = task.completedDayKey
        archivedAt = task.archivedAt
        archivedDayKey = task.archivedDayKey
        sourceTemplateItemId = task.sourceTemplateItemId
        savedTaskId = task.savedTaskId
        savedLinkUpdatedAt = task.savedLinkUpdatedAt?.timeIntervalSinceReferenceDate
        instanceID = task.instanceID
    }
}

@available(watchOS 11, *)
extension TaskChecklistItemDTO {
    init(item: TaskChecklistItem) {
        id = item.id
        taskId = item.taskId
        title = item.title
        isCompleted = item.isCompleted
        order = item.order
        createdAt = item.createdAt
        updatedAt = item.updatedAt
        completedAt = item.completedAt
        instanceID = item.instanceID
    }
}

@available(watchOS 11, *)
extension CalendarEventDTO {
    init(event: CalendarEvent) {
        id = event.id
        title = event.title
        startAt = event.startAt
        endAt = event.endAt
        startDayKey = event.startDayKey
        endDayKey = event.endDayKey
        note = event.note
        color = event.color
        createdAt = event.createdAt
        updatedAt = event.updatedAt
        instanceID = event.instanceID
    }
}

@available(watchOS 11, *)
extension TaskTemplateDTO {
    init(template: TaskTemplate) {
        id = template.id
        name = template.name
        isFavorite = template.isFavorite
        createdAt = template.createdAt
        updatedAt = template.updatedAt
        instanceID = template.instanceID
        seedKey = template.seedKey
        quickEntryAlias = template.quickEntryAlias ?? ""
        libraryRoleRaw = template.libraryRoleRaw
        savedItemId = template.savedItemId
        createdFromTaskId = template.createdFromTaskId
        listingStateRaw = template.listingStateRaw
        listingUpdatedAt = template.listingUpdatedAt?.timeIntervalSinceReferenceDate
        categoryId = template.categoryId
        categoryUpdatedAt = template.categoryUpdatedAt?.timeIntervalSinceReferenceDate
    }
}

@available(watchOS 11, *)
extension TaskTemplateItemDTO {
    init(item: TaskTemplateItem) {
        id = item.id
        templateId = item.templateId
        title = item.title
        note = item.note
        priority = item.priority
        tags = item.tags
        estimatedMinutes = item.estimatedMinutes
        checklistTitles = item.checklistTitles
        order = item.order
        instanceID = item.instanceID
        seedKey = item.seedKey
        createdAt = item.createdAt
        updatedAt = item.updatedAt
    }
}

@available(watchOS 11, *)
extension TemplatePlacementDTO {
    init(placement: TemplatePlacement) {
        id = placement.id
        sourceTemplateId = placement.sourceTemplateId
        templateName = placement.templateName
        dayKey = placement.dayKey
        taskIds = []
        createdAt = placement.createdAt
        updatedAt = placement.updatedAt
        instanceID = placement.instanceID
    }
}

@available(watchOS 11, *)
extension DailyReviewDTO {
    init(review: DailyReview) {
        id = review.id
        dayKey = review.dayKey
        title = review.title
        weather = review.weather
        mood = review.mood
        content = review.content
        imageFileNames = review.imageFileNames
        createdAt = review.createdAt
        updatedAt = review.updatedAt
        instanceID = review.instanceID
    }
}

@available(watchOS 11, *)
extension DiaryBlockDTO {
    init(block: DiaryBlock) {
        id = block.id
        reviewId = block.reviewId
        dayKey = block.dayKey
        type = block.type
        text = block.text
        imageFileName = block.imageFileName
        order = block.order
        createdAt = block.createdAt
        updatedAt = block.updatedAt
        instanceID = block.instanceID
    }
}

@available(watchOS 11, *)
extension MemoDTO {
    init(memo: Memo) {
        id = memo.id
        content = memo.content
        isPinned = memo.isPinned
        createdAt = memo.createdAt
        updatedAt = memo.updatedAt
        instanceID = memo.instanceID
        preferredModeRawValue = memo.preferredModeRawValue
    }
}

@available(watchOS 11, *)
extension MemoDrawingDTO {
    init(drawing: MemoDrawing) {
        id = drawing.id
        memoId = drawing.memoId
        drawingData = drawing.drawingData
        createdAt = drawing.createdAt
        updatedAt = drawing.updatedAt
        instanceID = drawing.instanceID
    }
}

@available(watchOS 11, *)
extension MemoChecklistItemDTO {
    init(item: MemoChecklistItem) {
        id = item.id
        memoId = item.memoId
        title = item.title
        isCompleted = item.isCompleted
        order = item.order
        createdAt = item.createdAt
        updatedAt = item.updatedAt
        completedAt = item.completedAt
        instanceID = item.instanceID
    }
}

@available(watchOS 11, *)
extension TaskCompletionActivityDTO {
    init(activity: TaskCompletionActivity) {
        id = activity.id
        instanceID = activity.instanceID
        taskId = activity.taskId
        activityDayKey = activity.activityDayKey
        occurredAt = activity.occurredAt
        originRawValue = activity.originRawValue
        createdAt = activity.createdAt
        updatedAt = activity.updatedAt
    }
}

@available(watchOS 11, *)
extension TaskProgressEventDTO {
    init(event: TaskProgressEvent) {
        id = event.id
        instanceID = event.instanceID
        taskId = event.taskId
        kindRawValue = event.kindRawValue
        originRawValue = event.originRawValue
        occurredAt = event.occurredAt
        createdAt = event.createdAt
        updatedAt = event.updatedAt
    }
}

@available(watchOS 11, *)
extension FocusSessionDTO {
    init(session: FocusSession) {
        id = session.id
        instanceID = session.instanceID
        taskId = session.taskId
        startedAt = session.startedAt
        endedAt = session.endedAt
        plannedDurationSeconds = session.plannedDurationSeconds
        focusedDurationSeconds = session.focusedDurationSeconds
        outcomeRawValue = session.outcomeRawValue
        createdAt = session.createdAt
        updatedAt = session.updatedAt
    }
}

@available(watchOS 11, *)
extension CalendarEvent {
    convenience init(dto: CalendarEventDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            title: dto.title,
            startAt: dto.startAt,
            endAt: dto.endAt,
            note: dto.note,
            color: dto.color,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
        startDayKey = dto.startDayKey
        endDayKey = dto.endDayKey
    }
}

@available(watchOS 11, *)
extension TaskTemplate {
    convenience init(dto: TaskTemplateDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            seedKey: dto.seedKey,
            name: dto.name,
            isFavorite: dto.isFavorite ?? false,
            quickEntryAlias: dto.quickEntryAlias.flatMap { $0.isEmpty ? nil : $0 },
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
        libraryRoleRaw = dto.libraryRoleRaw
        savedItemId = dto.savedItemId
        createdFromTaskId = dto.createdFromTaskId
        listingStateRaw = dto.listingStateRaw
        listingUpdatedAt = dto.listingUpdatedAt.map(Date.init(timeIntervalSinceReferenceDate:))
        categoryId = dto.categoryId
        categoryUpdatedAt = dto.categoryUpdatedAt.map(Date.init(timeIntervalSinceReferenceDate:))
    }
}

@available(watchOS 11, *)
extension TaskTemplateItem {
    convenience init(dto: TaskTemplateItemDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            seedKey: dto.seedKey,
            templateId: dto.templateId,
            title: dto.title,
            note: dto.note,
            priority: dto.priority,
            tags: dto.tags,
            estimatedMinutes: dto.estimatedMinutes,
            checklistTitles: dto.checklistTitles ?? [],
            order: dto.order,
            createdAt: dto.createdAt ?? Date(),
            updatedAt: dto.updatedAt ?? dto.createdAt ?? Date()
        )
    }
}

@available(watchOS 11, *)
extension TemplatePlacement {
    convenience init(dto: TemplatePlacementDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            sourceTemplateId: dto.sourceTemplateId,
            templateName: dto.templateName,
            dayKey: dto.dayKey,
            taskIds: dto.taskIds,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension Task {
    convenience init(dto: TaskDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            title: dto.title,
            note: dto.note,
            status: TaskStatus(rawValue: dto.status) ?? .todo,
            plannedAt: dto.plannedAt,
            order: dto.order,
            eventId: dto.eventId,
            templatePlacementId: dto.templatePlacementId,
            priority: dto.priority.flatMap(TaskPriority.init(rawValue:)),
            tags: dto.tags,
            estimatedMinutes: dto.estimatedMinutes,
            reminderAt: TaskReminderRules.normalizedDate(dto.reminderAt),
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
        plannedDayKey = dto.plannedDayKey
        status = dto.status
        priority = dto.priority
        completedAt = dto.completedAt
        completedDayKey = dto.completedDayKey
        archivedAt = dto.archivedAt
        archivedDayKey = dto.archivedDayKey
        sourceTemplateItemId = dto.sourceTemplateItemId
        savedTaskId = dto.savedTaskId
        savedLinkUpdatedAt = dto.savedLinkUpdatedAt.map(Date.init(timeIntervalSinceReferenceDate:))
    }
}

@available(watchOS 11, *)
extension TaskChecklistItem {
    convenience init(dto: TaskChecklistItemDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            taskId: dto.taskId,
            title: dto.title,
            isCompleted: dto.isCompleted,
            order: dto.order,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt,
            completedAt: dto.completedAt
        )
    }
}

@available(watchOS 11, *)
extension DailyReview {
    convenience init(dto: DailyReviewDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            dayKey: dto.dayKey,
            title: dto.title ?? "",
            weather: dto.weather ?? "",
            mood: dto.mood ?? "",
            content: dto.content,
            imageFileNames: dto.imageFileNames ?? [],
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension DiaryBlock {
    convenience init(dto: DiaryBlockDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            reviewId: dto.reviewId,
            dayKey: dto.dayKey,
            type: DiaryBlockType(rawValue: dto.type) ?? .text,
            text: dto.text,
            imageFileName: dto.imageFileName,
            order: dto.order,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension Memo {
    convenience init(dto: MemoDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            content: dto.content,
            isPinned: dto.isPinned,
            preferredMode: dto.preferredModeRawValue.flatMap(MemoEditorMode.init(rawValue:)) ?? .text,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension MemoDrawing {
    convenience init(dto: MemoDrawingDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            memoId: dto.memoId,
            drawingData: dto.drawingData,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension MemoChecklistItem {
    convenience init(dto: MemoChecklistItemDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID ?? UUID(),
            memoId: dto.memoId,
            title: dto.title,
            isCompleted: dto.isCompleted,
            order: dto.order,
            completedAt: dto.completedAt,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension TaskCompletionActivity {
    convenience init(dto: TaskCompletionActivityDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID,
            taskId: dto.taskId,
            activityDayKey: dto.activityDayKey,
            occurredAt: dto.occurredAt,
            origin: TaskActivityRules.origin(for: dto.originRawValue) ?? .legacyBackfill,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension TaskProgressEvent {
    convenience init(dto: TaskProgressEventDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID,
            taskId: dto.taskId,
            kind: TaskProgressEventKind(rawValue: dto.kindRawValue) ?? .stopped,
            origin: TaskProgressEventOrigin(rawValue: dto.originRawValue) ?? .compatibilityBoundary,
            occurredAt: dto.occurredAt,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}

@available(watchOS 11, *)
extension FocusSession {
    convenience init(dto: FocusSessionDTO) {
        self.init(
            id: dto.id,
            instanceID: dto.instanceID,
            taskId: dto.taskId,
            startedAt: dto.startedAt,
            endedAt: dto.endedAt,
            plannedDurationSeconds: dto.plannedDurationSeconds,
            focusedDurationSeconds: dto.focusedDurationSeconds,
            outcome: FocusSessionOutcome(rawValue: dto.outcomeRawValue) ?? .interrupted,
            createdAt: dto.createdAt,
            updatedAt: dto.updatedAt
        )
    }
}
