import SwiftUI
import UniformTypeIdentifiers
import PassSafeCore

struct VaultWorkspaceView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var selectedFilter: SidebarFilter = .all
    @State private var selectedEntryID: UUID?
    @State private var searchText = ""
    @State private var draggingEntryID: UUID?
    @State private var dropTargetEntryID: UUID?
    @State private var showEditor = false
    @State private var editingEntry: VaultEntry?
    @State private var showGenerator = false
    @State private var showSettings = false
    @FocusState private var searchFocused: Bool

    private var filteredEntries: [VaultEntry] {
        var result = store.entries

        switch selectedFilter {
        case .all, .securityAudit:
            break
        case .favorites:
            result = result.filter(\.isFavorite)
        case .category(let cat):
            result = result.filter { $0.category == cat }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            result = result.filter { entry in
                entry.title.lowercased().contains(query)
                    || entry.username.lowercased().contains(query)
                    || entry.url.lowercased().contains(query)
                    || entry.notes.lowercased().contains(query)
                    || entry.category.rawValue.lowercased().contains(query)
            }
        }

        switch store.sortOption {
        case .recentlyUpdated:
            result.sort { $0.updatedAt > $1.updatedAt }
        case .custom:
            result.sort {
                let lhs = $0.sortOrder ?? Int.max
                let rhs = $1.sortOrder ?? Int.max
                if lhs != rhs { return lhs < rhs }
                return $0.updatedAt > $1.updatedAt
            }
        case .titleAZ:
            result.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .titleZA:
            result.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedDescending }
        case .newestFirst:
            result.sort { $0.createdAt > $1.createdAt }
        }
        return result
    }

    private var canReorderRows: Bool {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filteredEntries.count > 1
    }

    private var selectedEntry: VaultEntry? {
        guard let selectedEntryID else { return nil }
        return store.entries.first { $0.id == selectedEntryID }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            NavigationSplitView {
                sidebar
                    .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 270)
            } content: {
                if selectedFilter == .securityAudit {
                    SecurityAuditSummaryColumn(
                        report: store.auditReport,
                        onSelectEntry: { entry in
                            selectedFilter = .all
                            selectedEntryID = entry.id
                        }
                    )
                    .navigationSplitViewColumnWidth(min: 290, ideal: 330, max: 420)
                } else {
                    entryListColumn
                        .navigationSplitViewColumnWidth(min: 290, ideal: 330, max: 420)
                }
            } detail: {
                if selectedFilter == .securityAudit && selectedEntry == nil {
                    SecurityAuditView(
                        report: store.auditReport,
                        onFixEntry: { entry in
                            editingEntry = entry
                            showEditor = true
                        },
                        onCopyPassword: { entry in
                            copyPassword(entry)
                        }
                    )
                } else if let entry = selectedEntry {
                    EntryDetailView(
                        entry: entry,
                        onEdit: {
                            editingEntry = entry
                            showEditor = true
                        },
                        onDelete: {
                            store.deleteEntry(id: entry.id)
                            selectedEntryID = filteredEntries.first?.id
                        },
                        onToggleFavorite: {
                            store.toggleFavorite(id: entry.id)
                        },
                        onCopyPassword: {
                            copyPassword(entry)
                        },
                        onCopyUsername: {
                            copyUsername(entry)
                        }
                    )
                } else {
                    emptyDetailState
                }
            }
            .navigationSplitViewStyle(.balanced)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showGenerator = true
                        store.recordUserActivity()
                    } label: {
                        Label("Generator", systemImage: "wand.and.stars")
                    }
                    .help("Password Generator (⌘G)")
                    .keyboardShortcut("g", modifiers: .command)

                    Button {
                        editingEntry = nil
                        showEditor = true
                        store.recordUserActivity()
                    } label: {
                        Label("New Password", systemImage: "plus")
                    }
                    .help("Add New Password (⌘N)")
                    .keyboardShortcut("n", modifiers: .command)

                    Button {
                        showSettings = true
                        store.recordUserActivity()
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .help("Settings (⌘,)")
                    .keyboardShortcut(",", modifiers: .command)

                    Button {
                        store.lock()
                    } label: {
                        Label("Lock Vault", systemImage: "lock.fill")
                    }
                    .help("Lock Vault Now (⌘L)")
                    .keyboardShortcut("l", modifiers: .command)
                }
            }

            // Hidden keyboard shortcut buttons
            Group {
                Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command)
                Button("") {
                    if let entry = selectedEntry { copyPassword(entry) }
                }.keyboardShortcut("c", modifiers: [.command])
                Button("") {
                    if let entry = selectedEntry, !entry.username.isEmpty { copyUsername(entry) }
                }.keyboardShortcut("c", modifiers: [.command, .shift])
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            if let label = store.clipboard.activeLabel {
                ClipboardToastView(
                    label: label,
                    secondsRemaining: store.clipboard.secondsRemaining,
                    totalSeconds: store.clipboard.totalSeconds,
                    onClearNow: { store.clipboard.clearNowIfOwned() },
                    onDismiss: { store.clipboard.dismissToast() }
                )
                .padding(20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.clipboard.activeLabel)
        .sheet(isPresented: $showEditor) {
            EntryEditorSheet(
                existing: editingEntry,
                defaultCategory: defaultCategoryForNewEntry,
                onSave: { saved in
                    if editingEntry != nil {
                        store.updateEntry(saved)
                    } else {
                        store.addEntry(saved)
                        if selectedFilter == .securityAudit {
                            selectedFilter = .all
                        }
                    }
                    selectedEntryID = saved.id
                }
            )
            .environmentObject(store)
        }
        .sheet(isPresented: $showGenerator) {
            PasswordGeneratorSheet(mode: .standalone, onUsePassword: nil)
                .environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
        }
        .onAppear {
            if selectedEntryID == nil {
                selectedEntryID = filteredEntries.first?.id
            }
        }
    }

    private var defaultCategoryForNewEntry: VaultCategory {
        if case .category(let cat) = selectedFilter { return cat }
        return .logins
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: Binding<SidebarFilter?>(
            get: { selectedFilter },
            set: { newValue in
                guard let newValue else { return }
                selectedFilter = newValue
                store.recordUserActivity()
                if newValue == .securityAudit {
                    selectedEntryID = nil
                } else if !filteredEntries.contains(where: { $0.id == selectedEntryID }) {
                    selectedEntryID = filteredEntries.first?.id
                }
            }
        )) {
            Section {
                sidebarRow(.all, count: store.entries.count, color: AppTheme.emerald)
                sidebarRow(.favorites, count: store.entries.filter(\.isFavorite).count, color: AppTheme.amber)
            } header: {
                Text("Vault")
            }

            Section {
                ForEach(VaultCategory.allCases) { category in
                    let count = store.entries.filter { $0.category == category }.count
                    sidebarRow(.category(category), count: count, color: Color(hex: category.accentHex))
                }
            } header: {
                Text("Categories")
            }

            Section {
                let score = store.auditReport.healthScore
                HStack(spacing: 9) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.subheadline)
                        .foregroundStyle(scoreColor(score))
                        .frame(width: 20)
                    Text("Security Audit")
                        .font(.subheadline)
                    Spacer()
                    if !store.entries.isEmpty {
                        Text("\(score)%")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(scoreColor(score))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(scoreColor(score).opacity(0.14)))
                    }
                }
                .tag(SidebarFilter.securityAudit)
            } header: {
                Text("Protection")
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: store.isTouchIDEnabled ? "touchid" : "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.emerald)
                    Text(store.isTouchIDEnabled ? "Touch ID Protected" : "AES-256 Encrypted")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        store.lock()
                    } label: {
                        Text("Lock")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Lock Vault Now (⌘L)")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }

    private func sidebarRow(_ filter: SidebarFilter, count: Int, color: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: filter.symbolName)
                .font(.subheadline)
                .foregroundStyle(color)
                .frame(width: 20)
            Text(filter.title)
                .font(.subheadline)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
        }
        .tag(filter)
    }

    // MARK: - List Column

    private var entryListColumn: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search passwords…", text: $searchText)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onChange(of: searchText) { _, _ in store.recordUserActivity() }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                )

                HStack {
                    Text("\(filteredEntries.count) \(filteredEntries.count == 1 ? "item" : "items")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(SortOption.allCases) { option in
                            Button {
                                store.sortOption = option
                                store.recordUserActivity()
                            } label: {
                                if store.sortOption == option {
                                    Label(option.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(option.rawValue)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: store.sortOption == .custom ? "line.3.horizontal" : "arrow.up.arrow.down")
                            Text(store.sortOption.rawValue)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(store.sortOption == .custom ? AppTheme.emerald : .secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            .padding(12)

            Divider()

            if filteredEntries.isEmpty {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: searchText.isEmpty ? "key.viewfinder" : "magnifyingglass")
                        .font(.system(size: 36))
                        .foregroundStyle(.tertiary)
                    Text(searchText.isEmpty ? "No passwords yet" : "No matches found")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text(searchText.isEmpty
                         ? "Save your first login and copy it in one click anytime."
                         : "Try a different search term or clear your filter.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    if searchText.isEmpty {
                        Button {
                            editingEntry = nil
                            showEditor = true
                        } label: {
                            Label("Add Password", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(.white)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AppTheme.brandGradient)
                                )
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                            EntryRowView(
                                entry: entry,
                                isSelected: selectedEntryID == entry.id,
                                isDropTarget: dropTargetEntryID == entry.id && draggingEntryID != entry.id,
                                canReorder: canReorderRows,
                                isPasswordCopied: store.clipboard.lastCopiedToken == "pwd-\(entry.id)",
                                isUsernameCopied: store.clipboard.lastCopiedToken == "usr-\(entry.id)",
                                onSelect: {
                                    selectedEntryID = entry.id
                                    store.recordUserActivity()
                                },
                                onCopyPassword: { copyPassword(entry) },
                                onCopyUsername: { copyUsername(entry) }
                            )
                            .opacity(draggingEntryID == entry.id ? 0.55 : 1.0)
                            .onDrag {
                                draggingEntryID = entry.id
                                return NSItemProvider(object: entry.id.uuidString as NSString)
                            }
                            .onDrop(
                                of: [.plainText],
                                delegate: EntryReorderDropDelegate(
                                    targetID: entry.id,
                                    draggingID: $draggingEntryID,
                                    dropTargetID: $dropTargetEntryID,
                                    canReorder: canReorderRows,
                                    onMove: { fromID, toID in
                                        moveEntry(fromID: fromID, toID: toID)
                                    }
                                )
                            )
                            .contextMenu {
                                Button {
                                    copyPassword(entry)
                                } label: {
                                    Label("Copy Password", systemImage: "key.fill")
                                }
                                if !entry.username.isEmpty {
                                    Button {
                                        copyUsername(entry)
                                    } label: {
                                        Label("Copy Username", systemImage: "person.fill")
                                    }
                                }
                                if entry.normalizedURL != nil {
                                    Button {
                                        store.openAndFill(entry: entry)
                                    } label: {
                                        Label("Open & Fill Website", systemImage: "arrow.up.right.square.fill")
                                    }
                                }
                                Divider()
                                Menu {
                                    Button("Default (\(entry.category.rawValue))") {
                                        store.setEntryColor(id: entry.id, colorHex: nil)
                                    }
                                    Divider()
                                    ForEach(EntryColorOption.palette) { option in
                                        Button {
                                            store.setEntryColor(id: entry.id, colorHex: option.hex)
                                        } label: {
                                            HStack {
                                                Text(option.name)
                                                if entry.colorHex?.caseInsensitiveCompare(option.hex) == .orderedSame {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                } label: {
                                    Label("Color Code", systemImage: "paintpalette.fill")
                                }
                                if canReorderRows {
                                    Menu {
                                        Button("Move to Top") {
                                            moveEntryByIndex(from: index, to: 0)
                                        }
                                        .disabled(index == 0)
                                        Button("Move Up") {
                                            moveEntryByIndex(from: index, to: max(0, index - 1))
                                        }
                                        .disabled(index == 0)
                                        Button("Move Down") {
                                            moveEntryByIndex(from: index, to: min(filteredEntries.count - 1, index + 1))
                                        }
                                        .disabled(index >= filteredEntries.count - 1)
                                        Button("Move to Bottom") {
                                            moveEntryByIndex(from: index, to: filteredEntries.count - 1)
                                        }
                                        .disabled(index >= filteredEntries.count - 1)
                                    } label: {
                                        Label("Arrange Order", systemImage: "arrow.up.arrow.down")
                                    }
                                }
                                Divider()
                                Button {
                                    store.toggleFavorite(id: entry.id)
                                } label: {
                                    Label(entry.isFavorite ? "Remove Favorite" : "Pin to Favorites", systemImage: entry.isFavorite ? "star.slash" : "star.fill")
                                }
                                Button {
                                    editingEntry = entry
                                    showEditor = true
                                } label: {
                                    Label("Edit…", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    store.deleteEntry(id: entry.id)
                                    if selectedEntryID == entry.id {
                                        selectedEntryID = filteredEntries.first(where: { $0.id != entry.id })?.id
                                    }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
        }
    }

    private var emptyDetailState: some View {
        VStack(spacing: 16) {
            ShieldLogoView(size: 62)
            Text(store.entries.isEmpty ? "Your Vault is Ready" : "Select a Password")
                .font(.title2.weight(.bold))
            Text(store.entries.isEmpty
                 ? "Add your accounts, API keys, or Wi-Fi passwords. Everything stays AES-256 encrypted right on your Mac."
                 : "Choose an item from the list to view details, or click the key icon to copy its password immediately.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 12) {
                Button {
                    editingEntry = nil
                    showEditor = true
                } label: {
                    Label("New Password", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .foregroundStyle(.white)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(AppTheme.brandGradient)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    showGenerator = true
                } label: {
                    Label("Generate Password", systemImage: "wand.and.stars")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copyPassword(_ entry: VaultEntry) {
        store.clipboard.copy(
            entry.password,
            label: "Password copied for \(entry.title)",
            token: "pwd-\(entry.id)",
            isSecret: true,
            clearAfter: store.clipboardClearInterval
        )
        store.recordUserActivity()
    }

    private func copyUsername(_ entry: VaultEntry) {
        store.clipboard.copy(
            entry.username,
            label: "Username copied for \(entry.title)",
            token: "usr-\(entry.id)",
            isSecret: false,
            clearAfter: store.clipboardClearInterval
        )
        store.recordUserActivity()
    }

    private func moveEntry(fromID: UUID, toID: UUID) {
        var visibleIDs = filteredEntries.map(\.id)
        guard let fromIndex = visibleIDs.firstIndex(of: fromID),
              let toIndex = visibleIDs.firstIndex(of: toID),
              fromIndex != toIndex else { return }
        let moved = visibleIDs.remove(at: fromIndex)
        visibleIDs.insert(moved, at: toIndex)
        let fullBase = baseAllEntriesOrder()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            _ = store.reorderEntries(orderedVisibleIDs: visibleIDs, fullBaseOrderIDs: fullBase)
        }
    }

    private func moveEntryByIndex(from: Int, to: Int) {
        var visibleIDs = filteredEntries.map(\.id)
        guard from != to,
              visibleIDs.indices.contains(from),
              visibleIDs.indices.contains(to) else { return }
        let moved = visibleIDs.remove(at: from)
        visibleIDs.insert(moved, at: to)
        let fullBase = baseAllEntriesOrder()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            _ = store.reorderEntries(orderedVisibleIDs: visibleIDs, fullBaseOrderIDs: fullBase)
        }
    }

    private func baseAllEntriesOrder() -> [UUID] {
        var copy = store.entries
        switch store.sortOption {
        case .recentlyUpdated:
            copy.sort { $0.updatedAt > $1.updatedAt }
        case .custom:
            copy.sort {
                let lhs = $0.sortOrder ?? Int.max
                let rhs = $1.sortOrder ?? Int.max
                if lhs != rhs { return lhs < rhs }
                return $0.updatedAt > $1.updatedAt
            }
        case .titleAZ:
            copy.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .titleZA:
            copy.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedDescending }
        case .newestFirst:
            copy.sort { $0.createdAt > $1.createdAt }
        }
        return copy.map(\.id)
    }

    private func scoreColor(_ score: Int) -> Color {
        if score >= 85 { return AppTheme.emerald }
        if score >= 60 { return AppTheme.amber }
        return AppTheme.danger
    }
}

private struct EntryReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    @Binding var dropTargetID: UUID?
    let canReorder: Bool
    let onMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        canReorder && draggingID != nil
    }

    func dropEntered(info: DropInfo) {
        guard canReorder else { return }
        if draggingID != targetID {
            dropTargetID = targetID
        }
    }

    func dropExited(info: DropInfo) {
        if dropTargetID == targetID {
            dropTargetID = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: canReorder ? .move : .forbidden)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggingID = nil
            dropTargetID = nil
        }
        guard canReorder, let fromID = draggingID, fromID != targetID else { return false }
        onMove(fromID, targetID)
        return true
    }
}

private struct EntryRowView: View {
    let entry: VaultEntry
    let isSelected: Bool
    let isDropTarget: Bool
    let canReorder: Bool
    let isPasswordCopied: Bool
    let isUsernameCopied: Bool
    let onSelect: () -> Void
    let onCopyPassword: () -> Void
    let onCopyUsername: () -> Void

    @State private var isHovering = false

    var body: some View {
        let accent = Color(hex: entry.effectiveColorHex)
        HStack(spacing: 10) {
            // Color code vertical indicator pill
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(accent.opacity(entry.colorHex != nil ? 1.0 : 0.4))
                .frame(width: 3.5, height: 32)

            if canReorder && isHovering {
                Image(systemName: "line.3.horizontal")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 10)
                    .help("Drag to rearrange")
            }

            EntryAvatarView(entry: entry, size: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(entry.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if entry.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(AppTheme.amber)
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                if !entry.username.isEmpty && (isHovering || isSelected || isUsernameCopied) {
                    Button(action: onCopyUsername) {
                        Image(systemName: isUsernameCopied ? "checkmark" : "person")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isUsernameCopied ? AppTheme.emerald : .secondary)
                            .frame(width: 26, height: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.primary.opacity(isUsernameCopied ? 0.12 : 0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Copy username")
                }

                Button(action: onCopyPassword) {
                    Image(systemName: isPasswordCopied ? "checkmark" : "key.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isPasswordCopied ? .white : AppTheme.emerald)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isPasswordCopied ? AppTheme.emerald : AppTheme.emerald.opacity(0.14))
                        )
                }
                .buttonStyle(.plain)
                .help("Copy password")
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    isSelected
                    ? accent.opacity(0.14)
                    : (isHovering ? Color.primary.opacity(0.05) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isDropTarget ? AppTheme.cyan : (isSelected ? accent.opacity(0.55) : Color.clear),
                    lineWidth: isDropTarget ? 2 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering in
            isHovering = hovering
        }
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .animation(.easeOut(duration: 0.15), value: isPasswordCopied)
        .animation(.easeOut(duration: 0.12), value: isDropTarget)
    }

    private var subtitle: String {
        if !entry.username.isEmpty { return entry.username }
        if let host = entry.displayHost { return host }
        return entry.category.rawValue
    }
}

private struct ClipboardToastView: View {
    let label: String
    let secondsRemaining: Int
    let totalSeconds: Int
    let onClearNow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.emerald)

                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                    if totalSeconds > 0 {
                        Text("Auto-clearing clipboard in \(secondsRemaining)s")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 10)

                if totalSeconds > 0 {
                    Button("Clear") {
                        onClearNow()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.danger)
                    .buttonStyle(.plain)
                }

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if totalSeconds > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(AppTheme.brandGradient)
                            .frame(width: geo.size.width * CGFloat(secondsRemaining) / CGFloat(max(1, totalSeconds)))
                            .animation(.linear(duration: 1.0), value: secondsRemaining)
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 320)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(AppTheme.emerald.opacity(0.35), lineWidth: 1)
        )
    }
}
