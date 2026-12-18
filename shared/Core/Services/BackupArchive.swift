import Foundation

@available(watchOS 11, *)
public enum BackupTransferError: LocalizedError, Equatable {
    case incompleteSet
    case changed
    case unsaved
    case outOfSpace
    case invalidDestination

    public var errorDescription: String? {
        switch self {
        case .incompleteSet:
            "분할 백업의 일부가 없거나 서로 다른 백업이 섞였습니다. 원래 패키지 전체를 다시 선택해 주세요."
        case .changed:
            "처리 중에 기록이 변경되었습니다. 최신 내용을 확인한 뒤 다시 시도해 주세요."
        case .unsaved:
            "아직 저장되지 않은 편집이 있습니다. 편집을 마친 뒤 다시 시도해 주세요."
        case .outOfSpace:
            "남은 저장 공간이 부족합니다. 공간을 확보한 뒤 다시 시도해 주세요."
        case .invalidDestination:
            "이 위치에 백업을 저장할 수 없습니다. 새 파일 이름이나 다른 위치를 선택해 주세요."
        }
    }
}

@available(watchOS 11, *)
public struct BackupSizeEstimate: Sendable, Equatable {
    public let photoCount: Int
    public let photoBytes: Int
    public let partCount: Int
    public let excessBytes: Int

    public var isSplit: Bool { partCount > 1 }

    init(sizes: [Int], limit: Int = BackupPackageCodec.maximumTotalAttachmentBytes) throws {
        let plan = try BackupPartPlan(sizes: sizes, limit: limit)
        photoCount = sizes.count
        photoBytes = plan.totalBytes
        partCount = plan.ranges.count
        excessBytes = max(0, plan.totalBytes - limit)
    }
}

/// Greedy, stable packing never divides a photo. The same plan is recomputed
/// from the verified manifest when reading. Each part has the original limit.
@available(watchOS 11, *)
struct BackupPartPlan {
    let totalBytes: Int
    let ranges: [Range<Int>]

    init(sizes: [Int], limit: Int) throws {
        guard (1...BackupPackageCodec.maximumTotalAttachmentBytes).contains(limit) else {
            throw BackupTransferError.incompleteSet
        }
        var start = 0, used = 0, total = 0
        var parts: [Range<Int>] = []
        for (index, size) in sizes.enumerated() {
            guard size > 0, size <= min(limit, DiaryAttachmentService.maximumImageSizeBytes) else {
                throw BackupTransferError.incompleteSet
            }
            if size > limit - used {
                parts.append(start..<index)
                start = index
                used = 0
            }
            used += size
            let (next, overflow) = total.addingReportingOverflow(size)
            guard !overflow else { throw BackupTransferError.incompleteSet }
            total = next
        }
        parts.append(start..<sizes.count)
        ranges = parts
        totalBytes = total
    }
}

@available(watchOS 11, *)
enum BackupTransferStep: Equatable, Sendable {
    case writingPart(Int)
    case validatingPart(Int)
    case publishing
    case saving
}

/// Test limits may only lower the per-part bound. Actual files never dictate
/// the byte ceiling, output paths, or any of the expected part numbers.
@available(watchOS 11, *)
struct BackupTransferPolicy: Sendable {
    var partLimit = BackupPackageCodec.maximumTotalAttachmentBytes
    var checkpoint: @Sendable (BackupTransferStep) throws -> Void = { _ in }

    func check(_ step: BackupTransferStep) throws {
        try Swift.Task.checkCancellation()
        try checkpoint(step)
        try Swift.Task.checkCancellation()
    }
}

@available(watchOS 11, *)
private struct BackupPartMarker: Codable, Equatable {
    let version: Int
    let setID: UUID
    let count: Int
    let manifestSHA256: String
    var number: Int

    func part(_ number: Int) -> Self {
        var value = self
        value.number = number
        return value
    }
}

/// V10 remains the only logical snapshot, including the order and references
/// across part boundaries. A split package has one catalog and multiple folders
/// of originals. No individual folder is itself an importable partial backup.
@available(watchOS 11, *)
struct BackupArchive {
    private typealias Codec = BackupPackageCodec
    private static let markerName = "volumes.json"
    let root: URL
    let policy: BackupTransferPolicy
    private let protection: BackupProtection?

    init(root: URL, policy: BackupTransferPolicy, protection: BackupProtection? = nil) {
        self.root = root
        self.policy = policy
        self.protection = protection
    }

    static func open(root: URL, policy: BackupTransferPolicy, password: BackupPassword?) throws -> BackupArchive {
        let archive = BackupArchive(root: root, policy: policy)
        try archive.checkDirectory(root)
        let protection = try BackupProtection.open(root, password: password)
        return BackupArchive(root: root, policy: policy, protection: protection)
    }

