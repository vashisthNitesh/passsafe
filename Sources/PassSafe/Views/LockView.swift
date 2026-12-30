import SwiftUI
import PassSafeCore

struct LockView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var masterPassword = ""
    @State private var showPassword = false
    @State private var didAutoPrompt = false
    @State private var pulse = false
    @FocusState private var passwordFocused: Bool

    var body: some View {
        ZStack {
            ambientBackground

            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    ShieldLogoView(size: 76)
                    Text("PassSafe")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Your vault is encrypted and locked.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 20) {
                    if store.isTouchIDEnabled && store.biometricAvailability.isAvailable {
                        VStack(spacing: 12) {
                            Button {
                                triggerTouchID()
                            } label: {
                                ZStack {
                                    Circle()
                                        .stroke(AppTheme.emerald.opacity(pulse ? 0.0 : 0.35), lineWidth: 2)
                                        .frame(width: pulse ? 104 : 76, height: pulse ? 104 : 76)
                                        .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false), value: pulse)

                                    Circle()
                                        .fill(AppTheme.emerald.opacity(0.14))
                                        .frame(width: 76, height: 76)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(AppTheme.brandGradient, lineWidth: 2)
                                        )

                                    if store.isBusy {
                                        ProgressView()
                                            .controlSize(.regular)
                                    } else {
                                        Image(systemName: store.biometricAvailability.symbolName)
                                            .font(.system(size: 36, weight: .medium))
                                            .foregroundStyle(AppTheme.emerald)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isBusy)

                            Text("Click to unlock with \(store.biometricAvailability.displayName)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                        }
                        .padding(.top, 4)

                        HStack(spacing: 12) {
                            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                            Text("OR")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                        }
                    }

                    VStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill")
                                .foregroundStyle(.secondary)
                            Group {
                                if showPassword {
                                    TextField("Master password", text: $masterPassword)
                                } else {
                                    SecureField("Master password", text: $masterPassword)
                                }
                            }
                            .textFieldStyle(.plain)
                            .focused($passwordFocused)
                            .onSubmit {
                                unlockWithPassword()
                            }

                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.05))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                                )
                        )

                        Button(action: unlockWithPassword) {
                            HStack(spacing: 8) {
                                if store.isBusy {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "lock.open.fill")
                                }
                                if store.lockoutSecondsRemaining > 0 {
                                    Text("Wait \(store.lockoutSecondsRemaining)s…")
                                        .fontWeight(.semibold)
                                } else {
                                    Text(store.isBusy ? "Decrypting…" : "Unlock Vault")
                                        .fontWeight(.semibold)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .foregroundStyle(.white)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(canUnlock ? AnyShapeStyle(AppTheme.brandGradient) : AnyShapeStyle(Color.secondary.opacity(0.3)))
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canUnlock)
                    }

                    if let error = store.statusError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.danger)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(AppTheme.danger.opacity(0.10))
                            )
                    }
                }
                .padding(26)
                .cardSurface(cornerRadius: 18)
                .frame(maxWidth: 400)

                HStack(spacing: 8) {
                    SecurityPill(icon: "lock.fill", text: "AES-256-GCM")
                    SecurityPill(icon: "key.radiowaves.forward", text: "PBKDF2 600K")
                    SecurityPill(icon: "eye.slash.fill", text: "Zero-Knowledge")
                }
            }
            .padding(32)
        }
        .onAppear {
            store.refreshBiometricStatus()
            pulse = true
            passwordFocused = !store.isTouchIDEnabled
            if !didAutoPrompt && store.isTouchIDEnabled && store.autoPromptTouchID {
                didAutoPrompt = true
                Task {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard store.state == .locked else { return }
                    _ = await store.unlockWithTouchID()
                    if store.state == .locked {
                        passwordFocused = true
                    }
                }
            }
        }
    }

    private var canUnlock: Bool {
        !masterPassword.isEmpty && !store.isBusy && store.lockoutSecondsRemaining == 0
    }

    private var ambientBackground: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [AppTheme.emerald.opacity(0.16), .clear],
                center: .center,
                startRadius: 30,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
    }

    private func triggerTouchID() {
        Task {
            _ = await store.unlockWithTouchID()
            if store.state == .locked {
                passwordFocused = true
            }
        }
    }

    private func unlockWithPassword() {
        guard canUnlock else { return }
        let pwd = masterPassword
        Task {
            let ok = await store.unlockWithMasterPassword(pwd)
            if ok {
                masterPassword = ""
            } else {
                masterPassword = ""
                passwordFocused = true
            }
        }
    }
}
