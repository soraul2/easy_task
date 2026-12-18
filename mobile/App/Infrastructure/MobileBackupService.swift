#if os(iOS)
import Combine
import Foundation
import PlanBaseCore
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum MobileBackupServiceError: LocalizedError, Equatable {
    case securityScopedAccessDenied
    case unsupportedSelection(String)
    case invalidBackupFormat
    case fileOperation(String)

    var errorDescription: String? {
        switch self {
        case .securityScopedAccessDenied:
            "선택한 파일에 안전하게 접근할 수 없습니다."
        case .unsupportedSelection(let fileName):
            "지원하지 않는 백업 파일입니다. file=\(fileName)"
        case .invalidBackupFormat:
            "백업 파일 형식이 올바르지 않거나 손상되었습니다. PlanBase에서 다시 내보낸 파일을 선택해 주세요."
        case .fileOperation(let description):
            "백업 파일 처리에 실패했습니다. \(description)"
        }
    }
}

struct MobileBackupExportArtifact: Equatable, Sendable {
    let packageURL: URL
    let cleanupDirectoryURL: URL
    let message: String
}

struct MobileBackupPreparedImport: Sendable {
    let url: URL
    let cleanupDirectoryURL: URL
}

@MainActor
protocol MobileBackupFileAdapter {
    func prepareImport(from sourceURL: URL) async throws -> MobileBackupPreparedImport
    func prepareExport(
        context: ModelContext, options: BackupExportOptions, suggestedFileName: String
    ) async throws -> MobileBackupExportArtifact
    func cleanup(directoryURL: URL) async
}

@MainActor
final class SystemMobileBackupFileAdapter: MobileBackupFileAdapter {
    func prepareImport(from sourceURL: URL) async throws -> MobileBackupPreparedImport {
        guard sourceURL.startAccessingSecurityScopedResource() else {
            throw MobileBackupServiceError.securityScopedAccessDenied
        }
        defer { sourceURL.stopAccessingSecurityScopedResource() }

        let ext = sourceURL.pathExtension.lowercased()
        guard ext == "easytaskbackup" || ext == "json" else {
            throw MobileBackupServiceError.unsupportedSelection(sourceURL.lastPathComponent)
        }

        // Keep one stable, protected copy from the file provider for verification
        // and the subsequent merge. The coordinator removes it on every exit.
        let job = Swift.Task.detached(priority: .userInitiated) {
            let files = FileManager.default
            let directory = files.temporaryDirectory
                .appendingPathComponent("PlanBaseMobileImport-\(UUID().uuidString)", isDirectory: true)
            let url = directory.appendingPathComponent("selection.\(ext)", isDirectory: ext != "json")
            do {
                try Swift.Task.checkCancellation()
                try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                          attributes: [.protectionKey: FileProtectionType.complete])
                try files.copyItem(at: sourceURL, to: url)
                try Swift.Task.checkCancellation()
                return MobileBackupPreparedImport(url: url, cleanupDirectoryURL: directory)
            } catch {
                try? files.removeItem(at: directory)
                throw error
            }
        }
        return try await withTaskCancellationHandler {
            try await job.value
        } onCancel: {
            job.cancel()
        }
    }

    func prepareExport(
        context: ModelContext, options: BackupExportOptions, suggestedFileName: String
    ) async throws -> MobileBackupExportArtifact {
        let files = FileManager.default
        let directory = files.temporaryDirectory
            .appendingPathComponent("PlanBaseMobileExport-\(UUID().uuidString)", isDirectory: true)
        let url = directory.appendingPathComponent(suggestedFileName, isDirectory: true)
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                      attributes: [.protectionKey: FileProtectionType.complete])
            let estimate = try await BackupTransferService.export(
                from: context, to: url, photos: options.photos, password: options.password
            )
            try Swift.Task.checkCancellation()
            return MobileBackupExportArtifact(packageURL: url, cleanupDirectoryURL: directory,
                                              message: options.successMessage(estimate))
        } catch {
            await cleanup(directoryURL: directory)
            throw error
        }
    }

    func cleanup(directoryURL: URL) async {
        await Swift.Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: directoryURL)
        }.value
    }
}

enum MobileBackupPickerRequest: Identifiable, Equatable {
    case importBackup
    case exportBackup(MobileBackupExportArtifact)

    var id: String {
        switch self {
        case .importBackup:
            "import"
        case .exportBackup(let artifact):
            "export-\(artifact.packageURL.path)"
        }
    }
}

enum MobileBackupPickerResult: Equatable {
    case selected(URL)
    case cancelled
    case failed(String)
}

struct MobileBackupNotice: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case failure
    }

    let id = UUID()
    let kind: Kind
    let message: String

    static func == (lhs: MobileBackupNotice, rhs: MobileBackupNotice) -> Bool {
        lhs.kind == rhs.kind && lhs.message == rhs.message
    }
}

