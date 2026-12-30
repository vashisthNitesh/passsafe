import AppKit
import Combine
import SwiftUI
import PassSafeCore

/// Manages a compact, floating **non-activating** status pill that appears above the browser
/// when clicking a URL / "Open & Fill". When `store.autoFillAutomatically` is enabled, it
/// counts down briefly while the page loads, fills Username → Tab → Password automatically,
/// shows a brief checkmark, and closes itself with zero clicks required.
@MainActor
final class AutofillPanelController {
    private var panel: NSPanel?
    private weak var store: VaultStore?
    private var cancellable: AnyCancellable?
    private var shieldCancellable: AnyCancellable?
    private var workspaceObserver: NSObjectProtocol?
    private var lastExternalAppPID: pid_t?
    private var activeTask: Task<Void, Never>?

    func attach(to store: VaultStore) {
        self.store = store

        if workspaceObserver == nil {
            let selfPID = ProcessInfo.processInfo.processIdentifier
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.processIdentifier != selfPID else {
                    return
                }
                let pid = app.processIdentifier
                Task { @MainActor [weak self] in
                    self?.lastExternalAppPID = pid
                }
            }
        }

        cancellable = store.$activeAutofillEntry
            .receive(on: RunLoop.main)
            .sink { [weak self] entry in
                guard let self else { return }
                if let entry {
                    self.show(entry: entry, store: store)
                } else {
                    self.hide()
                }
            }

