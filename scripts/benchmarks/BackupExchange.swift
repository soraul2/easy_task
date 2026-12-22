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

    private struct LibraryIDs: Codable {
        let original: UUID
        let item: UUID
        let category: UUID
        let cards: [UUID]
        let hidden: UUID
        let removed: UUID
        let history: UUID
    }

    private static func seedLibrary(in db: ModelContext) throws -> LibraryIDs {
        let now = Date()
        let meeting = try #require(SavedTaskCategoryService.load(in: db).first { $0.path == "업무 › 회의" })
        let original = try SavedTaskLibraryService.create(
            draft: .init(title: "주간 회의", estimatedMinutes: 45, checklistTitles: ["자료 준비"], order: 100),
            isFavorite: true, quickEntryAlias: "회의", categoryID: meeting.id, in: db)
        let a = try SavedTaskLibraryService.add(id: original.id, on: now, in: db)
        let b = try SavedTaskLibraryService.add(input: "/회의", on: DayKey.addingDays(1, to: now), in: db)
        let hidden = try SavedTaskLibraryService.create(draft: .init(title: "장보기", order: 200),
                                                       isFavorite: false, in: db)
        let c = try SavedTaskLibraryService.add(id: hidden.id, on: now, in: db)
        try SavedTaskLibraryService.setSaved(taskID: c.id, desired: false, in: db)
        let removed = try SavedTaskLibraryService.create(draft: .init(title: "이전 목록", order: 300),
                                                        isFavorite: false, in: db)
        let d = try SavedTaskLibraryService.add(id: removed.id, on: now, in: db)
        let removedID = removed.id
        try SavedTaskLibraryService.delete(id: removedID, in: db)
        let history = FocusSession(taskId: a.id, startedAt: now.addingTimeInterval(-60), endedAt: now,
                                   plannedDurationSeconds: 300, focusedDurationSeconds: 60, outcome: .stopped)
        db.insert(history)
        try db.save()
        return LibraryIDs(original: original.id, item: try #require(original.savedItemId), category: meeting.id,
                          cards: [a.id, b.id, c.id, d.id], hidden: hidden.id, removed: removedID, history: history.id)
    }

    private static func verifyLibrary(_ ids: LibraryIDs, in db: ModelContext) throws {
        let all = try SavedTaskLibraryService.load(in: db, includeHidden: true)
        try #require(all.count == 2)
        let entry = try #require(all.first { $0.id == ids.original })
        try #require(entry.draft.id == ids.item && entry.categoryID == ids.category && entry.isFavorite)
        try #require(entry.categoryPath == "업무 › 회의" && entry.quickEntryAlias == "회의")
        try #require(entry.draft.checklistTitles == ["자료 준비"] && entry.draft.estimatedMinutes == 45)
        try #require(all.contains { $0.id == ids.hidden && $0.isHidden })
        let cards = try db.fetch(FetchDescriptor<EasyTaskCore.Task>())
        let states = try SavedTaskLibraryService.bookmarks(for: cards, in: db)
        try #require(cards.count == 4 && Set(cards.map(\.id)) == Set(ids.cards))
        for card in cards where ids.cards.prefix(2).contains(card.id) {
            try #require(card.savedTaskId == ids.original && card.sourceTemplateItemId == ids.item)
            try #require(states[card.id]?.isSaved == true)
        }
        try #require(states[ids.cards[2]]?.state == .hidden && states[ids.cards[2]]?.sourceID == ids.hidden)
        try #require(states[ids.cards[3]]?.state == .removed && states[ids.cards[3]]?.sourceID == ids.removed)
        let history = try db.fetch(FetchDescriptor<FocusSession>())
        try #require(history.count == 1 && history.first?.id == ids.history && history.first?.taskId == ids.cards[0])
        try #require(history.first?.focusedDurationSeconds == 60)
    }

    private static func write(_ origin: String, temp: URL) async throws {
        let out = root.appendingPathComponent(origin)
        try files.createDirectory(at: out, withIntermediateDirectories: false)
        let source = try PlanBaseContainerFactory.makePersistent(
            storeURL: temp.appendingPathComponent("writer.store"), mode: .local
        )
        source.mainContext.insert(Memo(content: "exchange-private-" + origin))
        try source.mainContext.save()
        let ids = try seedLibrary(in: source.mainContext)
        try JSONEncoder().encode(ids).write(to: out.appendingPathComponent("library.json"))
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
        let ids = try JSONDecoder().decode(LibraryIDs.self, from: Data(contentsOf: folder.appendingPathComponent("library.json")))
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
                try verifyLibrary(ids, in: reader)
                try BackupVolumeStudy.verify(Array(expected.prefix(count)), in: target)
                BackupVolumeStudy.log("verified-from=\(origin) name=\(name) sha256=ok links=ok order=ok library=ok")
            }
        }
    }
}

@Test @MainActor
func exchangeBackupPackages() async throws {
    try await BackupExchange.run()
}
#endif
