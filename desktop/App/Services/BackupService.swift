import AppKit
import PlanBaseCore
import Foundation
import SwiftData
import UniformTypeIdentifiers

enum BackupServiceResult {
    case completed(String)
    case cancelled
}

enum BackupService {
    @MainActor
    static func exportPackage(context: ModelContext, options: BackupExportOptions) async throws -> BackupServiceResult {
        guard let url = chooseExportLocation() else { return .cancelled }
        let estimate = try await BackupTransferService.export(
            from: context, to: url, photos: options.photos, password: options.password
        )
        return .completed(options.successMessage(estimate))
    }

    @MainActor
    static func importBackup(context: ModelContext) async throws -> BackupServiceResult {
        guard let url = chooseImportLocation() else { return .cancelled }
        try FocusSessionService.retireLegacy(in: context)
        let focus = BackupFocusAuthorization(confirmed: nil)
        var password: BackupPassword?
        let result: BackupTransferResult
        while true {
            try Swift.Task.checkCancellation()
            do {
                result = try await BackupTransferService.restore(
                    from: url, into: context, password: password, focus: focus
                )
                break
            } catch let error as BackupProtectionError
                        where error == .passwordRequired || error == .authenticationFailed {
                try Swift.Task.checkCancellation()
                guard let input = askForPassword(error) else { return .cancelled }
                password = input
            }
        }
        password = nil
        if !result.needsRefresh, !result.needsFocusReview, let names = result.legacyImageNames {
            let missingCount = names.filter {
                !FileManager.default.fileExists(atPath: DiaryImageStore.imageURL(for: $0).path)
            }.count
            if missingCount > 0 {
                return .completed("JSON 백업을 가져왔습니다. 포함되지 않은 이미지 원본 \(missingCount)개를 확인하세요.")
            }
            return .completed("JSON 백업을 가져왔습니다.")
        }
        return .completed(result.message)
    }

    @MainActor
    private static func chooseExportLocation() -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [backupPackageType]
        panel.nameFieldStringValue = "planbase-backup-\(DayKey.today).easytaskbackup"
        panel.isExtensionHidden = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    private static func chooseImportLocation() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [backupPackageType, .json]
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    private static func askForPassword(_ error: BackupProtectionError) -> BackupPassword? {
        let alert = NSAlert()
        alert.messageText = "백업 잠금 해제"
        alert.informativeText = error.localizedDescription + " 잊은 비밀번호는 복구할 수 없습니다."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        field.placeholderString = "비밀번호"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "가져오기")
        alert.addButton(withTitle: "취소")
        defer { field.stringValue = "" }
        while alert.runModal() == .alertFirstButtonReturn {
            if let input = BackupPassword(field.stringValue) { return input }
            field.stringValue = ""
            alert.informativeText = "내보낼 때 설정한 비밀번호를 8자 이상 입력해 주세요."
        }
        return nil
    }

    private static let backupPackageType = UTType(
        exportedAs: "com.soraul2.easytask.backup-package",
        conformingTo: .package
    )
}
