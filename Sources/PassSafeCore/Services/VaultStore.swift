import AppKit
import Combine
import Foundation

public enum VaultSessionState: Equatable, Sendable {
    case needsSetup
    case locked
    case unlocked
}

@MainActor
public final class VaultStore: ObservableObject {
    @Published public private(set) var state: VaultSessionState = .needsSetup
    @Published public private(set) var entries: [VaultEntry] = []
    @Published public private(set) var isBusy: Bool = false
    @Published public var statusError: String?
    @Published public var statusNotice: String?
    @Published public private(set) var biometricAvailability: BiometricAvailability = .unavailable(reason: "Checking…")
    @Published public private(set) var isTouchIDEnabled: Bool = false
    @Published public private(set) var failedAttempts: Int = 0
    @Published public private(set) var lockoutSecondsRemaining: Int = 0

    // Preferences
    @Published public var autoLockInterval: AutoLockInterval {
        didSet {
            defaults.set(autoLockInterval.rawValue, forKey: Keys.autoLockInterval)
            resetInactivityTimer()
        }
    }
    @Published public var clipboardClearInterval: ClipboardClearInterval {
        didSet {
            defaults.set(clipboardClearInterval.rawValue, forKey: Keys.clipboardClearInterval)
        }
    }
    @Published public var preventScreenCapture: Bool {
        didSet {
            defaults.set(preventScreenCapture, forKey: Keys.preventScreenCapture)
            onScreenCapturePreferenceChanged?(preventScreenCapture)
        }
    }
    @Published public var lockOnAppResign: Bool {
        didSet {
            defaults.set(lockOnAppResign, forKey: Keys.lockOnAppResign)
        }
    }
    @Published public var autoPromptTouchID: Bool {
        didSet {
            defaults.set(autoPromptTouchID, forKey: Keys.autoPromptTouchID)
        }
    }
    @Published public var autoFillAutomatically: Bool {
        didSet {
            defaults.set(autoFillAutomatically, forKey: Keys.autoFillAutomatically)
        }
    }
    @Published public var autoFillDelaySeconds: Double {
        didSet {
            defaults.set(autoFillDelaySeconds, forKey: Keys.autoFillDelaySeconds)
        }
    }
    @Published public var autoFillPressEnter: Bool {
        didSet {
            defaults.set(autoFillPressEnter, forKey: Keys.autoFillPressEnter)
        }
    }
    @Published public var autoFillMethod: AutoTypeMethod {
        didSet {
            defaults.set(autoFillMethod.rawValue, forKey: Keys.autoFillMethod)
        }
    }
    @Published public var sortOption: SortOption {
        didSet {
            defaults.set(sortOption.rawValue, forKey: Keys.sortOption)
        }
    }
    @Published public var activeAutofillEntry: VaultEntry?

    public var onScreenCapturePreferenceChanged: ((Bool) -> Void)?
    public var onVaultDidLock: (() -> Void)?

    public let clipboard = ClipboardManager()
    public let storage: VaultStorage
    private let keychain: KeychainService
    private let biometrics: BiometricAuthService
    private let defaults: UserDefaults
    private let kdfIterations: UInt32

    private var currentEnvelope: VaultEnvelope?
    private var currentDEK: Data?
    private var lastActivityDate = Date()
    nonisolated(unsafe) private var inactivityTimer: Timer?
    nonisolated(unsafe) private var lockoutTimer: Timer?
    nonisolated(unsafe) private var systemObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var distributedObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var localObservers: [NSObjectProtocol] = []

    private enum Keys {
        static let autoLockInterval = "passsafe.autoLockInterval"
        static let clipboardClearInterval = "passsafe.clipboardClearInterval"
        static let preventScreenCapture = "passsafe.preventScreenCapture"
        static let lockOnAppResign = "passsafe.lockOnAppResign"
        static let autoPromptTouchID = "passsafe.autoPromptTouchID"
        static let touchIDEnabled = "passsafe.touchIDEnabled"
        static let sortOption = "passsafe.sortOption"
        static let autoFillAutomatically = "passsafe.autoFillAutomatically"
        static let autoFillDelaySeconds = "passsafe.autoFillDelaySeconds"
        static let autoFillPressEnter = "passsafe.autoFillPressEnter"
        static let autoFillMethod = "passsafe.autoFillMethod"
    }

    public var vaultFilePath: String {
        storage.vaultFileURL.path
    }

