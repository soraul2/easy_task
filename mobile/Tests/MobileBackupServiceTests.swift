import Foundation
import PlanBaseCore
import SwiftData
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import PlanBase

@MainActor
private final class FakeMobileBackupFileAdapter: MobileBackupFileAdapter {
    var preparedImport: MobileBackupPreparedImport?
    var importError: Error?
    var exportArtifact: MobileBackupExportArtifact?
    var exportError: Error?
    var prepareImportCount = 0
    var prepareExportCount = 0
    var cleanedDirectoryURLs: [URL] = []

    func prepareImport(from sourceURL: URL) async throws -> MobileBackupPreparedImport {
        prepareImportCount += 1
        if let importError {
            throw importError
        }
        guard let preparedImport else {
            throw MobileBackupServiceError.fileOperation("테스트 가져오기 결과 없음")
        }
        return preparedImport
    }

    func prepareExport(
        context: ModelContext, options: BackupExportOptions,
        suggestedFileName: String
    ) async throws -> MobileBackupExportArtifact {
        prepareExportCount += 1
        if let exportError {
            throw exportError
        }
        guard let exportArtifact else {
            throw MobileBackupServiceError.fileOperation("테스트 내보내기 결과 없음")
        }
        return exportArtifact
    }

    func cleanup(directoryURL: URL) async {
        cleanedDirectoryURLs.append(directoryURL)
    }
}

private final class NotificationCountBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedCount = 0

    var count: Int {
        lock.withLock { storedCount }
    }

    func increment() {
        lock.withLock {
            storedCount += 1
        }
    }
}

@MainActor
final class MobileBackupServiceTests: XCTestCase {
    func testExportedFilesUseCompleteProtectionWhenStorageReportsIt() async throws {
        let source = try PlanBaseContainerFactory.makeInMemory()
        let files = FileManager.default
        let adapter = SystemMobileBackupFileAdapter()
        let item = try await adapter.prepareExport(
            context: source.mainContext,
            options: .init(photos: .originals, password: try XCTUnwrap(BackupPassword("합성 비밀번호 001"))),
            suggestedFileName: "storage.easytaskbackup"
        )
        defer { try? files.removeItem(at: item.cleanupDirectoryURL) }
        func protection(_ url: URL) throws -> String? {
            let attributes = try files.attributesOfItem(atPath: url.path)
            if let value = attributes[.protectionKey] as? FileProtectionType { return value.rawValue }
            return attributes[.protectionKey] as? String
        }
        let control = item.cleanupDirectoryURL.appendingPathComponent("control")
        try Data([1]).write(to: control, options: .completeFileProtection)
        let reported = try protection(control)
        #if targetEnvironment(simulator)
        if reported == nil {
            throw XCTSkip("Simulator did not report the protection class of an independent .completeFileProtection control file. Run on an isolated physical device.")
        }
        #endif
        XCTAssertEqual(reported, FileProtectionType.complete.rawValue)
        for path in ["records.bin", "manifest.bin", "protection.bin"] {
            XCTAssertEqual(try protection(item.packageURL.appendingPathComponent(path)), FileProtectionType.complete.rawValue)
        }
    }

