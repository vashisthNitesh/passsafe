import Foundation
import LocalAuthentication

public enum BiometricAvailability: Equatable, Sendable {
    case available(biometryName: String, symbolName: String)
    case unavailable(reason: String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    public var displayName: String {
        switch self {
        case .available(let name, _): return name
        case .unavailable: return "Touch ID"
        }
    }

    public var symbolName: String {
        switch self {
        case .available(_, let symbol): return symbol
        case .unavailable: return "touchid"
        }
    }
}

public enum BiometricAuthError: LocalizedError, Sendable {
    case cancelled
    case fallbackRequested
    case biometryChanged
    case unavailable(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Touch ID verification was cancelled."
        case .fallbackRequested:
            return "Enter your master password to unlock."
        case .biometryChanged:
            return "Your Mac fingerprints changed since Touch ID was enabled. For your security, please unlock with your master password to re-enable Touch ID."
        case .unavailable(let reason):
            return reason
        case .failed(let message):
            return message
        }
    }
}

public final class BiometricAuthService: Sendable {
    public init() {}

    public func checkAvailability() -> BiometricAvailability {
        let context = LAContext()
        var error: NSError?
        let canEvaluate = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        guard canEvaluate else {
            let reason = error?.localizedDescription ?? "Biometric authentication is not available on this Mac."
            return .unavailable(reason: reason)
        }
        switch context.biometryType {
        case .touchID:
            return .available(biometryName: "Touch ID", symbolName: "touchid")
        case .faceID:
            return .available(biometryName: "Face ID", symbolName: "faceid")
        case .opticID:
            return .available(biometryName: "Optic ID", symbolName: "opticid")
        case .none:
            return .unavailable(reason: "No biometric sensor is configured on this Mac.")
        @unknown default:
            return .available(biometryName: "Biometrics", symbolName: "touchid")
        }
    }

    /// Captures the current biometric policy domain state (changes whenever fingerprints are added/removed).
    public func currentDomainState() -> Data? {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return nil
        }
        return context.evaluatedPolicyDomainState
    }

    /// Prompts the user for Touch ID (or enrolled biometrics) and returns the verified domain state.
    public func authenticate(reason: String, fallbackTitle: String = "Use Master Password") async throws -> Data? {
        nonisolated(unsafe) let context = LAContext()
        context.localizedFallbackTitle = fallbackTitle
        context.localizedCancelTitle = "Cancel"
        // Never allow silent reuse of a previous Touch ID check
        context.touchIDAuthenticationAllowableReuseDuration = 0

        var canEvalError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &canEvalError) else {
            throw BiometricAuthError.unavailable(
                canEvalError?.localizedDescription ?? "Touch ID is unavailable."
            )
        }

        return try await withCheckedThrowingContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, evalError in
                if success {
                    continuation.resume(returning: context.evaluatedPolicyDomainState)
                    return
                }
                if let laError = evalError as? LAError {
                    switch laError.code {
                    case .userCancel, .appCancel, .systemCancel:
                        continuation.resume(throwing: BiometricAuthError.cancelled)
                    case .userFallback:
                        continuation.resume(throwing: BiometricAuthError.fallbackRequested)
                    case .biometryNotAvailable, .biometryNotEnrolled, .biometryLockout:
                        continuation.resume(throwing: BiometricAuthError.unavailable(laError.localizedDescription))
                    default:
                        continuation.resume(throwing: BiometricAuthError.failed(laError.localizedDescription))
                    }
                } else {
                    continuation.resume(
                        throwing: BiometricAuthError.failed(evalError?.localizedDescription ?? "Authentication failed.")
                    )
                }
            }
        }
    }
}