    public var auditReport: SecurityAuditReport {
        SecurityAudit.analyze(entries: entries)
    }

    public init(
        storage: VaultStorage = VaultStorage(),
        keychain: KeychainService = KeychainService(),
        biometrics: BiometricAuthService = BiometricAuthService(),
        defaults: UserDefaults = .standard,
        kdfIterations: UInt32 = VaultEnvelope.defaultIterations
    ) {
        self.storage = storage
        self.keychain = keychain
        self.biometrics = biometrics
        self.defaults = defaults
        self.kdfIterations = kdfIterations

        self.autoLockInterval = AutoLockInterval(rawValue: defaults.integer(forKey: Keys.autoLockInterval)) ?? .twoMinutes
        let savedClipboard = defaults.object(forKey: Keys.clipboardClearInterval) as? Int
        self.clipboardClearInterval = savedClipboard.flatMap(ClipboardClearInterval.init(rawValue:)) ?? .thirtySeconds
        self.preventScreenCapture = defaults.object(forKey: Keys.preventScreenCapture) as? Bool ?? true
        self.lockOnAppResign = defaults.object(forKey: Keys.lockOnAppResign) as? Bool ?? false
        self.autoPromptTouchID = defaults.object(forKey: Keys.autoPromptTouchID) as? Bool ?? true
        self.autoFillAutomatically = defaults.object(forKey: Keys.autoFillAutomatically) as? Bool ?? true
        let savedDelay = defaults.object(forKey: Keys.autoFillDelaySeconds) as? Double
        self.autoFillDelaySeconds = savedDelay ?? 2.5
        self.autoFillPressEnter = defaults.object(forKey: Keys.autoFillPressEnter) as? Bool ?? false
        let savedMethod = defaults.string(forKey: Keys.autoFillMethod)
        self.autoFillMethod = savedMethod.flatMap(AutoTypeMethod.init(rawValue:)) ?? .paste
        let savedSort = defaults.string(forKey: Keys.sortOption)
        self.sortOption = savedSort.flatMap(SortOption.init(rawValue:)) ?? .recentlyUpdated

        refreshBiometricStatus()

        if storage.vaultExists() {
            self.state = .locked
            self.currentEnvelope = try? storage.loadEnvelope()
        } else {
            self.state = .needsSetup
            self.isTouchIDEnabled = false
        }

        registerSystemObservers()
    }

    deinit {
        inactivityTimer?.invalidate()
        lockoutTimer?.invalidate()
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in systemObservers { wsCenter.removeObserver(obs) }
        let distCenter = DistributedNotificationCenter.default()
        for obs in distributedObservers { distCenter.removeObserver(obs) }
        let localCenter = NotificationCenter.default
        for obs in localObservers { localCenter.removeObserver(obs) }
    }

    public func refreshBiometricStatus() {
        biometricAvailability = biometrics.checkAvailability()
        let prefEnabled = defaults.bool(forKey: Keys.touchIDEnabled)
        isTouchIDEnabled = prefEnabled && biometricAvailability.isAvailable && keychain.hasBiometricKey()
    }

    public func recordUserActivity() {
        guard state == .unlocked else { return }
        lastActivityDate = Date()
    }

    public func clearMessages() {
        statusError = nil
        statusNotice = nil
    }

    // MARK: - Setup & Authentication

    public func createVault(masterPassword: String, enableTouchID: Bool) async -> Bool {
        guard masterPassword.count >= 8 else {
            statusError = "Master password must be at least 8 characters long."
            return false
        }
        clearMessages()
        isBusy = true
        defer { isBusy = false }

        let initialPayload = VaultPayload(entries: [], updatedAt: Date())
        let iterations = self.kdfIterations
        do {
            let (envelope, dek) = try await Task.detached(priority: .userInitiated) {
                try VaultCrypto.createEnvelope(
                    payload: initialPayload,
                    masterPassword: masterPassword,
                    iterations: iterations
                )
            }.value

            try storage.saveEnvelope(envelope)
            self.currentEnvelope = envelope
            self.currentDEK = dek
            self.entries = []
            self.state = .unlocked
            self.failedAttempts = 0
            startInactivityMonitoring()

            if enableTouchID && biometricAvailability.isAvailable {
                do {
                    let domainState = try await biometrics.authenticate(
                        reason: "Enable Touch ID to unlock PassSafe quickly and securely."
                    )
                    try keychain.storeBiometricDEK(dek, domainState: domainState)
                    defaults.set(true, forKey: Keys.touchIDEnabled)
                    isTouchIDEnabled = true
                } catch {
                    defaults.set(false, forKey: Keys.touchIDEnabled)
                    isTouchIDEnabled = false
                    statusNotice = "Vault created! You can enable Touch ID anytime in Settings."
                }
            } else {
                keychain.clearBiometricData()
                defaults.set(false, forKey: Keys.touchIDEnabled)
                isTouchIDEnabled = false
            }
            return true
        } catch {
            statusError = error.localizedDescription
            return false
        }
    }

