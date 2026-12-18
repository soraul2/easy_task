import Darwin
import Foundation

/// SwiftData keeps the bytes of every inserted/updated external-storage value
/// until the one atomic save. Keep large encrypted restores file-backed too.
/// The temporary inode is empty until it is unlinked. No recoverable pathname
/// ever points at decrypted bytes, even on cancellation, failure or process exit.
@available(watchOS 11, *)
enum BackupPhotoStorage {
    static func mappedCopy(_ bytes: Data, directory: URL = FileManager.default.temporaryDirectory) throws -> Data {
        try Swift.Task.checkCancellation()
        guard !bytes.isEmpty, bytes.count <= DiaryAttachmentService.maximumImageSizeBytes else {
            throw BackupTransferError.incompleteSet
        }
        let url = directory.appendingPathComponent("PlanBase-\(UUID().uuidString)")
        let fd = try url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { throw BackupTransferError.invalidDestination }
            let descriptor = Darwin.open(path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return descriptor
        }
        defer { _ = Darwin.close(fd) }
        do {
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            #endif
            try FileManager.default.removeItem(at: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_nlink == 0 else { throw BackupTransferError.invalidDestination }
        // Write before mapping to surface ENOSPC as a recoverable transfer
        // failure rather than faulting in a writable sparse region.
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        try handle.write(contentsOf: bytes)
        try Swift.Task.checkCancellation()
        guard let pointer = mmap(nil, bytes.count, PROT_READ, MAP_PRIVATE, fd, 0), pointer != MAP_FAILED else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return Data(bytesNoCopy: pointer, count: bytes.count, deallocator: .unmap)
    }
}