    func testProtectedPackageReusesOnlyEncryptedSelectionForRetryAndCleansAfterCancelOrSave() async throws {
        let source = try PlanBaseContainerFactory.makeInMemory()
        source.mainContext.insert(Memo(content: "합성 기록"))
        try source.mainContext.save()
        let input = try XCTUnwrap(BackupPassword("합성 비밀번호 001"))
        let password = try XCTUnwrap(BackupPassword("합성 비밀번호 002"))
        let files = FileManager.default
        let system = SystemMobileBackupFileAdapter()
        let item = try await system.prepareExport(
            context: source.mainContext, options: .init(photos: .originals, password: password),
            suggestedFileName: "protected.easytaskbackup"
        )
        defer { try? files.removeItem(at: item.cleanupDirectoryURL) }
        XCTAssertTrue(item.message.contains("비밀번호로 보호"))
        XCTAssertFalse(files.fileExists(atPath: item.packageURL.appendingPathComponent("records.json").path))
        let record = item.packageURL.appendingPathComponent("records.bin")
        XCTAssertNil(try Data(contentsOf: record).range(of: Data("합성 기록".utf8)))
        for cancel in [true, false] {
            let destination = try PlanBaseContainerFactory.makeInMemory()
            let context = destination.mainContext
            let adapter = FakeMobileBackupFileAdapter()
            adapter.preparedImport = .init(url: item.packageURL, cleanupDirectoryURL: item.cleanupDirectoryURL)
            let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
            let notifications = notificationCounter(for: context)
            defer { NotificationCenter.default.removeObserver(notifications.token) }
            coordinator.requestImport()
            coordinator.handlePickerResult(.selected(item.packageURL), for: .importBackup, context: context)
            await coordinator.operation?.value
            XCTAssertTrue(coordinator.showsUnlock)
            XCTAssertTrue(coordinator.isBusy)
            XCTAssertNil(coordinator.notice)
            coordinator.unlock(input, context: context)
            await coordinator.operation?.value
            XCTAssertTrue(coordinator.showsUnlock)
            XCTAssertEqual(coordinator.unlockError, BackupProtectionError.authenticationFailed.localizedDescription)
            XCTAssertTrue(adapter.cleanedDirectoryURLs.isEmpty)
            XCTAssertEqual(notifications.count.count, 0)
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<Memo>()), 0)
            if cancel {
                coordinator.cancelUnlock()
            } else {
                coordinator.unlock(password, context: context)
            }
            await coordinator.operation?.value
            XCTAssertEqual(adapter.prepareImportCount, 1)
            XCTAssertEqual(adapter.cleanedDirectoryURLs, [item.cleanupDirectoryURL])
            XCTAssertFalse(coordinator.showsUnlock)
            XCTAssertFalse(coordinator.isBusy)
            XCTAssertNil(coordinator.unlockError)
            XCTAssertEqual(notifications.count.count, cancel ? 0 : 1)
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<Memo>()), cancel ? 0 : 1)
            XCTAssertEqual(coordinator.notice?.kind, cancel ? nil : .success)
        }
        await system.cleanup(directoryURL: item.cleanupDirectoryURL)
        XCTAssertFalse(files.fileExists(atPath: item.cleanupDirectoryURL.path))
    }

    func testImportCancellationDoesNotReadFileOrShowError() throws {
        let adapter = FakeMobileBackupFileAdapter()
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let context = try PlanBaseContainerFactory.makeInMemory().mainContext

        coordinator.requestImport()
        coordinator.handlePickerResult(
            .cancelled,
            for: .importBackup,
            context: context
        )

        XCTAssertFalse(coordinator.isBusy)
        XCTAssertNil(coordinator.pickerRequest)
        XCTAssertNil(coordinator.notice)
        XCTAssertEqual(adapter.prepareImportCount, 0)
    }

    func testSecurityScopedAccessFailureLeavesStoreUnchangedAndPostsNoNotification() async throws {
        let adapter = FakeMobileBackupFileAdapter()
        adapter.importError = MobileBackupServiceError.securityScopedAccessDenied
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        context.insert(PlanBaseCore.Task(
            title: "기존 작업",
            plannedAt: Date(),
            order: 100
        ))
        try context.save()
        let notifications = notificationCounter(for: context)
        defer { NotificationCenter.default.removeObserver(notifications.token) }

        coordinator.requestImport()
        await coordinator.importSelectedURL(
            URL(fileURLWithPath: "/tmp/access-denied.easytaskbackup"),
            context: context
        )

        XCTAssertEqual(
            try context.fetch(FetchDescriptor<PlanBaseCore.Task>()).map(\.title),
            ["기존 작업"]
        )
        XCTAssertEqual(notifications.count.count, 0)
        XCTAssertEqual(coordinator.notice?.kind, .failure)
        XCTAssertEqual(adapter.prepareImportCount, 1)
    }

    func testImportCopyFailureLeavesStoreUnchangedAndPostsNoNotification() async throws {
        let adapter = FakeMobileBackupFileAdapter()
        adapter.importError = MobileBackupServiceError.fileOperation("임시 복사 실패")
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let notifications = notificationCounter(for: context)
        defer { NotificationCenter.default.removeObserver(notifications.token) }

        coordinator.requestImport()
        await coordinator.importSelectedURL(
            URL(fileURLWithPath: "/tmp/copy-failure.easytaskbackup"),
            context: context
        )

        XCTAssertTrue(
            try context.fetch(FetchDescriptor<PlanBaseCore.Task>()).isEmpty
        )
        XCTAssertEqual(notifications.count.count, 0)
        XCTAssertEqual(coordinator.notice?.kind, .failure)
        XCTAssertTrue(
            coordinator.notice?.message.contains("임시 복사 실패") == true
        )
    }

    func testSuccessfulPackageImportPostsOneNotificationAndCleansOnlyPreparedDirectory() async throws {
        let source = try PlanBaseContainerFactory.makeInMemory()
        let importedTask = PlanBaseCore.Task(
            title: "가져온 작업",
            plannedAt: Date(),
            order: 100
        )
        source.mainContext.insert(importedTask)
        try source.mainContext.save()
        let contents = try BackupPackageCodec.makeContents(
            context: source.mainContext
        )
        let cleanupURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: cleanupURL, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: cleanupURL) }
        let url = cleanupURL.appendingPathComponent("backup.easytaskbackup")
        try BackupPackageCodec.write(contents, to: url)
        let adapter = FakeMobileBackupFileAdapter()
        adapter.preparedImport = MobileBackupPreparedImport(
            url: url,
            cleanupDirectoryURL: cleanupURL
        )
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let destination = try PlanBaseContainerFactory.makeInMemory()
        let context = destination.mainContext
        let notifications = notificationCounter(for: context)
        defer { NotificationCenter.default.removeObserver(notifications.token) }

        coordinator.requestImport()
        await coordinator.importSelectedURL(
            URL(fileURLWithPath: "/tmp/valid.easytaskbackup"),
            context: context
        )

        XCTAssertEqual(
            try context.fetch(FetchDescriptor<PlanBaseCore.Task>()).map(\.title),
            ["가져온 작업"]
        )
        XCTAssertEqual(notifications.count.count, 1)
        XCTAssertEqual(adapter.cleanedDirectoryURLs, [cleanupURL])
        XCTAssertEqual(coordinator.notice?.kind, .success)
        XCTAssertTrue(
            coordinator.notice?.message.contains("데이터 1건") == true
        )
        XCTAssertFalse(coordinator.isBusy)
    }

    func testTamperedPackageLeavesStoreUnchangedAndPostsNoNotification() async throws {
        let source = try PlanBaseContainerFactory.makeInMemory()
        source.mainContext.insert(PlanBaseCore.Task(
            title: "변조된 백업 작업",
            plannedAt: Date(),
            order: 100
        ))
        try source.mainContext.save()
        let contents = try BackupPackageCodec.makeContents(
            context: source.mainContext
        )

        let cleanupURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: cleanupURL, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: cleanupURL) }
        let url = cleanupURL.appendingPathComponent("backup.easytaskbackup")
        try BackupPackageCodec.write(contents, to: url)
        let manifestURL = url.appendingPathComponent("manifest.json")
        var manifest = try String(contentsOf: manifestURL, encoding: .utf8)
        manifest = manifest.replacingOccurrences(of: contents.manifest.recordsSHA256, with: String(repeating: "0", count: 64))
        try Data(manifest.utf8).write(to: manifestURL)
        let adapter = FakeMobileBackupFileAdapter()
        adapter.preparedImport = MobileBackupPreparedImport(
            url: url,
            cleanupDirectoryURL: cleanupURL
        )
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let destination = try PlanBaseContainerFactory.makeInMemory()
        let context = destination.mainContext
        context.insert(PlanBaseCore.Task(
            title: "기존 작업",
            plannedAt: Date(),
            order: 100
        ))
        try context.save()
        let notifications = notificationCounter(for: context)
        defer { NotificationCenter.default.removeObserver(notifications.token) }

        coordinator.requestImport()
        await coordinator.importSelectedURL(
            URL(fileURLWithPath: "/tmp/tampered.easytaskbackup"),
            context: context
        )

        XCTAssertEqual(
            try context.fetch(FetchDescriptor<PlanBaseCore.Task>()).map(\.title),
            ["기존 작업"]
        )
        XCTAssertEqual(notifications.count.count, 0)
        XCTAssertEqual(adapter.cleanedDirectoryURLs, [cleanupURL])
        XCTAssertEqual(coordinator.notice?.kind, .failure)
        XCTAssertFalse(coordinator.isBusy)
    }

    func testLegacyJSONImportWarnsThatReferencedImagesAreNotIncluded() async throws {
        let source = try PlanBaseContainerFactory.makeInMemory()
        _ = DailyReviewService.save(
            review: nil,
            dayKey: "2026-07-24",
            content: "가져온 회고",
            imageFileNames: ["legacy-image.jpg"],
            in: source.mainContext
        )
        try source.mainContext.save()
        let payload = try BackupCodec.makePayload(context: source.mainContext)
        let cleanupURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: cleanupURL, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: cleanupURL) }
        let url = cleanupURL.appendingPathComponent("old.json")
        try BackupCodec.encode(payload).write(to: url)
        let adapter = FakeMobileBackupFileAdapter()
        adapter.preparedImport = MobileBackupPreparedImport(
            url: url,
            cleanupDirectoryURL: cleanupURL
        )
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let destination = try PlanBaseContainerFactory.makeInMemory()
        let context = destination.mainContext
        let notifications = notificationCounter(for: context)
        defer { NotificationCenter.default.removeObserver(notifications.token) }

        coordinator.requestImport()
        await coordinator.importSelectedURL(
            URL(fileURLWithPath: "/tmp/legacy.json"),
            context: context
        )

        XCTAssertEqual(
            try context.fetch(FetchDescriptor<DailyReview>()).map(\.content),
            ["가져온 회고"]
        )
        XCTAssertEqual(notifications.count.count, 1)
        XCTAssertEqual(adapter.cleanedDirectoryURLs, [cleanupURL])
        XCTAssertEqual(coordinator.notice?.kind, .success)
        XCTAssertTrue(
            coordinator.notice?.message.contains("이미지 원본 미포함 1개") == true
        )
        XCTAssertFalse(coordinator.isBusy)
    }

    func testSheetClosingBeforeSelectionKeepsResultAndCleansOnlyOnce() async throws {
        let adapter = FakeMobileBackupFileAdapter()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = root.appendingPathComponent("full.easytaskbackup")
        let message = "사진 원본 37장을 2개로 나눠 한 백업에 담았습니다."
        adapter.exportArtifact = .init(packageURL: url, cleanupDirectoryURL: root, message: message)
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        coordinator.requestExport(context: context, options: .init(photos: .originals))
        let request = try await waitForPickerRequest(coordinator)
        coordinator.pickerRequest = nil
        XCTAssertTrue(coordinator.isBusy)
        XCTAssertTrue(adapter.cleanedDirectoryURLs.isEmpty)
        coordinator.handlePickerResult(.selected(url), for: request, context: context)
        coordinator.handlePickerResult(.cancelled, for: request, context: context)
        await waitForIdle(coordinator)
        XCTAssertEqual(coordinator.notice?.message, message)
        XCTAssertEqual(adapter.cleanedDirectoryURLs, [root])
    }

    func testPickerReleasedWithoutDelegateResultCleansExportAndPermitsImport() async throws {
        let adapter = FakeMobileBackupFileAdapter()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = root.appendingPathComponent("full.easytaskbackup")
        adapter.exportArtifact = .init(packageURL: url, cleanupDirectoryURL: root, message: "완료")
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        coordinator.requestExport(context: context, options: .init(photos: .originals))
        let request = try await waitForPickerRequest(coordinator)
        var bridge: MobileBackupDocumentPicker.Coordinator? = .init { result in
            coordinator.handlePickerResult(result, for: request, context: context)
        }
        let retained = { [weak bridge] in bridge }
        coordinator.pickerRequest = nil
        XCTAssertTrue(coordinator.isBusy)
        XCTAssertTrue(adapter.cleanedDirectoryURLs.isEmpty)
        bridge = nil // Interactive dismissal without a UIKit delegate callback.
        XCTAssertNil(retained())
        await waitForIdle(coordinator)
        XCTAssertEqual(adapter.cleanedDirectoryURLs, [root])
        XCTAssertNil(coordinator.notice)

        coordinator.requestImport()
        XCTAssertEqual(coordinator.pickerRequest, .importBackup)
        bridge = .init { result in
            coordinator.handlePickerResult(result, for: .importBackup, context: context)
        }
        coordinator.pickerRequest = nil
        bridge = nil
        await waitForIdle(coordinator)
        XCTAssertEqual(adapter.prepareImportCount, 0)
        XCTAssertNil(coordinator.notice)
        XCTAssertEqual(adapter.cleanedDirectoryURLs, [root])
    }

    func testPickerFinishesOnceEvenIfSelectionFollowsSheetClosure() async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("choice.json")
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json])
        var results: [MobileBackupPickerResult] = []
        var bridge: MobileBackupDocumentPicker.Coordinator? = .init { results.append($0) }
        picker.delegate = bridge
        await Swift.Task.yield()
        XCTAssertTrue(results.isEmpty)
        bridge?.documentPicker(picker, didPickDocumentsAt: [url])
        bridge?.documentPickerWasCancelled(picker)
        bridge = nil
        await Swift.Task.yield()
        XCTAssertEqual(results, [.selected(url)])
    }

    func testExportCancellationCleansPreparedDirectoryWithoutNotice() async throws {
        let cleanupURL = URL(fileURLWithPath: "/tmp/mobile-backup-export")
        let packageURL = cleanupURL.appendingPathComponent(
            "planbase-backup.easytaskbackup",
            isDirectory: true
        )
        let adapter = FakeMobileBackupFileAdapter()
        adapter.exportArtifact = MobileBackupExportArtifact(
            packageURL: packageURL,
            cleanupDirectoryURL: cleanupURL, message: "완료"
        )
        let coordinator = MobileBackupCoordinator(fileAdapter: adapter)
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext

        coordinator.requestExport(context: context, options: .init(photos: .originals))
        let request = try await waitForPickerRequest(coordinator)
        coordinator.handlePickerResult(
            .cancelled,
            for: request,
            context: context
        )
        await waitForIdle(coordinator)

        XCTAssertEqual(adapter.prepareExportCount, 1)
        XCTAssertEqual(adapter.cleanedDirectoryURLs, [cleanupURL])
        XCTAssertNil(coordinator.notice)
    }

    private func notificationCounter(
        for context: ModelContext
    ) -> (token: NSObjectProtocol, count: NotificationCountBox) {
        let count = NotificationCountBox()
        let token = NotificationCenter.default.addObserver(
            forName: PersistenceCommandService.dataChangedNotification,
            object: context,
            queue: nil
        ) { _ in
            count.increment()
        }
        return (token, count)
    }

    private func waitForPickerRequest(
        _ coordinator: MobileBackupCoordinator
    ) async throws -> MobileBackupPickerRequest {
        for _ in 0..<200 {
            if let request = coordinator.pickerRequest {
                return request
            }
            try await Swift.Task.sleep(for: .milliseconds(5))
        }
        XCTFail("백업 파일 선택 요청이 생성되지 않았습니다.")
        throw MobileBackupServiceError.fileOperation("테스트 시간 초과")
    }

    private func waitForIdle(_ coordinator: MobileBackupCoordinator) async {
        for _ in 0..<200 where coordinator.isBusy {
            try? await Swift.Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(coordinator.isBusy)
    }
}
