#if os(macOS) || (os(iOS) && targetEnvironment(simulator))
import EasyTaskCore
import Foundation
import SwiftData
import Testing

/// Only the isolated benchmark package contains this directory. The first
/// Mac run writes, Simulator reads and writes, then the second Mac run reads.
/// Exchange actual files; never use a live container or a file provider.
@MainActor
private enum BackupExchange {
    private static let files = FileManager.default
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("exchange")
    private static let password = BackupPassword("합성 시험 백업 2026")!

    static func run() async throws {
        try #require(files.fileExists(atPath: root.appendingPathComponent("benchmark-only").path))
        let temp = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: temp) }
        #if os(macOS)
        if files.fileExists(atPath: root.appendingPathComponent("mac").path) {
            try await read("ios", into: temp)
        } else {
            try await write("mac", temp: temp)
        }
        #else
        try await read("mac", into: temp)
        try await write("ios", temp: temp)
        #endif
    }

    private static func write(_ origin: String, temp: URL) async throws {
        let out = root.appendingPathComponent(origin)
        try files.createDirectory(at: out, withIntermediateDirectories: false)
        let source = try PlanBaseContainerFactory.makePersistent(
            storeURL: temp.appendingPathComponent("writer.store"), mode: .local
        )
        source.mainContext.insert(Memo(content: "exchange-private-" + origin))
        try source.mainContext.save()
        var expected: [BackupVolumeStudy.Expected] = []
        for index in 1...37 {
            try autoreleasepool {
                let seed = UInt64(index + (origin == "mac" ? 200 : 400))
                let image = try benchmarkPNG(seed, width: 1600, height: 1200)
                expected.append(try BackupVolumeStudy.insert(image, index, into: source))
            }
            guard index == 1 || index == 37 else { continue }
            for encrypted in [false, true] {
                let name = (encrypted ? "sealed" : "plain") + "-\(index)"
                let url = out.appendingPathComponent(name + ".easytaskbackup")
                try await BackupVolumeStudy.measure("write-\(origin)-\(name)") {
                    let size = try await BackupTransferService.export(
                        from: source.mainContext, to: url, photos: .originals,
                        password: encrypted ? password : nil
                    )
                    try #require(size.photoCount == index && size.isSplit == (index == 37))
                }
            }
        }
        try JSONEncoder().encode(expected).write(to: out.appendingPathComponent("expected.json"))
    }

    private static func read(_ origin: String, into temp: URL) async throws {
        let folder = root.appendingPathComponent(origin)
        let expected = try JSONDecoder().decode(
            [BackupVolumeStudy.Expected].self, from: Data(contentsOf: folder.appendingPathComponent("expected.json"))
        )
        try #require(expected.count == 37)
        for count in [1, 37] {
            for encrypted in [false, true] {
                let name = (encrypted ? "sealed" : "plain") + "-\(count)"
                let url = folder.appendingPathComponent(name + ".easytaskbackup")
                let target = try PlanBaseContainerFactory.makePersistent(
                    storeURL: temp.appendingPathComponent(name + ".store"), mode: .local
                )
                try await BackupVolumeStudy.measure("read-\(origin)-\(name)") {
                    let result = try await BackupTransferService.restore(
                        from: url, into: target.mainContext, password: encrypted ? password : nil
                    )
                    try #require(result.report.insertedAttachments == count)
                }
                let reader = ModelContext(target)
                let memos = try reader.fetch(FetchDescriptor<Memo>())
                try #require(memos.count == 1 && memos.first?.content == "exchange-private-" + origin)
                try BackupVolumeStudy.verify(Array(expected.prefix(count)), in: target)
                BackupVolumeStudy.log("verified-from=\(origin) name=\(name) sha256=ok links=ok order=ok")
            }
        }
    }
}

@Test @MainActor
func exchangeBackupPackages() async throws {
    try await BackupExchange.run()
}
#endif
