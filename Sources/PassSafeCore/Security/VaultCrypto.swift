import Foundation
import CryptoKit
import CommonCrypto
import Security
import Darwin

public enum VaultCryptoError: LocalizedError, Sendable {
    case randomGenerationFailed(OSStatus)
    case kdfFailed(CCCryptorStatus)
    case invalidFileFormat
    case unsupportedVersion(UInt32)
    case invalidIterations(UInt32)
    case authenticationFailed
    case invalidKeyLength
    case corruptedPayload

    public var errorDescription: String? {
        switch self {
        case .randomGenerationFailed(let status):
            return "Failed to generate cryptographically secure random bytes (OSStatus \(status))."
        case .kdfFailed(let status):
            return "Key derivation failed (status \(status))."
        case .invalidFileFormat:
            return "The vault file is invalid or corrupted."
        case .unsupportedVersion(let v):
            return "Unsupported vault format version (\(v))."
        case .invalidIterations(let count):
            return "Invalid key derivation parameters (\(count) iterations)."
        case .authenticationFailed:
            return "Incorrect master password or the vault file has been tampered with."
        case .invalidKeyLength:
            return "Invalid encryption key length."
        case .corruptedPayload:
            return "Decrypted vault data is corrupted."
        }
    }
}

public struct VaultEnvelope: Equatable, Sendable {
    public static let magic = Data("PSF1".utf8)
    public static let currentVersion: UInt32 = 1
    public static let kdfPBKDF2SHA256: UInt32 = 1
    public static let defaultIterations: UInt32 = 600_000
    public static let minAcceptedIterations: UInt32 = 100_000
    public static let maxAcceptedIterations: UInt32 = 10_000_000
    public static let saltLength = 32
    public static let keyLength = 32

    public let version: UInt32
    public let kdfID: UInt32
    public let iterations: UInt32
    public let salt: Data
    public let wrappedDEK: Data
    public let encryptedPayload: Data

    public var headerData: Data {
        var data = Data()
        data.append(Self.magic)
        data.appendBigEndian(version)
        data.appendBigEndian(kdfID)
        data.appendBigEndian(iterations)
        data.appendBigEndian(UInt32(salt.count))
        data.append(salt)
        return data
    }

    public var payloadAAD: Data {
        var data = headerData
        data.appendBigEndian(UInt32(wrappedDEK.count))
        data.append(wrappedDEK)
        return data
    }

    public func serialize() -> Data {
        var data = payloadAAD
        data.append(encryptedPayload)
        return data
    }

    public static func parse(from raw: Data) throws -> VaultEnvelope {
        var offset = 0

        func readBytes(_ count: Int) throws -> Data {
            guard count >= 0, offset + count <= raw.count else {
                throw VaultCryptoError.invalidFileFormat
            }
            let slice = raw.subdata(in: offset..<(offset + count))
            offset += count
            return slice
        }

        func readUInt32BE() throws -> UInt32 {
            let bytes = try readBytes(4)
            return bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }

        let fileMagic = try readBytes(4)
        guard fileMagic == Self.magic else {
            throw VaultCryptoError.invalidFileFormat
        }

        let version = try readUInt32BE()
        guard version == Self.currentVersion else {
            throw VaultCryptoError.unsupportedVersion(version)
        }

        let kdfID = try readUInt32BE()
        guard kdfID == Self.kdfPBKDF2SHA256 else {
            throw VaultCryptoError.unsupportedVersion(kdfID)
        }

        let iterations = try readUInt32BE()
        guard iterations >= Self.minAcceptedIterations && iterations <= Self.maxAcceptedIterations else {
            throw VaultCryptoError.invalidIterations(iterations)
        }

        let saltLen = Int(try readUInt32BE())
        guard saltLen >= 16 && saltLen <= 128 else {
            throw VaultCryptoError.invalidFileFormat
        }
        let salt = try readBytes(saltLen)

        let wrappedDEKLen = Int(try readUInt32BE())
        // AES-GCM combined: 12-byte nonce + 32-byte ciphertext + 16-byte tag = 60 bytes
        guard wrappedDEKLen == 60 else {
            throw VaultCryptoError.invalidFileFormat
        }
        let wrappedDEK = try readBytes(wrappedDEKLen)

        let remaining = raw.count - offset
        // Must contain at least nonce (12) + tag (16)
        guard remaining >= 28 else {
            throw VaultCryptoError.invalidFileFormat
        }
        let encryptedPayload = try readBytes(remaining)

        return VaultEnvelope(
            version: version,
            kdfID: kdfID,
            iterations: iterations,
            salt: salt,
            wrappedDEK: wrappedDEK,
            encryptedPayload: encryptedPayload
        )
    }
}