    public func unlockWithMasterPassword(_ masterPassword: String) async -> Bool {
        guard lockoutSecondsRemaining == 0 else {
            statusError = "Too many attempts. Please wait \(lockoutSecondsRemaining)s."
            return false
        }
        guard !masterPassword.isEmpty else {
            statusError = "Please enter your master password."
            return false
        }
        clearMessages()
        isBusy = true
        defer { isBusy = false }

        do {
            let envelope = try currentEnvelope ?? storage.loadEnvelope()
            let (payload, dek) = try await Task.detached(priority: .userInitiated) {
                try VaultCrypto.openEnvelope(envelope, masterPassword: masterPassword)
            }.value

            self.currentEnvelope = envelope
            self.currentDEK = dek
            self.entries = payload.entries
            self.state = .unlocked
            self.failedAttempts = 0
            self.lockoutSecondsRemaining = 0
            self.lockoutTimer?.invalidate()
            self.lockoutTimer = nil
            startInactivityMonitoring()
            return true
        } catch {
            registerFailedAttempt()
            statusError = error.localizedDescription
            return false
        }
    }

    public func unlockWithTouchID() async -> Bool {
        guard state == .locked else { return false }
        refreshBiometricStatus()
        guard isTouchIDEnabled else {
            statusError = "Touch ID unlock is not enabled."
            return false
        }
        clearMessages()
        isBusy = true
        defer { isBusy = false }

        do {
            let newDomainState = try await biometrics.authenticate(
                reason: "Unlock PassSafe to access your saved passwords."
            )

            // Verify fingerprint set has not changed since Touch ID was enrolled
            if let savedDomainState = keychain.loadDomainState(),
               let newDomainState,
               !VaultCrypto.constantTimeEqual(savedDomainState, newDomainState) {
                keychain.clearBiometricData()
                defaults.set(false, forKey: Keys.touchIDEnabled)
                isTouchIDEnabled = false
                statusError = BiometricAuthError.biometryChanged.localizedDescription
                return false
            }

            var dek = try keychain.loadBiometricDEK()
            let envelope = try currentEnvelope ?? storage.loadEnvelope()
            let payload = try VaultCrypto.decryptPayload(from: envelope, dek: dek)

            self.currentEnvelope = envelope
            self.currentDEK = dek
            VaultCrypto.secureZero(&dek)
            self.entries = payload.entries
            self.state = .unlocked
            self.failedAttempts = 0
            startInactivityMonitoring()
            return true
        } catch BiometricAuthError.cancelled, BiometricAuthError.fallbackRequested {
            // Silent fallback so user can just type their master password
            return false
        } catch {
            statusError = error.localizedDescription
            return false
        }
    }

    public func lock() {
        guard state == .unlocked else { return }
        if var dek = currentDEK {
            VaultCrypto.secureZero(&dek)
        }
        currentDEK = nil
        entries.removeAll(keepingCapacity: false)
        activeAutofillEntry = nil
        state = .locked
        inactivityTimer?.invalidate()
        inactivityTimer = nil
        clearMessages()
        onVaultDidLock?()
    }

    // MARK: - Touch ID & Master Password Management

    public func setTouchIDEnabled(_ enabled: Bool) async -> Bool {
        clearMessages()
        if !enabled {
            keychain.clearBiometricData()
            defaults.set(false, forKey: Keys.touchIDEnabled)
            isTouchIDEnabled = false
            statusNotice = "Touch ID unlock disabled."
            return true
        }

        refreshBiometricStatus()
        guard biometricAvailability.isAvailable else {
            statusError = "Touch ID is not available on this Mac."
            return false
        }
        guard let dek = currentDEK else {
            statusError = "Unlock your vault first to enable Touch ID."
            return false
        }

        do {
            let domainState = try await biometrics.authenticate(
                reason: "Confirm your fingerprint to enable Touch ID unlock for PassSafe."
            )
            try keychain.storeBiometricDEK(dek, domainState: domainState)
            defaults.set(true, forKey: Keys.touchIDEnabled)
            isTouchIDEnabled = true
            statusNotice = "Touch ID unlock enabled."
            return true
        } catch {
            statusError = error.localizedDescription
            return false
        }
    }