    private func metadataName(_ plain: String) -> String {
        protection == nil ? plain : String(plain.dropLast(".json".count)) + ".bin"
    }

    private func assetName(_ entry: BackupPackageAttachmentManifest, index: Int) -> String {
        protection == nil ? entry.fileName : "asset-\(index + 1).bin"
    }

    private func slot(_ url: URL) -> String {
        let directory = url.deletingLastPathComponent()
        return directory.path == root.path ? url.lastPathComponent
            : directory.lastPathComponent + "/" + url.lastPathComponent
    }

    private func partName(_ index: Int) -> String {
        String(format: "part-%06d", index + 1)
    }

    private func folder(_ index: Int, split: Bool) -> URL {
        root.appendingPathComponent(split ? partName(index) : Codec.attachmentsDirectoryName,
                                   isDirectory: true)
    }

    private func write(_ data: Data, _ url: URL) throws {
        try Swift.Task.checkCancellation()
        let bytes = try protection?.seal(data, at: slot(url)) ?? data
        try writeBytes(bytes, to: url)
    }

    private func writeBytes(_ data: Data, to url: URL) throws {
        try Swift.Task.checkCancellation()
        #if os(iOS)
        try data.write(to: url, options: [.withoutOverwriting, .completeFileProtection])
        #else
        try data.write(to: url, options: .withoutOverwriting)
        #endif
    }