@MainActor
final class MobileBackupCoordinator: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var operation: Swift.Task<Void, Never>?

    func cancelOperation() { operation?.cancel() }
    @Published var pickerRequest: MobileBackupPickerRequest?
    @Published var notice: MobileBackupNotice?
    @Published var isConfirmingFocusTerminationForImport = false

    private let fileAdapter: any MobileBackupFileAdapter
    private var outstandingRequest: MobileBackupPickerRequest?
    private var focusSnapshotPendingImport: FocusActiveSessionSnapshot?
    private var pendingUnlock: MobileBackupPreparedImport?
    @Published var showsUnlock = false
    @Published private(set) var unlockError: String?

    init(fileAdapter: (any MobileBackupFileAdapter)? = nil) {
        self.fileAdapter = fileAdapter ?? SystemMobileBackupFileAdapter()
    }

    func requestImport() {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        outstandingRequest = .importBackup
        pickerRequest = .importBackup
    }

    func requestImport(context _: ModelContext) {
        guard !isBusy else { return }
        notice = nil
        focusSnapshotPendingImport = nil
        if PlanBaseLaunchEnvironment.isUITesting { requestImport(); return }
        do {
            guard let snapshot = try FocusSessionService.activeSnapshot() else {
                requestImport()
                return
            }
            focusSnapshotPendingImport = snapshot
            isConfirmingFocusTerminationForImport = true
        } catch {
            finishWithFailure(error)
        }
    }

    func confirmFocusForImport() {
        guard focusSnapshotPendingImport != nil else { return }
        isConfirmingFocusTerminationForImport = false
        requestImport()
    }

    func cancelFocusTerminationForImport() {
        isConfirmingFocusTerminationForImport = false
        focusSnapshotPendingImport = nil
    }

    func requestExport(context: ModelContext, options: BackupExportOptions) {
        guard !isBusy else { return }
        isBusy = true
        notice = nil

        operation = Swift.Task { @MainActor in
            defer { operation = nil }
            do {
                let artifact = try await fileAdapter.prepareExport(
                    context: context, options: options,
                    suggestedFileName: "planbase-backup-\(DayKey.today).easytaskbackup"
                )
                guard !Swift.Task.isCancelled else {
                    await fileAdapter.cleanup(directoryURL: artifact.cleanupDirectoryURL)
                    isBusy = false
                    return
                }
                outstandingRequest = .exportBackup(artifact)
                pickerRequest = outstandingRequest
            } catch is CancellationError {
                isBusy = false
            } catch {
                finishWithFailure(error)
            }
        }
    }

    func handlePickerResult(
        _ result: MobileBackupPickerResult,
        for request: MobileBackupPickerRequest,
        context: ModelContext
    ) {
        // The sheet binding may clear before UIKit delivers the selected URL.
        // The picker bridge owns the terminal result.
        guard outstandingRequest == request else { return }
        outstandingRequest = nil
        pickerRequest = nil

        switch request {
        case .importBackup:
            switch result {
            case .selected(let url):
                operation = Swift.Task { @MainActor in
                    defer { operation = nil }
                    await importSelectedURL(url, context: context)
                }
            case .cancelled:
                focusSnapshotPendingImport = nil
                isBusy = false
            case .failed(let message):
                finishWithFailure(MobileBackupServiceError.fileOperation(message))
            }

        case .exportBackup(let artifact):
            Swift.Task { @MainActor in
                await fileAdapter.cleanup(directoryURL: artifact.cleanupDirectoryURL)

                switch result {
                case .selected:
                    notice = MobileBackupNotice(
                        kind: .success,
                        message: artifact.message
                    )
                case .cancelled:
                    break
                case .failed(let message):
                    notice = MobileBackupNotice(
                        kind: .failure,
                        message: MobileBackupServiceError
                            .fileOperation(message)
                            .localizedDescription
                    )
                }
                isBusy = false
            }
        }
    }

    func importSelectedURL(_ url: URL, context: ModelContext) async {
        do {
            let prepared = try await fileAdapter.prepareImport(from: url)
            await restore(prepared, password: nil, context: context)
        } catch is CancellationError {
            focusSnapshotPendingImport = nil
            isBusy = false
        } catch {
            finishWithFailure(error)
        }
    }

    func unlock(_ password: BackupPassword, context: ModelContext) {
        guard let prepared = pendingUnlock, operation == nil else { return }
        unlockError = nil
        operation = Swift.Task { @MainActor in
            defer { operation = nil }
            await restore(prepared, password: password, context: context)
        }
    }

    func cancelUnlock() {
        if let operation {
            operation.cancel()
        } else if let prepared = pendingUnlock {
            operation = Swift.Task { @MainActor in
                defer { operation = nil }
                await finishImport(prepared)
            }
        }
    }

    private func restore(
        _ prepared: MobileBackupPreparedImport, password: BackupPassword?, context: ModelContext
    ) async {
        do {
            let focus = PlanBaseLaunchEnvironment.isUITesting ? nil :
                BackupFocusAuthorization(confirmed: focusSnapshotPendingImport)
            let result = try await BackupTransferService.restore(
                from: prepared.url, into: context, password: password, focus: focus
            )
            await finishImport(prepared)
            notice = MobileBackupNotice(kind: .success, message: result.message)
        } catch let error as BackupProtectionError
                    where !Swift.Task.isCancelled && (error == .passwordRequired || error == .authenticationFailed) {
            pendingUnlock = prepared
            unlockError = error == .passwordRequired ? nil : error.localizedDescription
            showsUnlock = true
        } catch {
            await finishImport(prepared)
            if error is CancellationError || Swift.Task.isCancelled { return }
            if error is DecodingError { finishWithFailure(MobileBackupServiceError.invalidBackupFormat) }
            else { finishWithFailure(error) }
        }
    }

    private func finishImport(_ prepared: MobileBackupPreparedImport) async {
        pendingUnlock = nil
        showsUnlock = false
        unlockError = nil
        focusSnapshotPendingImport = nil
        await fileAdapter.cleanup(directoryURL: prepared.cleanupDirectoryURL)
        isBusy = false
    }

    private func finishWithFailure(_ error: Error) {
        focusSnapshotPendingImport = nil
        outstandingRequest = nil
        pickerRequest = nil
        isBusy = false
        notice = MobileBackupNotice(
            kind: .failure,
            message: error.localizedDescription
        )
    }
}

