import Foundation
import SwiftData
import Testing
@testable import EasyTaskCore

@MainActor
struct BackupProtectionTests {
    private let secret = "가상 개인 메모 BackupPrivacyFixture"
    private let photoName = "private-photo-fixture.png"
    private let image = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )!
    private let password = BackupPassword("교차 복원 가상 암호 0512")!
    private let files = FileManager.default
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var file: URL { root.appendingPathComponent("protected.easytaskbackup", isDirectory: true) }

    private func fixture() throws -> ModelContainer {
        try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let container = try PlanBaseContainerFactory.makeInMemory()
        let context = container.mainContext
        let photos = (1...3).map { DiaryAttachmentDraft(data: image + Data([UInt8($0)]), originalFileName: photoName) }
        try DiaryAttachmentService.saveReview(
            review: nil, dayKey: "2026-12-10", title: "합성 회고", content: secret,
            attachments: photos, in: context
        )
        context.insert(Memo(content: secret))
        try context.save()
        return container
    }

    private func payloads(_ url: URL) throws -> [URL] {
        try files.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey]).flatMap { child in
            if try child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true { return try payloads(child) }
            return [child]
        }
    }

    @Test(arguments: [false, true])
    func privateContentIsNotReadableWithoutPassword(split: Bool) async throws {
        let source = try fixture()
        defer { try? files.removeItem(at: root) }
        let policy = BackupTransferPolicy(partLimit: split ? 140 : BackupPackageCodec.maximumTotalAttachmentBytes)
        let size = try await BackupTransferService.export(from: source.mainContext, to: file, photos: .originals,
                                                          password: password, policy: policy)
        #expect(size.isSplit == split)
        let exported = try payloads(file).map { try Data(contentsOf: $0) }
        let visible = [Data(secret.utf8), Data(photoName.utf8), image].map { marker in
            exported.contains { $0.range(of: marker) != nil }
        }
        #expect(visible == [false, false, false])
    }
    private func target() throws -> ModelContainer {
        let container = try PlanBaseContainerFactory.makeInMemory()
        container.mainContext.insert(Memo(content: "보존"))
        try container.mainContext.save()
        return container
    }

    private func unchanged(_ target: ModelContainer) throws {
        let reader = ModelContext(target)
        #expect(try reader.fetch(FetchDescriptor<Memo>()).map(\.content) == ["보존"])
        #expect(try reader.fetchCount(FetchDescriptor<DiaryAttachment>()) == 0)
        #expect(try reader.fetchCount(FetchDescriptor<DailyReview>()) == 0)
        #expect(try reader.fetchCount(FetchDescriptor<FocusSession>()) == 0)
        #expect(!target.mainContext.hasChanges)
    }

    @Test func stagedPhotographHasNoFilesystemNameWhileRetained() throws {
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let original = Data(repeating: 0x61, count: 1024 * 1024)
        let staged = try BackupPhotoStorage.mappedCopy(original, directory: root)
        #expect(try files.contentsOfDirectory(atPath: root.path).isEmpty)
        #expect(staged == original)
        #expect(throws: BackupTransferError.incompleteSet) {
            try BackupPhotoStorage.mappedCopy(Data(), directory: root)
        }
    }

    @Test func inputIsRedactedAndWeakOrUnboundedInputIsRefused() throws {
        #expect(BackupPassword("") == nil)
        #expect(BackupPassword("       \t") == nil)
        #expect(BackupPassword("short") == nil)
        #expect(BackupPassword(String(repeating: "a", count: 1025)) == nil)
        #expect(String(describing: password) == "<private>")
        #expect(String(reflecting: password) == "<private>")
        #expect(Mirror(reflecting: password).children.isEmpty)
    }

    @Test(arguments: [false, true])
    func unlockAndMergeTwiceWithEquivalentKoreanInput(split: Bool) async throws {
        let source = try fixture()
        defer { try? files.removeItem(at: root) }
        let policy = BackupTransferPolicy(partLimit: split ? 140 : BackupPackageCodec.maximumTotalAttachmentBytes)
        let target = try target()
        let revision = PersistenceViewRevision(context: target.mainContext, domains: .all)
        try await BackupTransferService.export(
            from: source.mainContext, to: file, photos: .originals, password: password, policy: policy
        )
        let renamed = root.appendingPathComponent("공유한 사본.easytaskbackup")
        try files.moveItem(at: file, to: renamed)
        #expect(throws: (any Error).self) { try BackupPackageCodec.read(from: renamed) }
        for supplied in [nil, BackupPassword("다른 가상 비밀번호")] {
            do {
                _ = try await BackupTransferService.restore(
                    from: renamed, into: target.mainContext, password: supplied, policy: policy
                )
                Issue.record("Unexpected import")
            } catch let error as BackupProtectionError {
                #expect(error == (supplied == nil ? .passwordRequired : .authenticationFailed))
            }
            try unchanged(target)
            #expect(revision.value == 0)
        }
        let input = try #require(BackupPassword("교차 복원 가상 암호 0512".decomposedStringWithCanonicalMapping))
        for i in 0...1 {
            let result = try await BackupTransferService.restore(
                from: renamed, into: target.mainContext, password: input, policy: policy
            )
            #expect(result.report.insertedAttachments == (i == 0 ? 3 : 0))
            let reader = ModelContext(target)
            #expect(try reader.fetchCount(FetchDescriptor<Memo>()) == 2)
            let reviews = try reader.fetch(FetchDescriptor<DailyReview>())
            #expect(reviews.count == 1 && reviews.first?.content == secret)
            let photos = try reader.fetch(FetchDescriptor<DiaryAttachment>(sortBy: [SortDescriptor(\.order)]))
            #expect(photos.count == 3)
            for (index, photo) in photos.enumerated() {
                #expect(photo.data == image + Data([UInt8(index + 1)]))
                #expect(photo.originalFileName == photoName && photo.reviewId == reviews.first?.id)
            }
        }
    }

    @Test func everyPartIsAuthenticatedBeforeAnySaveOrTimerChange() async throws {
        let source = try fixture()
        let target = try target()
        defer { try? files.removeItem(at: root) }
        let policy = BackupTransferPolicy(partLimit: 140)
        let directory = root.appendingPathComponent("focus")
        let timer = FocusTimerRules.startFocus(taskID: UUID(), taskTitle: "시험", now: Date().addingTimeInterval(-60))
        try FocusActiveSessionStore.write(timer, directoryURL: directory)
        let focus = BackupFocusAuthorization(confirmed: timer, directoryURL: directory)
        let revision = PersistenceViewRevision(context: target.mainContext, domains: .all)
        try await BackupTransferService.export(
            from: source.mainContext, to: file, photos: .originals, password: password, policy: policy
        )
        let urls = try payloads(file)
        #expect(urls.count == 9)
        for url in urls {
            let original = try Data(contentsOf: url)
            var bytes = original
            bytes[bytes.count - 1] ^= 1
            try bytes.write(to: url)
            do {
                _ = try await BackupTransferService.restore(
                    from: file, into: target.mainContext, password: password, focus: focus, policy: policy
                )
                Issue.record("Changed content accepted")
            } catch let error as BackupProtectionError {
                #expect(error == .authenticationFailed)
            }
            try original.write(to: url)
            try unchanged(target)
            #expect(try FocusActiveSessionStore.read(directoryURL: directory)?.sessionID == timer.sessionID)
            #expect(revision.value == 0)
        }
        let swapped = urls.filter { $0.lastPathComponent.hasPrefix("asset-") }
        let first = try Data(contentsOf: swapped[0]), second = try Data(contentsOf: swapped[1])
        try first.write(to: swapped[1])
        try second.write(to: swapped[0])
        do {
            _ = try await BackupTransferService.restore(
                from: file, into: target.mainContext, password: password, focus: focus, policy: policy
            )
            Issue.record("Changed asset location accepted")
        } catch let error as BackupProtectionError {
            #expect(error == .authenticationFailed)
        }
        try unchanged(target)
        try first.write(to: swapped[0])
        try second.write(to: swapped[1])
        var cancelled = policy
        cancelled.checkpoint = { if $0 == .saving { throw CancellationError() } }
        do {
            _ = try await BackupTransferService.restore(
                from: file, into: target.mainContext, password: password, focus: focus, policy: cancelled
            )
            Issue.record("Cancelled backup was imported")
        } catch is CancellationError {}
        try unchanged(target)
        #expect(try FocusActiveSessionStore.read(directoryURL: directory)?.sessionID == timer.sessionID)
        #expect(revision.value == 0)
        let result = try await BackupTransferService.restore(
            from: file, into: target.mainContext, password: password, focus: focus, policy: policy
        )
        #expect(!result.needsFocusReview)
        #expect(try FocusActiveSessionStore.read(directoryURL: directory) == nil)
        let saved = try ModelContext(target).fetch(FetchDescriptor<FocusSession>())
        #expect(saved.count == 1 && saved.first?.id == timer.sessionID)
        #expect(revision.value == 1)
    }

    @Test func wrongPasswordAndChangedTimerDoNotCommitOrClearEitherSession() async throws {
        let source = try fixture()
        let target = try target()
        defer { try? files.removeItem(at: root) }
        let directory = root.appendingPathComponent("timer")
        let timer = FocusTimerRules.startFocus(taskID: UUID(), taskTitle: "집중", now: Date().addingTimeInterval(-35))
        try FocusActiveSessionStore.write(timer, directoryURL: directory)
        let focus = BackupFocusAuthorization(confirmed: timer, directoryURL: directory)
        try await BackupTransferService.export(from: source.mainContext, to: file, photos: .originals, password: password)
        do {
            _ = try await BackupTransferService.restore(
                from: file, into: target.mainContext, password: BackupPassword("다른 가상 비밀번호"), focus: focus
            )
            Issue.record("Wrong password accepted")
        } catch let error as BackupProtectionError {
            #expect(error == .authenticationFailed)
        }
        try unchanged(target)
        #expect(try FocusActiveSessionStore.read(directoryURL: directory)?.sessionID == timer.sessionID)

        let next = FocusTimerRules.startBreak(taskID: timer.taskID, taskTitle: "휴식")
        do {
            _ = try await BackupTransferService.restore(
                from: file, into: target.mainContext, password: password, focus: focus
            ) {
                try FocusActiveSessionStore.write(next, directoryURL: directory)
            }
            Issue.record("Stale timer confirmation accepted")
        } catch let error as FocusSessionServiceError {
            #expect(error == .staleCommand)
        }
        try unchanged(target)
        #expect(try FocusActiveSessionStore.read(directoryURL: directory)?.sessionID == next.sessionID)
        _ = try await BackupTransferService.restore(
            from: file, into: target.mainContext, password: password,
            focus: BackupFocusAuthorization(confirmed: next, directoryURL: directory)
        )
        #expect(try FocusActiveSessionStore.read(directoryURL: directory) == nil)
        #expect(try ModelContext(target).fetchCount(FetchDescriptor<FocusSession>()) == 0)
    }

    @Test func envelopeIsBoundedAndCannotFallBackToPlaintext() async throws {
        let source = try fixture()
        let target = try target()
        defer { try? files.removeItem(at: root) }
        try await BackupTransferService.export(from: source.mainContext, to: file, photos: .originals, password: password)
        let header = file.appendingPathComponent(BackupProtection.headerName)
        let original = try Data(contentsOf: header)
        for data in [Data(), Data(original.prefix(10)), Data(repeating: 1, count: original.count), original + Data([0])] {
            try data.write(to: header)
            do {
                _ = try await BackupTransferService.restore(from: file, into: target.mainContext, password: password)
                Issue.record("Invalid header accepted")
            } catch is BackupProtectionError {} catch is BackupPackageError {}
            try unchanged(target)
        }
        try files.removeItem(at: header)
        do {
            _ = try await BackupTransferService.restore(from: file, into: target.mainContext)
            Issue.record("Missing header accepted")
        } catch let error as BackupProtectionError {
            #expect(error == .invalidEnvelope)
        }
        try await BackupTransferService.export(from: source.mainContext, to: file, photos: .originals)
        do {
            _ = try await BackupTransferService.restore(from: file, into: target.mainContext, password: password)
            Issue.record("Unlocked a substituted plaintext package")
        } catch let error as BackupProtectionError {
            #expect(error == .invalidEnvelope)
        }
        try unchanged(target)
    }

    @Test func newSaltAndNoCleartextStagingWhenReplacingOrCancelling() async throws {
        let source = try fixture()
        defer { try? files.removeItem(at: root) }
        let url = file
        let header = file.appendingPathComponent(BackupProtection.headerName)
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .originals, password: password)
        let before = try Data(contentsOf: header)
        let cancel = BackupTransferPolicy { if $0 == .publishing { throw CancellationError() } }
        do {
            try await BackupTransferService.export(
                from: source.mainContext, to: url, photos: .exclude, password: password, policy: cancel
            )
            Issue.record("Cancelled export replaced previous backup")
        } catch is CancellationError {}
        #expect(try Data(contentsOf: header) == before)
        #expect(try payloads(url).count == 6)
        try await BackupTransferService.export(from: source.mainContext, to: url, photos: .exclude, password: password)
        #expect(try Data(contentsOf: header) != before)
        #expect(try payloads(root).count == 3)
        let target = try target()
        let result = try await BackupTransferService.restore(from: file, into: target.mainContext, password: password)
        #expect(result.report.insertedAttachments == 0)
        #expect(try ModelContext(source).fetchCount(FetchDescriptor<DiaryAttachment>()) == 3)
    }
}
