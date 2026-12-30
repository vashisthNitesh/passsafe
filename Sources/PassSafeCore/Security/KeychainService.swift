import Foundation
import Security

public enum KeychainError: LocalizedError, Sendable {
    case unexpectedStatus(OSStatus)
    case itemNotFound
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            return "Keychain error: \(message)"
        case .itemNotFound:
            return "No saved Touch ID key found in Keychain."
        case .invalidData:
            return "Saved Keychain data is corrupted."
        }
    }
}

/// Stores and retrieves the vault's DEK and biometric domain state in the macOS Keychain.
/// Uses `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` so keys never sync via iCloud and
/// are only accessible while the Mac is unlocked.
public final class KeychainService: Sendable {
    private let service: String
    private static let dekAccount = "vault-dek"
    private static let domainStateAccount = "biometry-domain-state"

    public init(service: String = "com.passsafe.macos.vault") {
        self.service = service
    }

    public func storeBiometricDEK(_ dek: Data, domainState: Data?) throws {
        try store(data: dek, account: Self.dekAccount)
        if let domainState {
            try store(data: domainState, account: Self.domainStateAccount)
        } else {
            delete(account: Self.domainStateAccount)
        }
    }

    public func loadBiometricDEK() throws -> Data {
        try load(account: Self.dekAccount)
    }

    public func loadDomainState() -> Data? {
        try? load(account: Self.domainStateAccount)
    }

    public func hasBiometricKey() -> Bool {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: Self.dekAccount,
            kSecReturnAttributes: false,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    public func clearBiometricData() {
        delete(account: Self.dekAccount)
        delete(account: Self.domainStateAccount)
    }

    private func store(data: Data, account: String) throws {
        let baseQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]

        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        addQuery[kSecAttrLabel] = "PassSafe Biometric Key"
        addQuery[kSecAttrSynchronizable] = kCFBooleanFalse

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    private func load(account: String) throws -> Data {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            throw KeychainError.itemNotFound
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = result as? Data else {
            throw KeychainError.invalidData
        }
        return data
    }

    private func delete(account: String) {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
