#if os(iOS) || os(macOS)
import Foundation
import SwiftData
import SwiftUI

public struct BackupExportOptions: Sendable {
    public let photos: BackupPhotoChoice

    public let password: BackupPassword?

    public init(photos: BackupPhotoChoice, password: BackupPassword? = nil) {
        self.photos = photos
        self.password = password
    }

    public func successMessage(_ result: BackupSizeEstimate) -> String {
        let detail = photoSummary(result)
        return password == nil ? detail : "비밀번호로 보호했습니다. " + detail
    }

    private func photoSummary(_ result: BackupSizeEstimate) -> String {
        if photos == .exclude { return "회고 사진을 제외한 백업을 내보냈습니다. 앱의 원본은 그대로입니다." }
        if result.isSplit {
            return "사진 원본 \(result.photoCount)장을 \(result.partCount)개로 나눠 한 백업에 담았습니다. 복원할 때 패키지 전체를 선택하세요."
        }
        return "이미지 원본을 포함한 백업을 내보냈습니다."
    }
}

public struct BackupExportOptionsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var estimate: BackupSizeEstimate?
    @State private var choice = BackupPhotoChoice.originals
    @State private var errorMessage: String?
    @State private var generation = 0
    private enum Field: Hashable { case original, confirmation }
    @FocusState private var focus: Field?
    @State private var protect = false
    @State private var password = ""
    @State private var confirmation = ""

    private var valid: Bool {
        !protect || (password == confirmation && BackupPassword.accepts(password))
    }

    private func clearInput() {
        focus = nil
        password = ""
        confirmation = ""
    }

    private let onConfirm: (BackupExportOptions) -> Void

    public init(onConfirm: @escaping (BackupExportOptions) -> Void) {
        self.onConfirm = onConfirm
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("백업 범위") {
                    Text("작업과 체크리스트, 저장한 작업과 분류, 일정, 작업 묶음, 메모와 필기, 회고와 활동 기록을 담습니다.")
                    Text("저장 위치와 공유 대상을 확인하세요. 보호를 끄면 파일을 받은 사람이 내용을 읽을 수 있습니다.")
                        .accessibilityIdentifier("backup-sharing-warning")
                    if let estimate {
                        estimateSection(estimate)
                    } else if let errorMessage {
                        Text(errorMessage)
                        Button("다시 계산") { generation += 1 }
                    } else {
                        ProgressView("사진 용량 계산 중")
                    }
                }
                if let estimate {
                    Section("회고 사진") {
                        Picker("포함할 사진", selection: $choice) {
                            Text(estimate.isSplit ? "원본 분할" : "원본 포함").tag(BackupPhotoChoice.originals)
                            Text("사진 제외").tag(BackupPhotoChoice.exclude)
                        }
                        .pickerStyle(.segmented)
                        if choice == .exclude {
                            Text("사진 원본은 파일에 담지 않습니다. 앱의 사진은 그대로 유지됩니다.")
                        } else if estimate.isSplit {
                            Text("원본 그대로 \(estimate.partCount)개로 나눠 한 파일에 담습니다. 파일을 풀거나 일부만 옮기면 복원할 수 없습니다.")
                        }
                    }
                    Section("개인정보 보호") {
                        Button {
                            protect.toggle()
                            if !protect { clearInput() }
                        } label: {
                            HStack {
                                Text("비밀번호로 보호")
                                Spacer()
                                Image(systemName: protect ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(protect ? Color.accentColor : .secondary)
                                    .imageScale(.large)
                            }
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(protect ? "켜짐" : "꺼짐")
                        .accessibilityAddTraits(protect ? .isSelected : [])
                        .accessibilityIdentifier("backup-protection-toggle")
                        if protect {
                            Text("비밀번호를 잊으면 복구할 수 없습니다. 비밀번호는 파일과 따로 보관하세요.")
                                .accessibilityIdentifier("backup-password-warning")
                            Text("복원하려면 암호화 백업을 지원하는 PlanBase가 필요합니다.")
                                .font(.footnote)
                            SecureField("비밀번호 8자 이상", text: $password)
                                .focused($focus, equals: .original)
                                .submitLabel(.next)
                                .onSubmit { focus = .confirmation }
                                .accessibilityIdentifier("backup-password")
                            SecureField("비밀번호 확인", text: $confirmation)
                                .focused($focus, equals: .confirmation)
                                .submitLabel(.done)
                                .onSubmit { focus = nil }
                                .accessibilityIdentifier("backup-password-confirm")
                            if !password.isEmpty, !BackupPassword.accepts(password) {
                                Text("공백만으로 만들 수 없습니다. 8자 이상, 1,024바이트 이내로 입력하세요.")
                                    .foregroundStyle(.secondary)
                            } else if !confirmation.isEmpty && password != confirmation {
                                Text("비밀번호가 일치하지 않습니다.").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("백업 내보내기")
            #if os(iOS)
            .planBaseKeyboardActions(isPresented: focus != nil) {
                if focus == .original {
                    Button("다음") { focus = .confirmation }
                        .accessibilityIdentifier("backup-password-next")
                }
                Button("키보드 닫기") { focus = nil }
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("계속") {
                        let input = protect ? BackupPassword(password) : nil
                        guard !protect || (input != nil && password == confirmation) else { return }
                        clearInput()
                        onConfirm(.init(photos: choice, password: input))
                        dismiss()
                    }
                    .disabled(estimate == nil || !valid)
                    .accessibilityIdentifier("backup-export-confirm")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
        .onDisappear(perform: clearInput)
        .task(id: generation) {
            errorMessage = nil
            do { estimate = try await BackupTransferService.estimate(in: context) }
            catch is CancellationError { return }
            catch { errorMessage = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func estimateSection(_ estimate: BackupSizeEstimate) -> some View {
        let mib = Double(estimate.photoBytes) / 1_048_576
        Text("사진 \(estimate.photoCount)장 · 예상 \(String(format: "%.1f", mib)) MiB")
            .accessibilityIdentifier("backup-photo-estimate")
        if estimate.excessBytes > 0 {
            Text("한 묶음의 기준인 200 MiB를 \(estimate.excessBytes.formatted())바이트 초과합니다.")
                .accessibilityIdentifier("backup-photo-excess")
        }
        Text("사진 외에 기록과 필기 데이터를 저장할 공간이 더 필요합니다.")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

public struct BackupTransferProgressView: View {
    private let onCancel: () -> Void

    public init(onCancel: @escaping () -> Void) { self.onCancel = onCancel }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.15).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView()
                Text("백업 처리 중")
                Button("취소", role: .cancel, action: onCancel).buttonStyle(.bordered)
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}
#endif
