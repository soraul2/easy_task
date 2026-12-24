#if os(iOS) || os(macOS)
import SwiftUI

/// Help lives in the presenting sheet so filters, selections and drafts stay intact.
public struct FeatureHelpButton: View {
    public enum Topic {
        case boardTemplates, calendarTemplates, savedTasks, carryover

        fileprivate var name: String {
            switch self {
            case .boardTemplates, .calendarTemplates: "작업 묶음"
            case .savedTasks: "저장한 작업"
            case .carryover: "이월함"
            }
        }

        fileprivate var identifier: String {
            switch self {
            case .boardTemplates, .calendarTemplates: "template-help"
            case .savedTasks: "saved-task-help"
            case .carryover: "carryover-help"
            }
        }
    }

    private let topic: Topic
    @State private var isPresented = false

    public init(_ topic: Topic) { self.topic = topic }

    public var body: some View {
        Button { isPresented = true } label: {
            Image(systemName: "questionmark.circle")
                #if os(macOS)
                .font(.title3)
                .frame(minWidth: 32, minHeight: 32)
                #endif
                .contentShape(Rectangle())
        }
        #if os(macOS)
        .buttonStyle(.plain)
        .foregroundStyle(AppTheme.accent)
        .help("\(topic.name) 도움말")
        #endif
        .accessibilityLabel("\(topic.name) 도움말")
        .accessibilityIdentifier(topic.identifier)
        .sheet(isPresented: $isPresented) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        switch topic {
                        case .boardTemplates, .calendarTemplates: templateHelp
                        case .savedTasks: savedTaskHelp
                        case .carryover: carryoverHelp
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
                .background(AppTheme.background)
                .navigationTitle("\(topic.name) 도움말")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("닫기") { isPresented = false }
                            .accessibilityLabel("도움말 닫기")
                            .accessibilityIdentifier("feature-help-close")
                    }
                }
            }
            .foregroundStyle(AppTheme.primaryText)
            .tint(AppTheme.accent)
            #if os(macOS)
            .frame(width: 480, height: 480)
            #else
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #endif
        }
    }

    @ViewBuilder private var templateHelp: some View {
        tip("square.grid.3x3", "자주 하는 일을 한 묶음으로",
            "오른쪽 위 +를 눌러 ‘아침 준비’처럼 이름을 짓고 산책, 아침 식사 등 함께 할 일을 넣어 보세요. 일상이나 업무로 분류하면 찾기 쉬워요.")
        if topic == .calendarTemplates {
            tip("calendar", "여러 날짜에 배치하기",
                "묶음의 ‘날짜 선택’을 누르고 달력에서 원하는 날을 모두 고르세요. 날짜를 다시 누르면 선택이 풀려요. 작업 수를 확인한 뒤 추가하세요.")
        } else {
            tip("calendar", "선택한 보드에 추가하기",
                "묶음의 추가 버튼을 누르면 보고 있는 날짜에 작업이 생겨요. 여러 날짜에 넣으려면 달력 위쪽에서 작업 묶음 배치를 여세요.")
        }
        tip("slider.horizontal.3", "이번에만 다르게 쓰기",
            "묶음 이름을 누르고 ‘이번에만 조정’을 선택하세요. 이번에 추가할 작업만 바뀌고 원래 묶음은 그대로 남아요.")
        tip("text.cursor", "입력어로 한 번에 추가하기",
            "묶음 편집에서 빠른 입력어를 ‘아침’으로 정해 보세요. 보드의 할 일에 /아침을 입력하고 추가하면 같은 제목의 작업을 제외하고 바로 들어가요.")
    }

    @ViewBuilder private var savedTaskHelp: some View {
        tip("bookmark", "자주 쓰는 작업 저장하기",
            "카드의 책갈피를 누르거나 여기서 +를 눌러 새로 저장하세요. 메모, 예상 시간, 체크리스트도 함께 저장돼요.")
        tip("calendar.badge.plus", "원하는 날짜에 꺼내 쓰기",
            "일상이나 업무 같은 분류로 찾은 뒤 ‘이 날짜에 추가’를 누르세요. 보드에 추가한 작업은 따로 편집하고 완료할 수 있어요.")
        tip("checkmark.circle", "완료 횟수와 마지막 완료일",
            "꺼내 쓴 카드를 완료하면 한 장당 한 번씩 세요. 같은 카드를 다시 완료하면 마지막 완료일만 바뀌어요. 완료를 실행 취소하면 방금 기록한 완료도 빠져요.")
        tip("text.cursor", "입력어로 빠르게 추가하기",
            "작업 편집에서 빠른 입력어를 ‘운동’으로 정해 보세요. 보드의 할 일에 /운동을 입력하고 추가하면 바로 들어가요.")
        tip("bookmark.slash", "저장 해제와 다시 등록",
            "책갈피를 다시 누르면 목록에서 빠져도 날짜별 작업은 남아요. 관리 메뉴의 ‘저장 해제한 작업’에서 다시 등록할 수 있어요.")
    }

    @ViewBuilder private var carryoverHelp: some View {
        tip("tray", "지난 날짜에 남은 일 확인하기",
            "어제까지 끝내지 못한 작업이 모여 있어요. 작업 아래 날짜는 원래 계획한 날이에요. 목록을 열어도 날짜는 바뀌지 않아요.")
        #if os(iOS)
        tip("arrow.right.circle", "오늘 보드로 옮기기",
            "작업을 누르면 오늘 할 일로 옮겨져요. 전부 옮기려면 ‘모두 오늘로 이월’을 누르고 작업 수를 확인하세요. 원래 날짜에 복사본이 남지 않아요.")
        #else
        tip("arrow.down.to.line", "오늘 보드로 옮기기",
            "작업 옆 ‘오늘로’를 누르면 오늘 할 일로 옮겨져요. 원래 날짜에 복사본이 남지 않아요.")
        #endif
        tip("checkmark.circle", "이미 모두 끝냈다면",
            "‘원래 날짜에 모두 완료’를 누르고 작업 수를 확인하세요. 완료하면 각 작업은 원래 계획한 날짜에 기록돼요. 예정된 알림은 중지되고 설정 기록은 남아요.")
    }

    private func tip(_ symbol: String, _ heading: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(heading, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(AppTheme.accent)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.body).lineSpacing(3)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