struct MobileBackupUnlockView: View {
    @Environment(\.modelContext) private var context
    @ObservedObject var coordinator: MobileBackupCoordinator
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("백업을 내보낼 때 설정한 비밀번호를 입력하세요. 잊은 비밀번호는 복구할 수 없습니다.")
                    SecureField("비밀번호", text: $password)
                        .accessibilityIdentifier("backup-unlock-password")
                        .disabled(coordinator.operation != nil)
                    if let message = coordinator.unlockError {
                        Text(message).foregroundStyle(.red)
                            .accessibilityIdentifier("backup-unlock-error")
                    }
                    if coordinator.operation != nil { ProgressView("백업 확인 중") }
                }
            }
            .navigationTitle("백업 잠금 해제")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        password = ""
                        coordinator.cancelUnlock()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("가져오기") {
                        guard let input = BackupPassword(password) else { return }
                        password = ""
                        coordinator.unlock(input, context: context)
                    }
                    .accessibilityIdentifier("backup-unlock-confirm")
                    .disabled(!BackupPassword.accepts(password) || coordinator.operation != nil)
                }
            }
        }
        .onDisappear { password = "" }
        .interactiveDismissDisabled()
    }
}

struct MobileBackupDocumentPicker: UIViewControllerRepresentable {
    let request: MobileBackupPickerRequest
    let onComplete: @MainActor (MobileBackupPickerResult) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onComplete: onComplete)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        switch request {
        case .importBackup:
            picker = UIDocumentPickerViewController(
                forOpeningContentTypes: [
                    Self.backupPackageType,
                    .json
                ],
                asCopy: false
            )
            picker.allowsMultipleSelection = false
        case .exportBackup(let artifact):
            picker = UIDocumentPickerViewController(
                forExporting: [artifact.packageURL],
                asCopy: true
            )
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(
        _ uiViewController: UIDocumentPickerViewController,
        context: Context
    ) {}

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private var onComplete: (@MainActor (MobileBackupPickerResult) -> Void)?

        init(onComplete: @escaping @MainActor (MobileBackupPickerResult) -> Void) {
            self.onComplete = onComplete
        }

        deinit {
            // Some Files sheets allow a swipe dismissal without sending a
            // cancellation. The picker delegate is weak. Once it goes away
            // a late selection can no longer arrive. Leave SwiftUI teardown
            // before changing the published state or cleaning the export.
            if let onComplete {
                Swift.Task { @MainActor in onComplete(.cancelled) }
            }
        }

        private func finish(_ result: MobileBackupPickerResult) {
            let completion = onComplete
            onComplete = nil
            completion?(result)
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            guard let url = urls.first else {
                finish(.failed("선택한 파일을 확인할 수 없습니다."))
                return
            }
            finish(.selected(url))
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish(.cancelled)
        }
    }

    private static let backupPackageType = UTType(
        exportedAs: PlanBaseCompatibility.backupPackageUTI,
        conformingTo: .package
    )
}
#endif
