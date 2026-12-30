import SwiftUI
import AppKit
import PassSafeCore

struct EntryDetailView: View {
    @EnvironmentObject private var store: VaultStore
    let entry: VaultEntry
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onToggleFavorite: () -> Void
    let onCopyPassword: () -> Void
    let onCopyUsername: () -> Void

    @State private var revealPassword = false
    @State private var revealedCustomFieldIDs: Set<UUID> = []
    @State private var showDeleteConfirm = false

    private var strength: PasswordStrength {
        PasswordGenerator.assessStrength(of: entry.password)
    }

    private var isPasswordCopied: Bool {
        store.clipboard.lastCopiedToken == "pwd-\(entry.id)"
    }

    private var isUsernameCopied: Bool {
        store.clipboard.lastCopiedToken == "usr-\(entry.id)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                // Primary Credentials Card
                VStack(spacing: 0) {
                    if !entry.username.isEmpty {
                        credentialRow(
                            label: "Username / Email",
                            value: entry.username,
                            isMonospaced: false,
                            isCopied: isUsernameCopied,
                            onCopy: onCopyUsername
                        )
                        Divider().padding(.leading, 16)
                    }

                    // Password Row
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text("Password")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Text(strength.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color(hex: strength.colorHex))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule().fill(Color(hex: strength.colorHex).opacity(0.14))
                                    )
                            }