    public func changeMasterPassword(currentPassword: String, newPassword: String) async -> Bool {
        guard state == .unlocked, let dek = currentDEK else {
            statusError = "Vault must be unlocked."
            return false
        }
        guard newPassword.count >= 8 else {
            statusError = "New master password must be at least 8 characters long."
            return false
        }
        clearMessages()
        isBusy = true
        defer { isBusy = false }

        do {
            let existing = try currentEnvelope ?? storage.loadEnvelope()
            // Verify current password first
            _ = try await Task.detached(priority: .userInitiated) {
                try VaultCrypto.openEnvelope(existing, masterPassword: currentPassword)
            }.value

            let payload = VaultPayload(entries: entries, updatedAt: Date())
            let iterations = self.kdfIterations
            let newEnvelope = try await Task.detached(priority: .userInitiated) {
                try VaultCrypto.rewrapEnvelope(
                    payload: payload,
                    dek: dek,
                    newMasterPassword: newPassword,
                    iterations: iterations
                )
            }.value

            try storage.saveEnvelope(newEnvelope)
            self.currentEnvelope = newEnvelope
            statusNotice = "Master password updated and vault re-encrypted."
            return true
        } catch {
            statusError = "Current master password is incorrect."
            return false
        }
    }

    // MARK: - CRUD Operations

    @discardableResult
    public func addEntry(_ entry: VaultEntry) -> Bool {
        var newEntry = entry
        let now = Date()
        newEntry.createdAt = now
        newEntry.updatedAt = now
        newEntry.passwordChangedAt = now
        let minOrder = entries.compactMap(\.sortOrder).min() ?? 0
        newEntry.sortOrder = minOrder - 1
        entries.insert(newEntry, at: 0)
        recordUserActivity()
        return persistEntries()
    }

