import SwiftUI
import PassSafeCore

struct PasswordGeneratorSheet: View {
    enum Mode {
        case standalone
        case picker
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: VaultStore
    let mode: Mode
    let onUsePassword: ((String) -> Void)?

    @State private var options = PasswordGeneratorOptions()
    @State private var generated = ""
    @State private var copied = false

    private let separators = ["-", ".", "_", " "]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                        .font(.title2)
                        .foregroundStyle(AppTheme.emerald)
                    Text("Password Generator")
                        .font(.title3.weight(.bold))
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(20)

            Divider()

            VStack(spacing: 20) {
                // Generated Output Display
                VStack(spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        ColoredPasswordText(password: generated, fontSize: 19)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Button {
                            regenerate()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.headline)
                                .foregroundStyle(AppTheme.emerald)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(AppTheme.emerald.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Generate a new password")
                    }

                    PasswordStrengthBar(password: generated)
                }
                .padding(18)
                .cardSurface(cornerRadius: 14)

                Picker("Type", selection: $options.mode) {
                    ForEach(GeneratorMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: options.mode) { _, _ in regenerate() }

                VStack(alignment: .leading, spacing: 14) {
                    if options.mode == .random {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Length")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(options.length) characters")
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(AppTheme.emerald)
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(options.length) },
                                    set: { options.length = Int($0.rounded()) }
                                ),
                                in: 8...64,
                                step: 1
                            )
                            .tint(AppTheme.emerald)
                        }

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            Toggle("Uppercase (A–Z)", isOn: $options.includeUppercase)
                            Toggle("Lowercase (a–z)", isOn: $options.includeLowercase)
                            Toggle("Numbers (0–9)", isOn: $options.includeNumbers)
                            Toggle("Symbols (!@#$…)", isOn: $options.includeSymbols)
                        }
                        .toggleStyle(.checkbox)

                        Toggle("Exclude ambiguous characters (0, O, 1, l, I)", isOn: $options.excludeAmbiguous)
                            .toggleStyle(.switch)
                            .tint(AppTheme.emerald)
                            .font(.subheadline)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Word Count")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(options.wordCount) words")
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(AppTheme.emerald)
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(options.wordCount) },
                                    set: { options.wordCount = Int($0.rounded()) }
                                ),
                                in: 3...10,
                                step: 1
                            )
                            .tint(AppTheme.emerald)
                        }

                        HStack {
                            Text("Separator")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Picker("", selection: $options.separator) {
                                Text("Hyphen (-)").tag("-")
                                Text("Dot (.)").tag(".")
                                Text("Underscore (_)").tag("_")
                                Text("Space").tag(" ")
                            }
                            .labelsHidden()
                            .frame(width: 150)
                        }

                        Toggle("Capitalize each word", isOn: $options.capitalizeWords)
                            .toggleStyle(.switch)
                            .tint(AppTheme.emerald)
                        Toggle("Append random number", isOn: $options.appendNumber)
                            .toggleStyle(.switch)
                            .tint(AppTheme.emerald)
                    }
                }
                .onChange(of: options) { _, _ in regenerate() }
                .padding(18)
                .cardSurface(cornerRadius: 14)

                Spacer(minLength: 0)

                HStack(spacing: 12) {
                    Button {
                        copyGenerated()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc.fill")
                            Text(copied ? "Copied to Clipboard" : "Copy Password")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .foregroundStyle(mode == .picker ? Color.primary : .white)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(mode == .picker ? AnyShapeStyle(Color.primary.opacity(0.08)) : AnyShapeStyle(AppTheme.brandGradient))
                        )
                    }
                    .buttonStyle(.plain)

                    if mode == .picker, let onUsePassword {
                        Button {
                            onUsePassword(generated)
                            dismiss()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.shield.fill")
                                Text("Use Password")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .foregroundStyle(.white)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(AppTheme.brandGradient)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(22)
        }
        .frame(width: 470, height: 500)
        .onAppear { regenerate() }
    }

    private func regenerate() {
        generated = PasswordGenerator.generate(options: options)
        copied = false
    }

    private func copyGenerated() {
        store.clipboard.copy(
            generated,
            label: "Generated password copied",
            token: "gen",
            isSecret: true,
            clearAfter: store.clipboardClearInterval
        )
        copied = true
    }
}
