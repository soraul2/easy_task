import CommonCrypto
import CryptoKit
import Foundation

/// Transient input. The editor clears its bindings on submit and cancellation.
/// Never put a password or a key in a Codable model, URL, or error.
public struct BackupPassword: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    fileprivate let bytes: SymmetricKey
    public var description: String { "<private>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }

    public static func accepts(_ text: String) -> Bool {
        let normalized = text.precomposedStringWithCanonicalMapping
        return normalized.count >= 8 && normalized.utf8.count <= 1024
            && !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public init?(_ text: String) {
        guard Self.accepts(text) else { return nil }
        var input = Data(text.precomposedStringWithCanonicalMapping.utf8)
        defer { input.resetBytes(in: input.startIndex..<input.endIndex) }
        bytes = SymmetricKey(data: input)
    }
}

public enum BackupProtectionError: LocalizedError, Equatable {
    case passwordRequired
    case authenticationFailed
    case invalidEnvelope
    case unavailable

    public var errorDescription: String? {
        switch self {
        case .passwordRequired: "이 백업을 열려면 내보낼 때 설정한 비밀번호가 필요합니다."
        case .authenticationFailed: "비밀번호가 맞지 않거나 백업이 손상되었습니다. 비밀번호와 파일을 확인하세요."
        case .invalidEnvelope: "암호화된 백업이 손상되었거나 지원하지 않는 형식입니다."
        case .unavailable: "비밀번호 보호를 준비하지 못했습니다. 다시 시도해 주세요."
        }
    }
}

/// PBEX v1 fixes the KDF and work factor. Untrusted files cannot choose a
/// weaker algorithm, a larger allocation, or an unbounded iteration count.
@available(watchOS 11, *)
struct BackupProtection {
    static let headerName = "protection.bin"
    static let overhead = 12 + 16  // GCM combined format: nonce + tag
    private static let magic = Data([0x50, 0x42, 0x45, 0x58, 1])
    private static let saltSize = 16
    private static let iterations: UInt32 = 600_000
    let header: Data
    private let key: SymmetricKey

    init(password: BackupPassword) throws {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        try self.init(header: Self.magic + salt, password: password)
    }

    private init(header: Data, password: BackupPassword) throws {
        try Swift.Task.checkCancellation()
        let salt = header.suffix(Self.saltSize)
        var derived = Data(count: 32)
        defer { derived.resetBytes(in: derived.startIndex..<derived.endIndex) }
        let status = password.bytes.withUnsafeBytes { input in
            salt.withUnsafeBytes { storage in
                derived.withUnsafeMutableBytes { output in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), input.bindMemory(to: Int8.self).baseAddress, input.count,
                        storage.bindMemory(to: UInt8.self).baseAddress, storage.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), Self.iterations,
                        output.bindMemory(to: UInt8.self).baseAddress, output.count
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw BackupProtectionError.unavailable }
        try Swift.Task.checkCancellation()
        self.header = header
        key = SymmetricKey(data: derived)
    }

    static func open(_ root: URL, password: BackupPassword?) throws -> Self? {
        let url = root.appendingPathComponent(headerName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            guard password == nil, !FileManager.default.fileExists(atPath: root.appendingPathComponent("manifest.bin").path)
            else { throw BackupProtectionError.invalidEnvelope }
            return nil
        }
        let header = try readHeader(at: root)
        guard let password else { throw BackupProtectionError.passwordRequired }
        return try Self(header: header, password: password)
    }

    static func readHeader(at root: URL) throws -> Data {
        let size = magic.count + saltSize
        let url = root.appendingPathComponent(headerName)
        let header = try BackupPackageCodec.metadataData(from: url, maximumBytes: size)
        guard header.count == size, header.starts(with: magic) else { throw BackupProtectionError.invalidEnvelope }
        return header
    }

    /// Authenticate the header and the file's *logical* position, independent
    /// of the user-selected package name or the device which opens it.
    private func associatedData(_ path: String) -> Data {
        Data("PlanBase backup\u{0}".utf8) + header + Data(path.utf8)
    }

    func seal(_ plaintext: Data, at path: String) throws -> Data {
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: associatedData(path))
        guard let bytes = box.combined else { throw BackupProtectionError.unavailable }
        return bytes
    }

    func decrypt(_ data: Data, at path: String) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: data)
            return try AES.GCM.open(box, using: key, authenticating: associatedData(path))
        } catch {
            throw BackupProtectionError.authenticationFailed
        }
    }
}