                            if revealPassword {
                                ColoredPasswordText(password: entry.password, fontSize: 16)
                            } else {
                                Text(String(repeating: "•", count: min(24, max(8, entry.password.count))))
                                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                                    .tracking(2)
                                    .foregroundStyle(.primary.opacity(0.85))
                            }
                        }

                        Spacer()

                        Button {
                            revealPassword.toggle()
                            store.recordUserActivity()
                        } label: {
                            Image(systemName: revealPassword ? "eye.slash" : "eye")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 32, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                        .help(revealPassword ? "Hide password" : "Reveal password")

                        Button(action: onCopyPassword) {
                            HStack(spacing: 6) {
                                Image(systemName: isPasswordCopied ? "checkmark" : "doc.on.doc.fill")
                                Text(isPasswordCopied ? "Copied!" : "Copy")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isPasswordCopied ? AnyShapeStyle(AppTheme.emeraldDark) : AnyShapeStyle(AppTheme.brandGradient))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Copy password (⌘C)")
                    }
                    .padding(16)

                    if !entry.url.isEmpty {
                        Divider().padding(.leading, 16)
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Website")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Text(entry.url)
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.cyan)
                                    .lineLimit(1)
                                    .underline(entry.normalizedURL != nil)
                                    .onTapGesture {
                                        if entry.normalizedURL != nil {
                                            store.openAndFill(entry: entry)
                                        }
                                    }
                                    .help("Click to open website and auto-fill automatically")
                            }
                            Spacer()
                            if entry.normalizedURL != nil {
                                Button {
                                    store.openAndFill(entry: entry)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "arrow.up.right.square.fill")
                                        Text("Open & Fill")
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(AppTheme.brandGradient)
                                    )
                                }
                                .buttonStyle(.plain)
                                .help("Open website in browser with floating Autofill Helper")
                            }
                            copyMiniButton(
                                isCopied: store.clipboard.lastCopiedToken == "url-\(entry.id)",
                                action: {
                                    store.clipboard.copy(
                                        entry.url,
                                        label: "Website URL copied",
                                        token: "url-\(entry.id)",
                                        isSecret: false,
                                        clearAfter: store.clipboardClearInterval
                                    )
                                }
                            )
                        }
                        .padding(16)
                    }
                }
                .cardSurface(cornerRadius: 14)

                // Custom Fields
                if !entry.customFields.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Custom Fields")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                            .padding(.bottom, 6)

                        ForEach(Array(entry.customFields.enumerated()), id: \.element.id) { idx, field in
                            if idx > 0 { Divider().padding(.leading, 16) }
                            let revealed = !field.isSecret || revealedCustomFieldIDs.contains(field.id)
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(field.label.isEmpty ? "Field" : field.label)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Text(revealed ? field.value : String(repeating: "•", count: min(16, max(6, field.value.count))))
                                        .font(.system(.subheadline, design: field.isSecret ? .monospaced : .default))
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                if field.isSecret {
                                    Button {
                                        if revealedCustomFieldIDs.contains(field.id) {
                                            revealedCustomFieldIDs.remove(field.id)
                                        } else {
                                            revealedCustomFieldIDs.insert(field.id)
                                        }
                                    } label: {
                                        Image(systemName: revealed ? "eye.slash" : "eye")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .frame(width: 28, height: 28)
                                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                copyMiniButton(
                                    isCopied: store.clipboard.lastCopiedToken == "cf-\(field.id)",
                                    action: {
                                        store.clipboard.copy(
                                            field.value,
                                            label: "\(field.label.isEmpty ? "Field" : field.label) copied",
                                            token: "cf-\(field.id)",
                                            isSecret: field.isSecret,
                                            clearAfter: store.clipboardClearInterval
                                        )
                                    }
                                )
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                    .cardSurface(cornerRadius: 14)
                }

                // Notes
                if !entry.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Notes")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            copyMiniButton(
                                isCopied: store.clipboard.lastCopiedToken == "notes-\(entry.id)",
                                action: {
                                    store.clipboard.copy(
                                        entry.notes,
                                        label: "Notes copied",
                                        token: "notes-\(entry.id)",
                                        isSecret: true,
                                        clearAfter: store.clipboardClearInterval
                                    )
                                }
                            )
                        }
                        Text(entry.notes)
                            .font(.subheadline)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .cardSurface(cornerRadius: 14)
                }

                // Security & Metadata Card
                VStack(alignment: .leading, spacing: 14) {
                    Text("Password Health")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    PasswordStrengthBar(password: entry.password)

                    Divider()

                    HStack {
                        metadataItem(title: "Password Changed", date: entry.passwordChangedAt)
                        Spacer()
                        metadataItem(title: "Last Updated", date: entry.updatedAt)
                        Spacer()
                        metadataItem(title: "Created", date: entry.createdAt)
                    }
                }
                .padding(16)
                .cardSurface(cornerRadius: 14)
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: entry.id) { _, _ in
            revealPassword = false
            revealedCustomFieldIDs.removeAll()
        }
        .confirmationDialog(
            "Delete \"\(entry.title)\"?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Password", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently remove this entry from your encrypted vault.")
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            EntryAvatarView(entry: entry, size: 58)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(entry.title)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    if entry.isFavorite {
                        Image(systemName: "star.fill")
                            .foregroundStyle(AppTheme.amber)
                    }
                }
                HStack(spacing: 8) {
                    Label(entry.category.rawValue, systemImage: entry.category.symbolName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(hex: entry.category.accentHex))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(hex: entry.category.accentHex).opacity(0.14)))

                    if let tagName = entry.colorTagName, let hex = entry.colorHex {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 8, height: 8)
                            Text(tagName)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(hex: hex))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(hex: hex).opacity(0.14)))
                    }

                    if let host = entry.displayHost {
                        Text(host)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Menu {
                    Button {
                        store.setEntryColor(id: entry.id, colorHex: nil)
                    } label: {
                        HStack {
                            Text("Default (\(entry.category.rawValue))")
                            if entry.colorHex == nil { Image(systemName: "checkmark") }
                        }
                    }
                    Divider()
                    ForEach(EntryColorOption.palette) { option in
                        Button {
                            store.setEntryColor(id: entry.id, colorHex: option.hex)
                        } label: {
                            HStack {
                                Image(systemName: entry.colorHex?.caseInsensitiveCompare(option.hex) == .orderedSame ? "checkmark.circle.fill" : "circle.fill")
                                Text(option.name)
                            }
                        }
                    }
                } label: {
                    Circle()
                        .fill(Color(hex: entry.effectiveColorHex))
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Change Color Code")

                Button(action: onToggleFavorite) {
                    Image(systemName: entry.isFavorite ? "star.fill" : "star")
                        .font(.subheadline)
                        .foregroundStyle(entry.isFavorite ? AppTheme.amber : .secondary)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help(entry.isFavorite ? "Remove from Favorites" : "Add to Favorites")

                Button(action: onEdit) {
                    Label("Edit", systemImage: "pencil")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(.plain)

                Button {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.danger)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.danger.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Delete Entry")
            }
        }
    }

    private func credentialRow(
        label: String,
        value: String,
        isMonospaced: Bool,
        isCopied: Bool,
        onCopy: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 15, weight: .medium, design: isMonospaced ? .monospaced : .default))
                    .textSelection(.enabled)
            }
            Spacer()
            copyMiniButton(isCopied: isCopied, action: onCopy)
        }
        .padding(16)
    }

    private func copyMiniButton(isCopied: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                Text(isCopied ? "Copied" : "Copy")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isCopied ? AppTheme.emerald : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isCopied ? AppTheme.emerald.opacity(0.14) : Color.primary.opacity(0.06))
            )
        }
        .buttonStyle(.plain)
    }

    private func metadataItem(title: String, date: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(date.formatted(date: .abbreviated, time: .shortened))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }
}
