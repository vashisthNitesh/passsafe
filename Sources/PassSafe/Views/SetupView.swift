import SwiftUI
import PassSafeCore

struct SetupView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var masterPassword = ""
    @State private var confirmPassword = ""
    @State private var showPassword = false
    @State private var enableTouchID = true

    private var passwordsMatch: Bool {
        !confirmPassword.isEmpty && masterPassword == confirmPassword
    }

    private var canSubmit: Bool {
        masterPassword.count >= 8 && passwordsMatch && !store.isBusy
    }

    var body: some View {
        ZStack {
            ambientBackground

            ScrollView {
                VStack(spacing: 26) {
                    VStack(spacing: 14) {
                        ShieldLogoView(size: 74)
                        Text("Welcome to PassSafe")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                        Text("Your private, zero-knowledge password vault built for Mac.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 8) {
                            SecurityPill(icon: "lock.fill", text: "AES-256-GCM")
                            SecurityPill(icon: "touchid", text: "Touch ID")
                            SecurityPill(icon: "wifi.slash", text: "100% Offline")
                        }
                        .padding(.top, 2)
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Create Master Password")
                                    .font(.headline)
                                Spacer()
                                Button {
                                    showPassword.toggle()
                                } label: {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help(showPassword ? "Hide password" : "Show password")
                            }

                            Group {
                                if showPassword {
                                    TextField("At least 8 characters (passphrase recommended)", text: $masterPassword)
                                } else {
                                    SecureField("At least 8 characters (passphrase recommended)", text: $masterPassword)
                                }
                            }
                            .textFieldStyle(.plain)
                            .padding(12)
                            .background(fieldBackground)

                            PasswordStrengthBar(password: masterPassword)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Confirm Master Password")
                                .font(.headline)

                            Group {
                                if showPassword {
                                    TextField("Re-enter master password", text: $confirmPassword)
                                } else {
                                    SecureField("Re-enter master password", text: $confirmPassword)
                                }
                            }
                            .textFieldStyle(.plain)
                            .padding(12)
                            .background(fieldBackground)
                            .onSubmit {
                                if canSubmit { createVault() }
                            }

                            if !confirmPassword.isEmpty && !passwordsMatch {
                                Label("Passwords do not match", systemImage: "exclamationmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.danger)
                            } else if passwordsMatch {
                                Label("Passwords match", systemImage: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.emerald)
                            }
                        }

                        if store.biometricAvailability.isAvailable {
                            Toggle(isOn: $enableTouchID) {
                                HStack(spacing: 10) {
                                    Image(systemName: store.biometricAvailability.symbolName)
                                        .font(.title3)
                                        .foregroundStyle(AppTheme.emerald)
                                        .frame(width: 26)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Unlock with \(store.biometricAvailability.displayName)")
                                            .font(.subheadline.weight(.semibold))
                                        Text("Use your fingerprint every day. Automatically resets if fingerprints change.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .toggleStyle(.switch)
                            .tint(AppTheme.emerald)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(AppTheme.emerald.opacity(0.08))
                            )
                        }

                        if let error = store.statusError {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(AppTheme.danger)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AppTheme.danger.opacity(0.10))
                                )
                        }

                        Button(action: createVault) {
                            HStack(spacing: 8) {
                                if store.isBusy {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "checkmark.shield.fill")
                                }
                                Text(store.isBusy ? "Encrypting Vault…" : "Create Encrypted Vault")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(.white)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(canSubmit ? AnyShapeStyle(AppTheme.brandGradient) : AnyShapeStyle(Color.secondary.opacity(0.3)))
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmit)

                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                            Text("Your master password is never stored anywhere. It encrypts your vault key with PBKDF2-SHA256 (600,000 iterations) and AES-256-GCM. Please remember it — nobody can recover a lost master password.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(26)
                    .cardSurface(cornerRadius: 18)
                    .frame(maxWidth: 460)
                }
                .padding(.vertical, 36)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            store.refreshBiometricStatus()
            enableTouchID = store.biometricAvailability.isAvailable
        }
    }

    private var ambientBackground: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [AppTheme.emerald.opacity(0.16), .clear],
                center: .top,
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [AppTheme.cyan.opacity(0.10), .clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
    }

    private func createVault() {
        let pwd = masterPassword
        Task {
            let ok = await store.createVault(masterPassword: pwd, enableTouchID: enableTouchID)
            if ok {
                masterPassword = ""
                confirmPassword = ""
            }
        }
    }
}