public enum VaultCrypto {
    /// Generates cryptographically secure random bytes using the OS CSPRNG.
    public static func randomBytes(count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        guard status == errSecSuccess else {
            throw VaultCryptoError.randomGenerationFailed(status)
        }
        defer { secureZero(&bytes) }
        return Data(bytes)
    }

    /// Generates a new random 256-bit Data Encryption Key (DEK).
    public static func generateDEK() throws -> Data {
        try randomBytes(count: VaultEnvelope.keyLength)
    }

    /// Overwrites a Data buffer with zeroes using `memset_s` so the compiler cannot optimize it away.
    public static func secureZero(_ data: inout Data) {
        let count = data.count
        guard count > 0 else { return }
        data.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            _ = memset_s(base, count, 0, count)
        }
        data = Data()
    }

    /// Overwrites a byte array with zeroes using `memset_s`.
    public static func secureZero(_ bytes: inout [UInt8]) {
        let count = bytes.count
        guard count > 0 else { return }
        bytes.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            _ = memset_s(base, count, 0, count)
        }
        bytes.removeAll(keepingCapacity: false)
    }

    /// Constant-time equality check to avoid timing side channels.
    public static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            diff |= (a ^ b)
        }
        return diff == 0
    }

    /// Derives a 256-bit Key Encryption Key (KEK) from a password and salt via PBKDF2-HMAC-SHA256.
    public static func deriveKey(
        password: String,
        salt: Data,
        iterations: UInt32 = VaultEnvelope.defaultIterations
    ) throws -> Data {
        var passwordBytes = Array(password.utf8)
        defer { secureZero(&passwordBytes) }

        var derived = [UInt8](repeating: 0, count: VaultEnvelope.keyLength)
        let status: CCCryptorStatus = salt.withUnsafeBytes { saltPtr in
            let saltBase = saltPtr.bindMemory(to: UInt8.self).baseAddress
            return passwordBytes.withUnsafeBytes { pwdPtr in
                let pwdBase = pwdPtr.bindMemory(to: Int8.self).baseAddress
                return CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pwdBase,
                    passwordBytes.count,
                    saltBase,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    iterations,
                    &derived,
                    derived.count
                )
            }
        }
        guard status == kCCSuccess else {
            secureZero(&derived)
            throw VaultCryptoError.kdfFailed(status)
        }
        defer { secureZero(&derived) }
        return Data(derived)
    }

    /// Wraps a DEK with a KEK using AES-256-GCM bound to header AAD.
    public static func wrapDEK(_ dek: Data, using kek: Data, headerAAD: Data) throws -> Data {
        guard dek.count == VaultEnvelope.keyLength, kek.count == VaultEnvelope.keyLength else {
            throw VaultCryptoError.invalidKeyLength
        }
        let key = SymmetricKey(data: kek)
        let sealed = try AES.GCM.seal(dek, using: key, authenticating: headerAAD)
        guard let combined = sealed.combined else {
            throw VaultCryptoError.invalidFileFormat
        }
        return combined
    }

    /// Unwraps a DEK with a KEK using AES-256-GCM verifying header AAD.
    public static func unwrapDEK(_ wrappedDEK: Data, using kek: Data, headerAAD: Data) throws -> Data {
        guard kek.count == VaultEnvelope.keyLength else {
            throw VaultCryptoError.invalidKeyLength
        }
        let key = SymmetricKey(data: kek)
        do {
            let box = try AES.GCM.SealedBox(combined: wrappedDEK)
            let dek = try AES.GCM.open(box, using: key, authenticating: headerAAD)
            guard dek.count == VaultEnvelope.keyLength else {
                throw VaultCryptoError.invalidKeyLength
            }
            return dek
        } catch {
            throw VaultCryptoError.authenticationFailed
        }
    }

    /// Creates a brand-new encrypted envelope for a payload, returning both the envelope and the DEK.
    public static func createEnvelope(
        payload: VaultPayload,
        masterPassword: String,
        iterations: UInt32 = VaultEnvelope.defaultIterations
    ) throws -> (envelope: VaultEnvelope, dek: Data) {
        let dek = try generateDEK()
        let envelope = try buildEnvelope(
            payload: payload,
            dek: dek,
            masterPassword: masterPassword,
            iterations: iterations
        )
        return (envelope, dek)
    }

    /// Encrypts a payload using an existing DEK and wraps the DEK using the master password.
    public static func buildEnvelope(
        payload: VaultPayload,
        dek: Data,
        masterPassword: String,
        iterations: UInt32 = VaultEnvelope.defaultIterations
    ) throws -> VaultEnvelope {
        guard dek.count == VaultEnvelope.keyLength else {
            throw VaultCryptoError.invalidKeyLength
        }
        let salt = try randomBytes(count: VaultEnvelope.saltLength)
        var kek = try deriveKey(password: masterPassword, salt: salt, iterations: iterations)
        defer { secureZero(&kek) }

        var header = Data()
        header.append(VaultEnvelope.magic)
        header.appendBigEndian(VaultEnvelope.currentVersion)
        header.appendBigEndian(VaultEnvelope.kdfPBKDF2SHA256)
        header.appendBigEndian(iterations)
        header.appendBigEndian(UInt32(salt.count))
        header.append(salt)

        let wrappedDEK = try wrapDEK(dek, using: kek, headerAAD: header)

        var payloadAAD = header
        payloadAAD.appendBigEndian(UInt32(wrappedDEK.count))
        payloadAAD.append(wrappedDEK)

        let encryptedPayload = try encryptPayload(payload, dek: dek, payloadAAD: payloadAAD)

        return VaultEnvelope(
            version: VaultEnvelope.currentVersion,
            kdfID: VaultEnvelope.kdfPBKDF2SHA256,
            iterations: iterations,
            salt: salt,
            wrappedDEK: wrappedDEK,
            encryptedPayload: encryptedPayload
        )
    }

    /// Re-encrypts only the payload within an existing envelope (no need to re-run PBKDF2 on save!).
    public static func updatePayload(
        in existing: VaultEnvelope,
        payload: VaultPayload,
        dek: Data
    ) throws -> VaultEnvelope {
        let encryptedPayload = try encryptPayload(payload, dek: dek, payloadAAD: existing.payloadAAD)
        return VaultEnvelope(
            version: existing.version,
            kdfID: existing.kdfID,
            iterations: existing.iterations,
            salt: existing.salt,
            wrappedDEK: existing.wrappedDEK,
            encryptedPayload: encryptedPayload
        )
    }

    /// Re-wraps the DEK with a new master password, returning a fresh envelope with a new salt.
    public static func rewrapEnvelope(
        payload: VaultPayload,
        dek: Data,
        newMasterPassword: String,
        iterations: UInt32 = VaultEnvelope.defaultIterations
    ) throws -> VaultEnvelope {
        try buildEnvelope(
            payload: payload,
            dek: dek,
            masterPassword: newMasterPassword,
            iterations: iterations
        )
    }

    /// Decrypts an envelope using the master password, returning the payload and DEK.
    public static func openEnvelope(
        _ envelope: VaultEnvelope,
        masterPassword: String
    ) throws -> (payload: VaultPayload, dek: Data) {
        var kek = try deriveKey(
            password: masterPassword,
            salt: envelope.salt,
            iterations: envelope.iterations
        )
        defer { secureZero(&kek) }

        let dek = try unwrapDEK(envelope.wrappedDEK, using: kek, headerAAD: envelope.headerData)
        let payload = try decryptPayload(from: envelope, dek: dek)
        return (payload, dek)
    }

    /// Decrypts an envelope directly using the unlocked DEK (e.g., after Touch ID verification).
    public static func decryptPayload(from envelope: VaultEnvelope, dek: Data) throws -> VaultPayload {
        guard dek.count == VaultEnvelope.keyLength else {
            throw VaultCryptoError.invalidKeyLength
        }
        let key = SymmetricKey(data: dek)
        let jsonData: Data
        do {
            let box = try AES.GCM.SealedBox(combined: envelope.encryptedPayload)
            jsonData = try AES.GCM.open(box, using: key, authenticating: envelope.payloadAAD)
        } catch {
            throw VaultCryptoError.authenticationFailed
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(VaultPayload.self, from: jsonData)
        } catch {
            throw VaultCryptoError.corruptedPayload
        }
    }

    private static func encryptPayload(_ payload: VaultPayload, dek: Data, payloadAAD: Data) throws -> Data {
        guard dek.count == VaultEnvelope.keyLength else {
            throw VaultCryptoError.invalidKeyLength
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var jsonData = try encoder.encode(payload)
        defer { secureZero(&jsonData) }

        let key = SymmetricKey(data: dek)
        let sealed = try AES.GCM.seal(jsonData, using: key, authenticating: payloadAAD)
        guard let combined = sealed.combined else {
            throw VaultCryptoError.invalidFileFormat
        }
        return combined
    }

    /// Returns a SHA-256 hex digest (used strictly in-memory for duplicate password detection).
    public static func sha256Hex(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

private extension Data {
    mutating func appendBigEndian(_ value: UInt32) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { bytes in
            append(contentsOf: bytes)
        }
    }
}
