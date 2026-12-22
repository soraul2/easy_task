#if os(iOS) || os(macOS)
import SwiftUI

/// The parent binding only changes when the user applies a date. Browsing
/// another month or dismissing the sheet never navigates the underlying board.
public struct PlanDayButton<Label: View>: View {
    private let title: String
    @Binding private var selection: Date
    private let label: Label
    @State private var isPresented = false

    public init(_ title: String, selection: Binding<Date>, @ViewBuilder label: () -> Label) {
        self.title = title
        _selection = selection
        self.label = label()
    }

    public var body: some View {
        Button { isPresented = true } label: {
            label.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(DayKey.display(selection))요일")
        .accessibilityHint("달력에서 날짜를 고릅니다")
        #if os(macOS)
        .help("\(title) 선택")
        #endif
        .sheet(isPresented: $isPresented) {
            PlanDayPicker(title: title, initial: selection) { selected in
                if DayKey.key(for: selection) != DayKey.key(for: selected) {
                    selection = DayKey.startOfDay(for: selected)
                }
            }
        }
    }
}

/// Date-only fields in forms and editors. Keep a directly editable field for
/// Mac keyboard users and offer the same graphical picker beside it.
public struct PlanDayField: View {
    private let title: String
    @Binding private var selection: Date
    private let showsTitle: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ title: String, selection: Binding<Date>, showsTitle: Bool = true) {
        self.title = title
        _selection = selection
        self.showsTitle = showsTitle
    }

    public var body: some View {
        #if os(macOS)
        HStack(spacing: 6) {
            if showsTitle { Text(title) }
            DatePicker(title, selection: $selection, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.field)
                .environment(\.calendar, DayKey.calendar)
                .environment(\.locale, Locale(identifier: "ko_KR"))
            PlanDayButton(title, selection: $selection) {
                Image(systemName: "calendar")
                    .foregroundStyle(AppTheme.accent)
                    .frame(minWidth: 30, minHeight: 30)
            }
        }
        #else
        PlanDayButton(title, selection: $selection) {
            if showsTitle {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Text(title)
                        Spacer(minLength: 0)
                        dayLabel
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).foregroundStyle(AppTheme.secondaryText)
                        dayLabel
                    }
                }
            } else {
                dayLabel
            }
        }
        #endif
    }

    #if os(iOS)
    private var dayLabel: some View {
        HStack(spacing: 6) {
            Text(DayKey.display(selection))
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(AppTheme.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .background(AppTheme.input, in: RoundedRectangle(cornerRadius: 10))
    }
    #endif
}

/// Keep the displayed range in chronological order when an endpoint crosses
/// the other one, consistent with the event editor.
public struct PlanDayRangeFields: View {
    @Binding private var start: Date
    @Binding private var end: Date

    public init(start: Binding<Date>, end: Binding<Date>) {
        _start = start
        _end = end
    }

    public var body: some View {
        PlanDayField("시작일", selection: Binding(get: { start }, set: { date in
            start = date
            if date > end { end = date }
        }))
            .accessibilityIdentifier("period-start-date")
        PlanDayField("종료일", selection: Binding(get: { end }, set: { date in
            end = date
            if date < start { start = date }
        }))
            .accessibilityIdentifier("period-end-date")
    }
}

struct LibraryTargetDateLabel: View {
    let selectedDate: Date
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let date = DayKey.display(selectedDate)
        let title = "\(date)요일에 추가"
        // A self-sizing List may measure its first row with zero available
        // width. Give the date an explicit line count in both layouts.
        return VStack(alignment: .leading, spacing: 4) {
            if dynamicTypeSize >= .xxLarge {
                let parts = date.split(separator: " ", maxSplits: 1)
                Text(String(parts.first ?? ""))
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                    Text("\(parts.dropFirst().first ?? "")요일에 추가")
                }
                .font(.subheadline)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                    Text(title)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .font(.headline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

private struct PlanDayPicker: View {
    let title: String
    let onApply: (Date) -> Void
    @State private var draft: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(title: String, initial: Date, onApply: @escaping (Date) -> Void) {
        self.title = title
        _draft = State(initialValue: DayKey.startOfDay(for: initial))
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Text("\(DayKey.display(draft))요일")
                        .font(.title3.bold())
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("day-picker-selection")
                    HStack(spacing: 8) {
                        shortcut("어제", offset: -1)
                        shortcut("오늘", offset: 0)
                        shortcut("내일", offset: 1)
                    }
                    DatePicker(title, selection: $draft, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.graphical)
                        .environment(\.calendar, DayKey.calendar)
                        .environment(\.locale, Locale(identifier: "ko_KR"))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("day-picker-calendar")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
            .background(AppTheme.background)
            .navigationTitle("\(title) 선택")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                        .accessibilityIdentifier("day-picker-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("적용") {
                        onApply(draft)
                        dismiss()
                    }
                    .accessibilityIdentifier("day-picker-apply")
                }
            }
        }
        .tint(AppTheme.accent)
        .foregroundStyle(AppTheme.primaryText)
        #if os(macOS)
        .frame(width: 350, height: 285)
        #else
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(610), .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private func shortcut(_ title: String, offset: Int) -> some View {
        let date = DayKey.addingDays(offset, to: DayKey.startOfDay(for: Date()))
        let selected = DayKey.key(for: draft) == DayKey.key(for: date)
        return Button {
            draft = DayKey.addingDays(offset, to: DayKey.startOfDay(for: Date()))
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                #if os(iOS)
                // Compact sheets can scale their content when the keyboard
                // is leaving. Keep the effective touch target above 44 pt.
                .frame(maxWidth: .infinity, minHeight: 48)
                #else
                .frame(maxWidth: .infinity, minHeight: PlanBaseControlMetrics.minimumTargetSize)
                #endif
                .background(selected ? AppTheme.selectedTab : AppTheme.panel, in: Capsule())
                .overlay { Capsule().strokeBorder(selected ? AppTheme.accent : AppTheme.border) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue("\(DayKey.display(date))요일")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("day-picker-offset-\(offset)")
    }
}
#endif