    private func checkDirectory(_ directory: URL) throws {
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw BackupPackageError.notDirectory
        }
    }

    private func checkNames(_ directory: URL, expected: Set<String>, split: Bool) throws {
        try checkDirectory(directory)
        let names = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        ).map(\.lastPathComponent)
        let actual = Set(names)
        guard actual == expected, names.count == expected.count else {
            if split { throw BackupTransferError.incompleteSet }
            if let extra = actual.subtracting(expected).first { throw BackupPackageError.unexpectedFile(extra) }
            throw BackupPackageError.missingFile(expected.subtracting(actual).first ?? Codec.manifestFileName)
        }
    }

    private func metadata(_ directory: URL, _ name: String) throws -> Data {
        try Swift.Task.checkCancellation()
        let url = directory.appendingPathComponent(metadataName(name))
        let limit = Codec.maximumMetadataSizeBytes + (protection == nil ? 0 : BackupProtection.overhead)
        let data = try Codec.metadataData(from: url, maximumBytes: limit)
        return try protection?.decrypt(data, at: slot(url)) ?? data
    }

    private func photo(at directory: URL, entry: BackupPackageAttachmentManifest, index: Int) throws -> Data {
        try Swift.Task.checkCancellation()
        try checkDirectory(directory)
        let url = directory.appendingPathComponent(assetName(entry, index: index))
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw BackupPackageError.missingFile(entry.fileName)
        }
        let overhead = protection == nil ? 0 : BackupProtection.overhead
        guard values.fileSize == entry.byteCount + overhead else {
            throw BackupPackageError.attachmentSizeMismatch(entry.id)
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try protection?.decrypt(data, at: slot(url)) ?? data
    }

    /// The caller owns this new staging directory and publishes it only after
    /// a second, independent read has validated every part and every image.
    func write(_ source: BackupPackageSource) throws -> BackupSizeEstimate {
        let entries = source.manifest.attachments
        let plan = try BackupPartPlan(sizes: entries.map(\.byteCount), limit: policy.partLimit)
        let split = plan.ranges.count > 1
        let manifest = try Codec.encoded(source.manifest)
        let records = try Codec.encoded(source.records)
        if let protection {
            try writeBytes(protection.header, to: root.appendingPathComponent(BackupProtection.headerName))
        }
        for (name, data) in [(Codec.manifestFileName, manifest), (Codec.recordsFileName, records)] {
            guard data.count <= Codec.maximumMetadataSizeBytes else {
                throw BackupPackageError.metadataTooLarge(fileName: name, actualBytes: data.count,
                                                          maximumBytes: Codec.maximumMetadataSizeBytes)
            }
            try write(data, root.appendingPathComponent(metadataName(name)))
        }
        let marker = BackupPartMarker(version: 1, setID: UUID(), count: plan.ranges.count,
                                      manifestSHA256: Codec.sha256(manifest), number: 0)
        if split { try write(Codec.encoded(marker), root.appendingPathComponent(metadataName(Self.markerName))) }
        for (index, range) in plan.ranges.enumerated() {
            try policy.check(.writingPart(index + 1))
            let directory = folder(index, split: split)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            if split {
                try write(Codec.encoded(marker.part(index + 1)), directory.appendingPathComponent(metadataName(Self.markerName)))
            }
            for offset in range {
                let entry = entries[offset]
                try autoreleasepool {
                    try Codec.validateAssetFileName(entry.fileName)
                    let data = try source.load(entry.id)
                    guard data.count == entry.byteCount, Codec.sha256(data) == entry.sha256 else {
                        throw BackupPackageError.attachmentChecksumMismatch(entry.id)
                    }
                    try write(data, directory.appendingPathComponent(assetName(entry, index: offset)))
                }
            }
        }
        _ = try read()
        return try BackupSizeEstimate(sizes: entries.map(\.byteCount), limit: policy.partLimit)
    }

    func read() throws -> BackupPackageSource {
        try checkDirectory(root)
        if let protection, try BackupProtection.readHeader(at: root) != protection.header {
            throw BackupProtectionError.invalidEnvelope
        }
        let encodedManifest = try metadata(root, Codec.manifestFileName)
        let manifest: BackupPackageManifest = try Codec.decoded(encodedManifest)
        guard manifest.formatIdentifier == Codec.formatIdentifier else {
            throw BackupPackageError.invalidFormatIdentifier(manifest.formatIdentifier)
        }
        guard Codec.supportedVersions.contains(manifest.formatVersion) else {
            throw BackupPackageError.unsupportedVersion(manifest.formatVersion)
        }
        let entries = manifest.attachments
        let plan = try BackupPartPlan(sizes: entries.map(\.byteCount), limit: policy.partLimit)
        guard plan.totalBytes == manifest.totalAttachmentBytes else {
            throw BackupPackageError.packageTooLarge(actualBytes: plan.totalBytes, maximumBytes: manifest.totalAttachmentBytes)
        }
        let split = plan.ranges.count > 1
        var roots: Set<String> = [metadataName(Codec.manifestFileName), metadataName(Codec.recordsFileName)]
        if protection != nil { roots.insert(BackupProtection.headerName) }
        if split {
            roots.insert(metadataName(Self.markerName))
            roots.formUnion(plan.ranges.indices.map(partName))
        } else {
            roots.insert(Codec.attachmentsDirectoryName)
        }
        try checkNames(root, expected: roots, split: split)
        var marker: BackupPartMarker?
        if split {
            let catalog: BackupPartMarker = try Codec.decoded(metadata(root, Self.markerName))
            guard manifest.formatVersion == Codec.currentVersion, catalog.version == 1,
                  catalog.number == 0, catalog.count == plan.ranges.count,
                  catalog.manifestSHA256 == Codec.sha256(encodedManifest) else {
                throw BackupTransferError.incompleteSet
            }
            marker = catalog
        }

        let recordsData = try metadata(root, Codec.recordsFileName)
        guard recordsData.count == manifest.recordsByteCount else { throw BackupPackageError.recordsSizeMismatch }
        guard Codec.sha256(recordsData) == manifest.recordsSHA256 else { throw BackupPackageError.recordsChecksumMismatch }
        let records: BackupPackageRecords = try Codec.decoded(recordsData)
        var locations: [UUID: (URL, BackupPackageAttachmentManifest, Int)] = [:]
        var fileNames: Set<String> = []
        for (index, range) in plan.ranges.enumerated() {
            try policy.check(.validatingPart(index + 1))
            let directory = folder(index, split: split)
            var expected = Set(range.map { assetName(entries[$0], index: $0) })
            if split { expected.insert(metadataName(Self.markerName)) }
            try checkNames(directory, expected: expected, split: split)
            if let marker {
                let part: BackupPartMarker = try Codec.decoded(metadata(directory, Self.markerName))
                guard part == marker.part(index + 1) else { throw BackupTransferError.incompleteSet }
            }
            for offset in range {
                let entry = entries[offset]
                try Codec.validateAssetFileName(entry.fileName)
                guard locations[entry.id] == nil else { throw BackupPackageError.duplicateAttachmentID(entry.id) }
                guard fileNames.insert(entry.fileName).inserted else {
                    throw BackupPackageError.duplicateAttachmentFileName(entry.fileName)
                }
                locations[entry.id] = (directory, entry, offset)
            }
        }
        let source = BackupPackageSource(
            manifest: manifest, records: records, ids: Set(locations.keys),
            mapDecryptedPhotos: protection != nil && plan.totalBytes > DiaryAttachmentService.maximumImageSizeBytes
        ) { id in
            guard let (directory, entry, offset) = locations[id] else { throw BackupPackageError.missingAttachmentData(id) }
            return try photo(at: directory, entry: entry, index: offset)
        }
        // Aggregate allowance equals the verified part sum, never a file-supplied limit.
        try Codec.validateSource(source, maximumBytes: plan.totalBytes)
        return source
    }
}
