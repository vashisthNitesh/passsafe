import SwiftUI
import AppKit
import PassSafeCore

@main
struct PassSafeApp: App {
    @StateObject private var store = VaultStore()
    @State private var autofillController = AutofillPanelController()

    var body: some Scene {
        WindowGroup("PassSafe") {
            RootContentView()
                .environmentObject(store)
                .frame(minWidth: 880, minHeight: 560)
                .background(WindowSecurityConfigurator(preventScreenCapture: store.preventScreenCapture))
                .onAppear {
                    autofillController.attach(to: store)
                    store.onScreenCapturePreferenceChanged = { enabled in
                        applyWindowSharingType(preventCapture: enabled)
                    }
                    store.onVaultDidLock = {
                        autofillController.hide()
                    }
                    applyWindowSharingType(preventCapture: store.preventScreenCapture)
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1080, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Vault") {
                Button("Lock Vault") {
                    store.lock()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(store.state != .unlocked)

                Divider()

                Button("Clear Clipboard Now") {
                    store.clipboard.clearNowIfOwned()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            }
        }
    }

    private func applyWindowSharingType(preventCapture: Bool) {
        let type: NSWindow.SharingType = preventCapture ? .none : .readOnly
        for window in NSApplication.shared.windows {
            window.sharingType = type
        }
    }
}

private struct RootContentView: View {
    @EnvironmentObject private var store: VaultStore

    var body: some View {
        Group {
            switch store.state {
            case .needsSetup:
                SetupView()
                    .transition(.opacity)
            case .locked:
                LockView()
                    .transition(.opacity)
            case .unlocked:
                VaultWorkspaceView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: store.state)
    }
}

/// Applies macOS window-level security flags (`sharingType = .none` to block screenshots & screen sharing)
/// whenever the SwiftUI window attaches or settings change.
private struct WindowSecurityConfigurator: NSViewRepresentable {
    let preventScreenCapture: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            apply(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(to: nsView.window)
        }
    }

    private func apply(to window: NSWindow?) {
        window?.sharingType = preventScreenCapture ? .none : .readOnly
    }
}
