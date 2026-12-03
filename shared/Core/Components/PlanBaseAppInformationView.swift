#if os(iOS) || os(macOS)
import Foundation
import SwiftUI

/// Public contact and policy destinations are supplied by the app's operator.
/// Reading this screen does not load personal records or send a support request.
@available(watchOS 11, *)
public struct PlanBaseAppInformationView: View {
    private let operatorName: String
    private let supportEmail: String
    private let privacyPolicyURL: URL
    private let supportURL: URL
    @Environment(\.dismiss) private var dismiss

    public init(
        operatorName: String,
        supportEmail: String,
        privacyPolicyURL: URL,
        supportURL: URL
    ) {
        self.operatorName = operatorName
        self.supportEmail = supportEmail
        self.privacyPolicyURL = privacyPolicyURL
        self.supportURL = supportURL
    }

    public var body: some View {
        NavigationStack {
            List {
                Section("앱 정보") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PlanBase")
                            .font(.title2.bold())
                        Text("계획과 기록을 차곡차곡 정리하는 앱")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                        if let versionDescription {
                            Text(versionDescription)
                                .font(.footnote)
                                .foregroundStyle(AppTheme.secondaryText)
                                .accessibilityIdentifier("app-information-version")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    informationRow("운영자", value: operatorName)
                }
                .listRowBackground(AppTheme.panel)

                Section {
                    destinationLink("개인정보처리방침 원문", symbol: "hand.raised", url: privacyPolicyURL)
                        .accessibilityIdentifier("app-information-privacy-policy")
                    destinationLink("지원 페이지", symbol: "questionmark.circle", url: supportURL)
                        .accessibilityIdentifier("app-information-support")
                    if let supportEmailURL {
                        Link(destination: supportEmailURL) {
                            Label("이메일 문의", systemImage: "envelope")
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: PlanBaseControlMetrics.minimumTargetSize,
                                   alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("이메일 문의, \(supportEmail)")
                        .accessibilityHint("메일 앱에서 문의 내용을 직접 작성합니다. 자동으로 전송하지 않습니다.")
                        .accessibilityIdentifier("app-information-support-email")
                        informationRow("문의 이메일 주소", value: supportEmail)
                    } else {
                        informationRow("이메일 문의", value: supportEmail)
                            .accessibilityIdentifier("app-information-support-email")
                    }
                } header: {
                    Text("개인정보와 지원")
                } footer: {
                    Text("웹 링크는 브라우저에서 열립니다. 문의를 열어도 개인 기록이나 백업 파일이 자동으로 첨부되거나 전송되지 않습니다.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(AppTheme.panel)

                Section {
                    privacySummary
                } header: {
                    Text("개인정보 처리 요약")
                } footer: {
                    Text("이 요약은 인터넷 연결 없이도 읽을 수 있습니다. 전체 개인정보처리방침은 위 원문 링크에서 확인해 주세요.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(AppTheme.panel)
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .foregroundStyle(AppTheme.primaryText)
            .tint(AppTheme.accent)
            .navigationTitle("앱 정보")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }
                        .accessibilityIdentifier("app-information-close")
                }
            }
            .accessibilityIdentifier("app-information-content")
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 620, minHeight: 360)
        #endif
    }

    @ViewBuilder
    private var privacySummary: some View {
        summaryRow("이 기기의 기록", symbol: "internaldrive",
            text: "작업, 일정, 회고, 메모와 첨부 사진 등은 이 기기의 앱 저장소에 보관됩니다. 이전 버전에서 작성한 필기는 보존되며 현재 화면에서는 읽기 전용으로 볼 수 있습니다.")
        summaryRow("개인 iCloud 동기화", symbol: "icloud",
            text: "iCloud를 사용할 수 있으면 개인 기록은 CloudKit의 비공개 저장소를 통해 같은 Apple 계정의 지원 기기 사이에서 동기화됩니다. 동기화 상태는 계정과 네트워크 상태에 따라 달라질 수 있습니다.")
        summaryRow("테마 설정", symbol: "paintpalette",
            text: "선택한 테마와 활동 그래프 설정은 기기에 저장되며, iCloud 키-값 저장소를 통해 같은 Apple 계정의 기기 사이에서 공유될 수 있습니다.")
        summaryRow("위젯과 Live Activity", symbol: "rectangle.3.group",
            text: "앱은 위젯과 기능을 공유하기 위해 이 기기의 App Group 저장소에 표시용 정보를 기록합니다. 기기에 따라 작업 제목, 날짜와 진행 상태 등이 위젯이나 Live Activity에 표시될 수 있습니다.")
        #if os(macOS)
        summaryRow("집중 알림", symbol: "bell",
            text: "알림을 허용하면 집중 종료 알림을 Mac에 예약합니다. 작업 알림은 iPhone·iPad 앱에서 제공합니다. 알림 허용 여부와 표시 방식은 시스템 설정에서 관리할 수 있습니다.")
        #else
        summaryRow("작업과 집중 알림", symbol: "bell",
            text: "알림을 허용하면 작업 알림과 집중 종료 알림을 이 기기에서 예약합니다. 알림 허용 여부와 표시 방식은 시스템 설정에서 관리할 수 있습니다.")
        #endif
        summaryRow("선택한 사진", symbol: "photo",
            text: "회고에 추가할 사진은 시스템 사진 또는 파일 선택창에서 직접 고릅니다. 선택한 사진은 회고의 첨부 파일로 복사되어 보관되며, iCloud 동기화가 사용 중이면 다른 지원 기기에도 동기화될 수 있습니다.")
        summaryRow("내보낸 백업 파일", symbol: "externaldrive",
            text: "백업에는 글, 기록과 첨부 사진 등 원본 데이터가 포함될 수 있습니다. 저장 위치와 공유 대상은 사용자가 선택합니다. 내보낸 파일은 앱 안의 기록 삭제와 별도로 보관되므로 사용자가 직접 관리해야 합니다.")
        summaryRow("기기별 집중 타이머", symbol: "timer",
            text: "진행 중인 집중 타이머는 기기별로 관리됩니다. 종료된 집중 기록은 다른 개인 기록과 함께 저장되며 iCloud로 동기화될 수 있습니다.")
        summaryRow("기록 관리와 삭제", symbol: "trash",
            text: "각 화면의 삭제 기능으로 해당 기록을 관리할 수 있습니다. 작업을 삭제한 뒤에도 완료 활동 등 별도의 기록이 남을 수 있습니다. 내보낸 백업 파일은 해당 파일을 보관한 위치에서 별도로 관리해 주세요.")
    }

    private func informationRow(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(value)
                .font(.callout)
                .textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func summaryRow(_ title: String, symbol: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
            Text(text)
                .font(.callout)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    private func destinationLink(_ title: String, symbol: String, url: URL) -> some View {
        Link(destination: url) {
            Label(title, systemImage: symbol)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: PlanBaseControlMetrics.minimumTargetSize,
                       alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityHint("브라우저에서 웹페이지를 엽니다.")
    }

    private var supportEmailURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        return components.url
    }

    private var versionDescription: String? {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return switch (version, build) {
        case let (version?, build?): "버전 \(version) (\(build))"
        case let (version?, nil): "버전 \(version)"
        case let (nil, build?): "빌드 \(build)"
        case (nil, nil): nil
        }
    }
}
#endif