        shieldCancellable = store.$preventScreenCapture
            .receive(on: RunLoop.main)
            .sink { [weak self] prevent in
                self?.panel?.sharingType = prevent ? .none : .readOnly
            }
    }

    func show(entry: VaultEntry, store: VaultStore) {
        activeTask?.cancel()
        activeTask = nil

        let size = store.autoFillAutomatically
            ? NSSize(width: 316, height: 74)
            : NSSize(width: 372, height: 172)

        let rootView = AutofillHUDView(
            entry: entry,
            store: store,
            targetAppPIDProvider: { [weak self] in self?.lastExternalAppPID },
            onRegisterTask: { [weak self] task in
                self?.activeTask?.cancel()
                self?.activeTask = task
            },
            onClose: { [weak self, weak store] in
                self?.activeTask?.cancel()
                self?.activeTask = nil
                store?.stopAutofill()
                self?.hide()
            }
        )

        let targetPanel: NSPanel
        if let existing = panel {
            targetPanel = existing
            targetPanel.setContentSize(size)
            targetPanel.contentView = NSHostingView(rootView: rootView)
            targetPanel.sharingType = store.preventScreenCapture ? .none : .readOnly
        } else {
            let newPanel = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            newPanel.isFloatingPanel = true
            newPanel.level = .floating
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            newPanel.isMovableByWindowBackground = true
            newPanel.backgroundColor = .clear
            newPanel.isOpaque = false
            newPanel.hasShadow = true
            newPanel.hidesOnDeactivate = false
            newPanel.sharingType = store.preventScreenCapture ? .none : .readOnly
            newPanel.contentView = NSHostingView(rootView: rootView)
            self.panel = newPanel
            targetPanel = newPanel
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.maxX - size.width - 22
            let y = visible.maxY - size.height - 22
            targetPanel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        targetPanel.orderFrontRegardless()
    }

    func hide() {
        activeTask?.cancel()
        activeTask = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private enum AutoFillHUDPhase: Equatable {
    case countdown(remaining: Double, total: Double)
    case filling
    case done
    case permissionRequired(String)
    case failed(String)
    case manual
}

private struct AutofillHUDView: View {
    let entry: VaultEntry
    @ObservedObject var store: VaultStore
    let targetAppPIDProvider: () -> pid_t?
    let onRegisterTask: (Task<Void, Never>) -> Void
    let onClose: () -> Void

    @State private var phase: AutoFillHUDPhase = .manual
    @State private var manualFeedback: String?
    @State private var hasStartedAuto = false

    var body: some View {
        Group {
            if store.autoFillAutomatically {
                compactAutoPill
            } else {
                manualHelperCard
            }
        }
        .onAppear {
            guard store.autoFillAutomatically, !hasStartedAuto else { return }
            hasStartedAuto = true
            startCountdownAndFill()
        }
    }

    // MARK: - Compact Auto-Filling & Self-Closing Pill

    private var compactAutoPill: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                EntryAvatarView(entry: entry, size: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if let subtitle = statusSubtitle {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(subtitleColor)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 4)

                switch phase {
                case .countdown:
                    Button("Now") {
                        runAutoFillNow()
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.brandGradient))
                    .buttonStyle(.plain)

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Cancel auto-fill")

                case .filling:
                    ProgressView()
                        .controlSize(.small)

                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.emerald)

                case .permissionRequired:
                    Button("Fix") {
                        AutoTypeService.openAccessibilitySettings()
                        onClose()
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.amber))
                    .buttonStyle(.plain)

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                case .failed, .manual:
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if case .countdown(let remaining, let total) = phase {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(AppTheme.brandGradient)
                            .frame(width: geo.size.width * CGFloat(max(0, min(1, remaining / max(0.1, total)))))
                            .animation(.linear(duration: 0.1), value: remaining)
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 316)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1.5)
        )
    }

    private var statusTitle: String {
        switch phase {
        case .countdown(let remaining, _):
            let formatted = String(format: "%.1fs", max(0, remaining))
            return "Filling \(entry.title) in \(formatted)…"
        case .filling:
            return "Filling \(entry.title)…"
        case .done:
            return "Filled \(entry.title)!"
        case .permissionRequired:
            return "Permission Needed"
        case .failed:
            return "Auto-Fill Failed"
        case .manual:
            return entry.title
        }
    }

    private var statusSubtitle: String? {
        switch phase {
        case .countdown:
            return "Focus the username field if needed"
        case .filling:
            return "Entering username & password"
        case .done:
            return "Closing automatically…"
        case .permissionRequired(let reason):
            return reason
        case .failed(let msg):
            return msg
        case .manual:
            return entry.displayHost
        }
    }

    private var subtitleColor: Color {
        switch phase {
        case .permissionRequired: return AppTheme.amber
        case .failed: return AppTheme.danger
        case .done: return AppTheme.emerald
        default: return .secondary
        }
    }

    private var borderColor: Color {
        switch phase {
        case .done: return AppTheme.emerald.opacity(0.65)
        case .permissionRequired: return AppTheme.amber.opacity(0.65)
        case .failed: return AppTheme.danger.opacity(0.65)
        default: return Color(hex: entry.effectiveColorHex).opacity(0.55)
        }
    }

    // MARK: - Manual Helper (when automatic auto-fill is turned off in Settings)

    private var manualHelperCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                EntryAvatarView(entry: entry, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text(entry.displayHost ?? "Autofill Helper")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                if !entry.username.isEmpty {
                    Button {
                        store.clipboard.copy(
                            entry.username,
                            label: "Username copied",
                            token: "usr-\(entry.id)",
                            isSecret: false,
                            clearAfter: store.clipboardClearInterval
                        )
                        manualFeedback = "Username copied!"
                    } label: {
                        Label("User", systemImage: "person.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    store.clipboard.copy(
                        entry.password,
                        label: "Password copied for \(entry.title)",
                        token: "pwd-\(entry.id)",
                        isSecret: true,
                        clearAfter: store.clipboardClearInterval
                    )
                    manualFeedback = "Password copied!"
                } label: {
                    Label("Pass", systemImage: "key.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)

                Button {
                    runAutoFillNow()
                } label: {
                    Label("Auto-Fill", systemImage: "bolt.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.brandGradient))
                }
                .buttonStyle(.plain)
            }

            if let manualFeedback {
                Text(manualFeedback)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppTheme.emerald)
            } else {
                Text("Click the website's username box, then press Auto-Fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 372)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(.regularMaterial))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color(hex: entry.effectiveColorHex).opacity(0.55), lineWidth: 1.5)
        )
    }

    // MARK: - Countdown & Execution

    private func startCountdownAndFill() {
        let total = max(0.8, store.autoFillDelaySeconds)
        phase = .countdown(remaining: total, total: total)

        let task = Task { @MainActor in
            let step: Double = 0.1
            var remaining = total
            while remaining > 0.05 {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: UInt64(step * 1_000_000_000))
                if Task.isCancelled { return }
                remaining = max(0, remaining - step)
                phase = .countdown(remaining: remaining, total: total)
            }
            await executeAutoFill()
        }
        onRegisterTask(task)
    }

    private func runAutoFillNow() {
        let task = Task { @MainActor in
            await executeAutoFill()
        }
        onRegisterTask(task)
    }

    @MainActor
    private func executeAutoFill() async {
        phase = .filling
        let result = await AutoTypeService.typeCredentials(
            username: entry.username,
            password: entry.password,
            pressEnter: store.autoFillPressEnter,
            method: store.autoFillMethod,
            targetAppPID: targetAppPIDProvider()
        )
        guard !Task.isCancelled else { return }
        store.recordUserActivity()

        switch result {
        case .typed:
            phase = .done
            manualFeedback = "Filled!"
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            guard !Task.isCancelled else { return }
            onClose()
        case .permissionRequired(let reason):
            phase = .permissionRequired(reason)
            manualFeedback = reason
        case .failed(let msg):
            phase = .failed(msg)
            manualFeedback = msg
        }
    }
}
