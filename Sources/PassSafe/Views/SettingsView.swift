import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PassSafeCore

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: VaultStore

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showImportPrompt = false
    @State private var pendingImportURL: URL?
    @State private var importPassword = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.emerald)
                    Text("Settings & Security")
                        .font(.title3.weight(.bold))
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let error = store.statusError {
                        banner(text: error, icon: "exclamationmark.triangle.fill", color: AppTheme.danger)
                    } else if let notice = store.statusNotice {
                        banner(text: notice, icon: "checkmark.circle.fill", color: AppTheme.emerald)
                    }

                    // Biometrics & Auto-Lock
                    settingsCard(title: "Protection & Unlock", icon: "touchid") {
                        if store.biometricAvailability.isAvailable {
                            Toggle(isOn: Binding(
                                get: { store.isTouchIDEnabled },
                                set: { enabled in
                                    Task { await store.setTouchIDEnabled(enabled) }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Unlock with \(store.biometricAvailability.displayName)")
                                        .font(.subheadline.weight(.medium))
                                    Text("Automatically invalidated if fingerprints are added or removed in System Settings.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(AppTheme.emerald)

                            if store.isTouchIDEnabled {
                                Divider()
                                Toggle("Automatically prompt \(store.biometricAvailability.displayName) when locked", isOn: $store.autoPromptTouchID)
                                    .font(.subheadline)
                                    .tint(AppTheme.emerald)
                            }
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "touchid")
                                    .foregroundStyle(.secondary)
                                Text("Touch ID is not available on this Mac. Master password unlock is active.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Divider()

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Auto-lock after inactivity")
                                    .font(.subheadline.weight(.medium))
                                Text("Also locks automatically on sleep and macOS screen lock.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: $store.autoLockInterval) {
                                ForEach(AutoLockInterval.allCases) { interval in
                                    Text(interval.label).tag(interval)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 140)
                        }

                        Divider()

                        Toggle(isOn: $store.lockOnAppResign) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lock immediately when switching apps")
                                    .font(.subheadline.weight(.medium))
                                Text("Extra strict mode; leave off if you want to quickly paste passwords into a browser.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(AppTheme.emerald)
                    }

                    // Website Auto-Fill
                    settingsCard(title: "Website Auto-Fill", icon: "bolt.fill") {
                        Toggle(isOn: $store.autoFillAutomatically) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Auto-fill automatically after opening URL")
                                    .font(.subheadline.weight(.medium))
                                Text("Opens the site, fills Username → Tab → Password automatically, and closes the helper pill on its own.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(AppTheme.emerald)

                        if store.autoFillAutomatically {
                            Divider()
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Wait time before filling")
                                        .font(.subheadline.weight(.medium))
                                    Text("Time for the browser page to load before entering credentials.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Picker("", selection: $store.autoFillDelaySeconds) {
                                    Text("1.5 seconds").tag(1.5)
                                    Text("2.5 seconds").tag(2.5)
                                    Text("3.5 seconds").tag(3.5)
                                    Text("5 seconds").tag(5.0)
                                }
                                .labelsHidden()
                                .frame(width: 140)
                            }
                        }

                        Divider()

                        HStack {
                            Text("Fill method")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Picker("", selection: $store.autoFillMethod) {
                                ForEach(AutoTypeMethod.allCases) { m in
                                    Text(m.rawValue).tag(m)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }

                        Divider()

                        Toggle(isOn: $store.autoFillPressEnter) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Press Enter automatically after filling")
                                    .font(.subheadline.weight(.medium))
                                Text("Submits the login form immediately after entering your password.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(AppTheme.emerald)
                    }

                    // Clipboard & Privacy
                    settingsCard(title: "Clipboard & Privacy", icon: "eye.slash.fill") {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Auto-clear copied passwords")
                                    .font(.subheadline.weight(.medium))
                                Text("Copied secrets are flagged as concealed so clipboard managers skip them.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: $store.clipboardClearInterval) {
                                ForEach(ClipboardClearInterval.allCases) { interval in
                                    Text(interval.label).tag(interval)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 170)
                        }

                        Divider()

                        Toggle(isOn: $store.preventScreenCapture) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Block screenshots & screen sharing")
                                    .font(.subheadline.weight(.medium))
                                Text("Prevents macOS screen recording and video calls from capturing the PassSafe window.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(AppTheme.emerald)
                    }

                    // Change Master Password
                    settingsCard(title: "Change Master Password", icon: "key.fill") {
                        SecureField("Current master password", text: $currentPassword)
                            .textFieldStyle(.roundedBorder)
                        SecureField("New master password (8+ characters)", text: $newPassword)
                            .textFieldStyle(.roundedBorder)
                        PasswordStrengthBar(password: newPassword)
                        SecureField("Confirm new master password", text: $confirmPassword)
                            .textFieldStyle(.roundedBorder)

                        HStack {
                            Spacer()
                            Button("Update Master Password") {
                                let cur = currentPassword
                                let nxt = newPassword
                                Task {
                                    let ok = await store.changeMasterPassword(currentPassword: cur, newPassword: nxt)
                                    if ok {
                                        currentPassword = ""
                                        newPassword = ""
                                        confirmPassword = ""
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.emerald)
                            .disabled(currentPassword.isEmpty || newPassword.count < 8 || newPassword != confirmPassword || store.isBusy)
                        }
                    }

                    // Encrypted Backup
                    settingsCard(title: "Encrypted Backup & Storage", icon: "externaldrive.fill.badge.checkmark") {
                        HStack(spacing: 10) {
                            Button {
                                exportBackup()
                            } label: {
                                Label("Export Encrypted Backup", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                chooseImportFile()
                            } label: {
                                Label("Import Backup…", systemImage: "square.and.arrow.down")
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([store.storage.vaultFileURL])
                            } label: {
                                Label("Show Vault File", systemImage: "folder")
                            }
                            .buttonStyle(.borderless)
                        }

                        Text("Vault path: \(store.vaultFilePath)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }

                    // Honest Security Architecture Summary
                    settingsCard(title: "How PassSafe Protects You", icon: "lock.shield.fill") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("• **Encryption at rest**: Every entry is encrypted with AES-256-GCM using a random 256-bit vault key (DEK), with authenticated header AAD to block tampering.")
                            Text("• **Key derivation**: Your Master Password derives the wrapping key via PBKDF2-HMAC-SHA256 (600,000 iterations) with a unique 32-byte random salt.")
                            Text("• **Touch ID binding**: Biometric unlock uses a device-only macOS Keychain key paired with your Mac's fingerprint domain state — adding or removing a fingerprint invalidates quick unlock until you enter your Master Password.")
                            Text("• **Memory & clipboard hygiene**: Keys are zeroed with `memset_s` on lock, secrets carry `ConcealedType` pasteboard flags, and screenshots/screen sharing are blocked by default.")
                            Text("• **100% offline**: Zero servers, zero telemetry, zero third-party dependencies. File permissions are locked to `0600` inside a `0700` folder.")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(22)
            }
        }
        .frame(width: 580, height: 640)
        .onDisappear { store.clearMessages() }
        .alert("Unlock Imported Backup", isPresented: $showImportPrompt) {
            SecureField("Backup master password", text: $importPassword)
            Button("Import") {
                if let url = pendingImportURL {
                    let pwd = importPassword
                    importPassword = ""
                    Task {
                        let ok = await store.importEncryptedBackup(from: url, masterPassword: pwd)
                        if ok { dismiss() }
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                importPassword = ""
                pendingImportURL = nil
            }
        } message: {
            Text("Enter the master password for this encrypted backup file. Importing will replace your current vault.")
        }
    }

    private func settingsCard<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(AppTheme.emerald)
                Text(title)
                    .font(.headline)
            }
            VStack(alignment: .leading, spacing: 12, content: content)
                .padding(16)
                .cardSurface(cornerRadius: 13)
        }
    }

    private func banner(text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline)
            .foregroundStyle(color)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.11))
            )
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.title = "Export Encrypted PassSafe Backup"
        panel.nameFieldStringValue = "PassSafe-Backup-\(dateStamp()).passsafe"
        panel.allowedContentTypes = [UTType(filenameExtension: "passsafe") ?? .data]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            _ = store.exportEncryptedBackup(to: url)
        }
    }

    private func chooseImportFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose Encrypted PassSafe Backup"
        panel.allowedContentTypes = [UTType(filenameExtension: "passsafe") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            pendingImportURL = url
            importPassword = ""
            showImportPrompt = true
        }
    }

    private func dateStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
