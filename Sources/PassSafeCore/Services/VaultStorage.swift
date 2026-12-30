import Foundation
import Darwin

public final class VaultStorage: Sendable {
    public let vaultDirectoryURL: URL
    public let vaultFileURL: URL

    public init(directoryURL: URL? = nil, fileName: String = "vault.passsafe") {
        if let directoryURL {
            self.vaultDirectoryURL = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.vaultDirectoryURL = appSupport.appendingPathComponent("PassSafe", isDirectory: true)
        }
        self.vaultFileURL = self.vaultDirectoryURL.appendingPathComponent(fileName)
    }

    public func vaultExists() -> Bool {
        FileManager.default.fileExists(atPath: vaultFileURL.path)
    }

    public func loadEnvelope() throws -> VaultEnvelope {
        let data = try Data(contentsOf: vaultFileURL)
        return try VaultEnvelope.parse(from: data)
    }

    public func saveEnvelope(_ envelope: VaultEnvelope) throws {
        try ensureSecureDirectory()
        let serialized = envelope.serialize()
        try writeAtomicallyWithPrivatePermissions(serialized, to: vaultFileURL)
    }

    public func exportEnvelope(_ envelope: VaultEnvelope, to destinationURL: URL) throws {
        let serialized = envelope.serialize()
        try writeAtomicallyWithPrivatePermissions(serialized, to: destinationURL)
    }

    public func loadEnvelope(from url: URL) throws -> VaultEnvelope {
        let data = try Data(contentsOf: url)
        return try VaultEnvelope.parse(from: data)
    }

    private func ensureSecureDirectory() throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: vaultDirectoryURL.path) {
            try fm.createDirectory(
                at: vaultDirectoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: NSNumber(value: Int16(0o700))]
            )
        }
        // Always enforce 0700 on vault directory
        _ = chmod(vaultDirectoryURL.path, 0o700)
    }

    private func writeAtomicallyWithPrivatePermissions(_ data: Data, to url: URL) throws {
        let tempURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")

        let fm = FileManager.default
        let created = fm.createFile(
            atPath: tempURL.path,
            contents: nil,
            attributes: [.posixPermissions: NSNumber(value: Int16(0o600))]
        )
        guard created else {
            throw CocoaError(.fileWriteUnknown)
        }
        _ = chmod(tempURL.path, 0o600)

        do {
            let handle = try FileHandle(forWritingTo: tempURL)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()

            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: url)
            }
            _ = chmod(url.path, 0o600)
        } catch {
            try? fm.removeItem(at: tempURL)
            throw error
        }
    }
}
