import SwiftUI
import PassSafeCore

struct EntryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: VaultStore
    let existing: VaultEntry?
    let defaultCategory: VaultCategory
    let onSave: (VaultEntry) -> Void

    @State private var title = ""
    @State private var username = ""
    @State private var password = ""
    @State private var url = ""
    @State private var category: VaultCategory = .logins
    @State private var colorHex: String?
    @State private var notes = ""
    @State private var isFavorite = false
    @State private var customFields: [CustomField] = []
    @State private var showPassword = true
    @State private var showGenerator = false

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: existing == nil ? "plus.circle.fill" : "pencil.circle.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.emerald)
                    Text(existing == nil ? "Add New Password" : "Edit Password")
                        .font(.title3.weight(.bold))
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            fieldLabel("Title *")
                            TextField("e.g. GitHub, Gmail, Chase Bank", text: $title)
                                .textFieldStyle(.plain)
                                .padding(10)
                                .background(inputBackground)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            fieldLabel("Category")
                            Picker("", selection: $category) {
                                ForEach(VaultCategory.allCases) { cat in
                                    Label(cat.rawValue, systemImage: cat.symbolName).tag(cat)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                            .padding(.vertical, 5)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            fieldLabel("Color Code")
                            Spacer()
                            if let hex = colorHex,
                               let name = EntryColorOption.palette.first(where: { $0.hex.caseInsensitiveCompare(hex) == .orderedSame })?.name {
                                Text(name)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color(hex: hex))
                            } else {
                                Text("Category default")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        ColorSwatchPicker(selectedHex: $colorHex, fallbackCategory: category)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel("Username or Email")
                        TextField("name@example.com", text: $username)
                            .textFieldStyle(.plain)
                            .padding(10)
                            .background(inputBackground)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            fieldLabel("Password *")
                            Spacer()
                            Button {
                                password = PasswordGenerator.generate()
                                showPassword = true
                            } label: {
                                Label("Quick Generate", systemImage: "sparkles")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.emerald)
                            }
                            .buttonStyle(.plain)

                            Button {
                                showGenerator = true
                            } label: {
                                Label("Customize…", systemImage: "slider.horizontal.3")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                        }

                        HStack(spacing: 8) {
                            Group {
                                if showPassword {
                                    TextField("Enter or generate a strong password", text: $password)
                                        .font(.system(.body, design: .monospaced))
                                } else {
                                    SecureField("Enter or generate a strong password", text: $password)
                                        .font(.system(.body, design: .monospaced))
                                }
                            }
                            .textFieldStyle(.plain)

                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(inputBackground)

                        PasswordStrengthBar(password: password)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel("Website URL")
                        TextField("https://example.com", text: $url)
                            .textFieldStyle(.plain)
                            .padding(10)
                            .background(inputBackground)
                    }

                    Toggle(isOn: $isFavorite) {
                        Label("Pin to Favorites", systemImage: isFavorite ? "star.fill" : "star")
                            .foregroundStyle(isFavorite ? AppTheme.amber : .primary)
                    }
                    .toggleStyle(.switch)
                    .tint(AppTheme.amber)

                    // Custom Fields
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            fieldLabel("Custom Fields")
                            Spacer()
                            Button {
                                customFields.append(CustomField(label: "", value: "", isSecret: false))
                            } label: {
                                Label("Add Field", systemImage: "plus.circle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.emerald)
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach($customFields) { $field in
                            HStack(spacing: 8) {
                                TextField("Label", text: $field.label)
                                    .textFieldStyle(.plain)
                                    .padding(8)
                                    .frame(width: 130)
                                    .background(inputBackground)

                                Group {
                                    if field.isSecret {
                                        SecureField("Value", text: $field.value)
                                    } else {
                                        TextField("Value", text: $field.value)
                                    }
                                }
                                .textFieldStyle(.plain)
                                .padding(8)
                                .background(inputBackground)

                                Button {
                                    field.isSecret.toggle()
                                } label: {
                                    Image(systemName: field.isSecret ? "lock.fill" : "lock.open")
                                        .foregroundStyle(field.isSecret ? AppTheme.emerald : .secondary)
                                        .frame(width: 28, height: 28)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                                }
                                .buttonStyle(.plain)
                                .help("Mark field as secret")

                                Button {
                                    customFields.removeAll { $0.id == field.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(AppTheme.danger)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel("Notes")
                        TextEditor(text: $notes)
                            .font(.subheadline)
                            .frame(minHeight: 84)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(inputBackground)
                    }
                }
                .padding(22)
            }

            Divider()

            HStack {
                Text("Encrypted immediately with AES-256-GCM")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                Button(existing == nil ? "Save Password" : "Save Changes") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.emerald)
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 540, height: 610)
        .onAppear {
            if let existing {
                title = existing.title
                username = existing.username
                password = existing.password
                url = existing.url
                category = existing.category
                colorHex = existing.colorHex
                notes = existing.notes
                isFavorite = existing.isFavorite
                customFields = existing.customFields
                showPassword = false
            } else {
                category = defaultCategory
                showPassword = true
            }
        }
        .sheet(isPresented: $showGenerator) {
            PasswordGeneratorSheet(mode: .picker) { generated in
                password = generated
                showPassword = true
            }
            .environmentObject(store)
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private var inputBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.primary.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )
    }

    private func save() {
        let cleanedFields = customFields.filter {
            !$0.label.trimmingCharacters(in: .whitespaces).isEmpty || !$0.value.isEmpty
        }
        let entry = VaultEntry(
            id: existing?.id ?? UUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            url: url.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            notes: notes,
            isFavorite: isFavorite,
            customFields: cleanedFields,
            colorHex: colorHex,
            sortOrder: existing?.sortOrder,
            createdAt: existing?.createdAt ?? Date(),
            updatedAt: Date(),
            passwordChangedAt: existing?.passwordChangedAt ?? Date()
        )
        onSave(entry)
        dismiss()
    }
}
