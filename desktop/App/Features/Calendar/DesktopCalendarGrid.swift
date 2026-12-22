import SwiftUI
import PlanBaseCore

struct CalendarEventSegmentButton: View {
    var segment: CalendarEventGridSegment
    var event: CalendarEvent
    var isDisabled: Bool
    var width: CGFloat
    var height: CGFloat
    var xOffset: CGFloat
    var yOffset: CGFloat
    var onEdit: (CalendarEvent) -> Void
    var onDuplicate: (CalendarEvent) -> Void
    var onDelete: (CalendarEvent) -> Void

    var body: some View {
        Button {
            onEdit(event)
        } label: {
            EventSpanBar(event: event, isDimmed: segment.isDimmed, titleLineCount: segment.laneSpan)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isDisabled)
        .frame(width: width, height: height)
        .offset(x: xOffset, y: yOffset)
        .contextMenu {
            Button {
                onDuplicate(event)
            } label: {
                Label("일정 복제", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                onDelete(event)
            } label: {
                Label("삭제", systemImage: "trash")
            }
        }
    }
}

struct MonthDayCell: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var date: Date
    var visibleMonth: Date
    var selectedDate: Date
    var placementMode: Bool
    var isPlacementSelected: Bool
    var hiddenEventCount: Int
    var specialDays: [SpecialDay]
    var onSelect: () -> Void
    var onOpenDetails: () -> Void
    var onAddEvent: () -> Void

    @State private var isHovered = false

    private var isCurrentMonth: Bool {
        DayKey.isSameMonth(date, visibleMonth)
    }

    private var isSelected: Bool {
        DayKey.key(for: date) == DayKey.key(for: selectedDate)
    }

    private var primarySpecialDay: SpecialDay? {
        specialDays.first
    }

    private var hasPublicHoliday: Bool {
        specialDays.contains { $0.isPublicHoliday }
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Text(DayKey.dayNumber(date))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(dayForeground)
                        .frame(width: 24, height: 24)
                        .background(dayBackground, in: Circle())

                    if let primarySpecialDay {
                        Text(primarySpecialDay.name)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(specialDayForeground(primarySpecialDay))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if specialDays.count > 1 {
                            Text("+\(specialDays.count - 1)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(AppTheme.columnTodo, in: Capsule())
                        }
                    }

                    Spacer()
                    if hiddenEventCount > 0, !placementMode {
                        Text("+\(hiddenEventCount)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.primaryText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(AppTheme.input, in: Capsule())
                            .overlay {
                                Capsule()
                                    .stroke(AppTheme.border, lineWidth: 1)
                            }
                            .fixedSize()
                            .allowsHitTesting(false)
                            .accessibilityLabel("숨겨진 일정 \(hiddenEventCount)개")
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(cellBackground)
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(AppTheme.border)
                    .frame(width: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(AppTheme.border)
                    .frame(height: 1)
            }
            .overlay {
                if isPlacementSelected {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(AppTheme.accent, lineWidth: 2)
                        .padding(2)
                }
            }

            if isHovered, !placementMode {
                Button {
                    onAddEvent()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: PlanBaseControlMetrics.minimumTargetSize,
                               height: PlanBaseControlMetrics.minimumTargetSize)
                        .foregroundStyle(AppTheme.primaryText)
                        .background(AppTheme.selectedTab, in: RoundedRectangle(cornerRadius: 7))
                        .overlay {
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(AppTheme.border, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .padding(7)
                .accessibilityLabel("\(DayKey.display(date)) 일정 추가")
                .help("\(DayKey.display(date))요일에 일정 추가")
                .transition(.opacity)
            }

        }
        .contentShape(Rectangle())
        .gesture(
            TapGesture(count: 2)
                .exclusively(before: TapGesture(count: 1))
                .onEnded { gesture in
                    switch gesture {
                    case .first:
                        if placementMode {
                            onSelect()
                        } else {
                            onOpenDetails()
                        }
                    case .second:
                        onSelect()
                    }
                }
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: isHovered)
    }

    private var cellBackground: Color {
        if isPlacementSelected {
            return AppTheme.selectedTab
        }
        if isSelected, !placementMode {
            return AppTheme.selectedTab
        }
        return isCurrentMonth ? AppTheme.panel : AppTheme.columnTodo
    }

    private var dayBackground: Color {
        if isPlacementSelected || (!placementMode && isSelected) || DayKey.isToday(date) {
            return AppTheme.accentFill
        }
        return Color.clear
    }

    private var dayForeground: Color {
        if isPlacementSelected || (!placementMode && isSelected) || DayKey.isToday(date) {
            return AppTheme.onAccent
        }
        if hasPublicHoliday, isCurrentMonth {
            return AppTheme.calendarHolidayText
        }
        return isCurrentMonth ? AppTheme.primaryText : AppTheme.secondaryText
    }

    private func specialDayForeground(_ specialDay: SpecialDay) -> Color {
        if !isCurrentMonth {
            return AppTheme.secondaryText
        }

        if specialDay.isPublicHoliday {
            return AppTheme.calendarHolidayText
        }

        return AppTheme.secondaryText
    }
}

struct EventSpanBar: View {
    var event: CalendarEvent
    var isDimmed: Bool
    var titleLineCount: Int

    var body: some View {
        Text(event.title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(CalendarEventPalette.foreground(for: event.color, isDimmed: isDimmed))
            .lineLimit(titleLineCount)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(CalendarEventPalette.color(for: event.color, isDimmed: isDimmed), in: RoundedRectangle(cornerRadius: 3))
    }
}

extension View {
    func calendarToolbarButtonBackground(isPrimary: Bool = false) -> some View {
        self
            .foregroundStyle(isPrimary ? AppTheme.onAccent : AppTheme.primaryText)
            .background(
                isPrimary ? AppTheme.accentFill : AppTheme.panel,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isPrimary ? .clear : AppTheme.border, lineWidth: 1)
            }
    }
}
