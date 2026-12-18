#if os(iOS) || os(macOS)
import SwiftUI

extension CalendarEventEditConflict {
    public var message: String {
        switch reason {
        case .fields(let fields):
            "다른 곳에서도 \(fields.map(\.rawValue).joined(separator: "·")) 항목을 수정했어요."
        case .deleted: "원본 일정이 삭제됐어요."
        case .inactive: "원본 일정이 더 이상 활성 상태가 아니에요."
        case .replaced: "동기화로 표시되는 일정이 바뀌었어요."
        case .ambiguous: "같은 일정이 여러 건 있어요. 동기화가 끝난 뒤 확인해 주세요."
        case .changed: "일정이 변경됐어요. 최신 내용을 확인해 주세요."
        }
    }
}

public struct CalendarEventConflictView: View {
    private let conflict: CalendarEventEditConflict
    private let onSaveCopy: () -> Void
    private let canSave: Bool

    public init(conflict: CalendarEventEditConflict, canSave: Bool, onSaveCopy: @escaping () -> Void) {
        self.conflict = conflict
        self.canSave = canSave
        self.onSaveCopy = onSaveCopy
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(conflict.message, systemImage: "exclamationmark.triangle")
                .font(.headline)
                .accessibilityIdentifier("event-edit-conflict")
            Text("입력한 초안은 그대로 남아 있어요. 새 일정으로 저장하면 연결된 작업은 복제되지 않아요.")
            Button("초안을 새 일정으로 저장", action: onSaveCopy)
                .buttonStyle(.bordered)
                .disabled(!canSave)
                .accessibilityIdentifier("event-edit-save-copy")
            if let latest = conflict.latest {
                Divider()
                Text("최신 일정").font(.subheadline.bold())
                Text(latest.title).accessibilityIdentifier("event-edit-latest-title")
                Text("\(DayKey.key(for: latest.startAt)) ~ \(DayKey.key(for: latest.endAt))")
                Text(CalendarEventColor(rawValue: CalendarEventReuseRules.effectiveColor(latest.color))?.title ?? "")
                Text(latest.note ?? "메모 없음")
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