    @discardableResult
    public func updateEntry(_ entry: VaultEntry) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return false }
        var updated = entry
        let now = Date()
        if entries[index].password != entry.password {
            updated.passwordChangedAt = now
        }
        if updated.sortOrder == nil {
            updated.sortOrder = entries[index].sortOrder
        }
        updated.updatedAt = now
        entries[index] = updated
        if activeAutofillEntry?.id == updated.id {
            activeAutofillEntry = updated
        }
        recordUserActivity()
        return persistEntries()
    }

    @discardableResult
    public func setEntryColor(id: UUID, colorHex: String?) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        entries[index].colorHex = colorHex
        entries[index].updatedAt = Date()
        if activeAutofillEntry?.id == id {
            activeAutofillEntry = entries[index]
        }
        recordUserActivity()
        return persistEntries()
    }

    /// Reorders entries according to the supplied ordered visible IDs, switches to `.custom` sort,
    /// and persists the new `sortOrder` values inside the encrypted vault.
    @discardableResult
    public func reorderEntries(orderedVisibleIDs: [UUID], fullBaseOrderIDs: [UUID]) -> Bool {
        var combined = orderedVisibleIDs
        let visibleSet = Set(orderedVisibleIDs)
        for id in fullBaseOrderIDs where !visibleSet.contains(id) {
            combined.append(id)
        }
        var orderMap: [UUID: Int] = [:]
        for (idx, id) in combined.enumerated() {
            orderMap[id] = idx
        }
        for idx in entries.indices {
            if let assigned = orderMap[entries[idx].id] {
                entries[idx].sortOrder = assigned
            }
        }
        entries.sort {
            ($0.sortOrder ?? Int.max) < ($1.sortOrder ?? Int.max)
        }
        sortOption = .custom
        recordUserActivity()
        return persistEntries()
    }

    /// Opens the entry's URL in the default browser and launches the automatic,
    /// self-closing Autofill Helper (no manual click needed when Auto-Fill automatically is on).
    public func openAndFill(entry: VaultEntry) {
        if let url = entry.normalizedURL {
            NSWorkspace.shared.open(url)
        }
        // Only put username on clipboard ahead of time if automatic filling is disabled.
        if !autoFillAutomatically && !entry.username.isEmpty {
            clipboard.copy(
                entry.username,
                label: "Username ready — Autofill helper opened",
                token: "usr-\(entry.id)",
                isSecret: false,
                clearAfter: clipboardClearInterval
            )
        }
        activeAutofillEntry = entry
        recordUserActivity()
    }

    public func stopAutofill() {
        activeAutofillEntry = nil
    }

    @discardableResult
    public func deleteEntry(id: UUID) -> Bool {
        entries.removeAll { $0.id == id }
        if activeAutofillEntry?.id == id {
            activeAutofillEntry = nil
        }
        recordUserActivity()
        return persistEntries()
    }

    @discardableResult
    public func toggleFavorite(id: UUID) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        entries[index].isFavorite.toggle()
        entries[index].updatedAt = Date()
        recordUserActivity()
        return persistEntries()
    }

    // MARK: - Backup Export & Import

    public func exportEncryptedBackup(to url: URL) -> Bool {
        guard let envelope = currentEnvelope ?? (try? storage.loadEnvelope()) else {
            statusError = "No vault available to export."
            return false
        }
        do {
            try storage.exportEnvelope(envelope, to: url)
            statusNotice = "Encrypted backup saved to \(url.lastPathComponent)."
            return true
        } catch {
            statusError = "Export failed: \(error.localizedDescription)"
            return false
        }
    }

    public func importEncryptedBackup(from url: URL, masterPassword: String) async -> Bool {
        clearMessages()
        isBusy = true
        defer { isBusy = false }

        do {
            let envelope = try storage.loadEnvelope(from: url)
            let (payload, dek) = try await Task.detached(priority: .userInitiated) {
                try VaultCrypto.openEnvelope(envelope, masterPassword: masterPassword)
            }.value

            // Replace current vault with verified backup
            try storage.saveEnvelope(envelope)
            self.currentEnvelope = envelope
            self.currentDEK = dek
            self.entries = payload.entries
            self.state = .unlocked
            self.failedAttempts = 0

            // Clear stale Touch ID key from previous vault
            keychain.clearBiometricData()
            defaults.set(false, forKey: Keys.touchIDEnabled)
            isTouchIDEnabled = false

            startInactivityMonitoring()
            statusNotice = "Imported \(payload.entries.count) passwords. Re-enable Touch ID in Settings if desired."
            return true
        } catch {
            statusError = "Import failed: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Persistence & Timers

    private func persistEntries() -> Bool {
        guard let envelope = currentEnvelope, let dek = currentDEK else {
            statusError = "Vault is locked."
            return false
        }
        do {
            let payload = VaultPayload(entries: entries, updatedAt: Date())
            let updatedEnvelope = try VaultCrypto.updatePayload(in: envelope, payload: payload, dek: dek)
            try storage.saveEnvelope(updatedEnvelope)
            self.currentEnvelope = updatedEnvelope
            return true
        } catch {
            statusError = "Failed to save vault: \(error.localizedDescription)"
            return false
        }
    }

    private func registerFailedAttempt() {
        failedAttempts += 1
        let delay: Int
        switch failedAttempts {
        case 1...2: delay = 0
        case 3: delay = 2
        case 4: delay = 5
        case 5: delay = 10
        case 6: delay = 20
        default: delay = 30
        }
        guard delay > 0 else { return }
        lockoutSecondsRemaining = delay
        lockoutTimer?.invalidate()
        lockoutTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.lockoutSecondsRemaining > 1 {
                    self.lockoutSecondsRemaining -= 1
                } else {
                    self.lockoutSecondsRemaining = 0
                    self.lockoutTimer?.invalidate()
                    self.lockoutTimer = nil
                }
            }
        }
    }

    private func startInactivityMonitoring() {
        lastActivityDate = Date()
        resetInactivityTimer()
    }

    private func resetInactivityTimer() {
        inactivityTimer?.invalidate()
        guard state == .unlocked else { return }
        inactivityTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.state == .unlocked else { return }
                let elapsed = Date().timeIntervalSince(self.lastActivityDate)
                if elapsed >= TimeInterval(self.autoLockInterval.rawValue) {
                    self.lock()
                }
            }
        }
    }

    private func registerSystemObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        systemObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.lock()
                }
            }
        )
        systemObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.lock()
                }
            }
        )

        let distCenter = DistributedNotificationCenter.default()
        distributedObservers.append(
            distCenter.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.lock()
                }
            }
        )

        localObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.lockOnAppResign else { return }
                    self.lock()
                }
            }
        )
    }
}
