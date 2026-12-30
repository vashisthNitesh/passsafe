import SwiftUI
import PassSafeCore

enum AppTheme {
    static let emerald = Color(hex: "#10B981")
    static let emeraldDark = Color(hex: "#059669")
    static let cyan = Color(hex: "#06B6D4")
    static let amber = Color(hex: "#F59E0B")
    static let danger = Color(hex: "#EF4444")
    static let violet = Color(hex: "#8B5CF6")

    static let brandGradient = LinearGradient(
        colors: [emerald, cyan],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let shieldGradient = LinearGradient(
        colors: [Color(hex: "#34D399"), Color(hex: "#059669"), Color(hex: "#0891B2")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: Double
        switch cleaned.count {
        case 6:
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        default:
            r = 0.06
            g = 0.72
            b = 0.50
        }
        self.init(red: r, green: g, blue: b)
    }
}

struct ShieldLogoView: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(AppTheme.shieldGradient)
                .frame(width: size, height: size)
                .shadow(color: AppTheme.emerald.opacity(0.38), radius: size * 0.28, y: size * 0.08)

            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: max(1, size * 0.02))
                .frame(width: size, height: size)

            Image(systemName: "lock.shield.fill")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
        }
    }
}

struct PasswordStrengthBar: View {
    let password: String
    var showEntropy: Bool = true

    private var strength: PasswordStrength {
        PasswordGenerator.assessStrength(of: password)
    }

    private var entropy: Double {
        PasswordGenerator.estimateEntropyBits(for: password)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(Color(hex: strength.colorHex))
                        .frame(width: password.isEmpty ? 0 : max(8, geo.size.width * strength.normalizedScore))
                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: strength)
                }
            }
            .frame(height: 6)

            if !password.isEmpty {
                HStack {
                    Text(strength.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(hex: strength.colorHex))
                    Spacer()
                    if showEntropy {
                        Text("\(Int(entropy.rounded())) bits entropy")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct ColoredPasswordText: View {
    let password: String
    var fontSize: CGFloat = 15

    var body: some View {
        Text(attributedPassword)
            .font(.system(size: fontSize, weight: .medium, design: .monospaced))
            .textSelection(.enabled)
    }

    private var attributedPassword: AttributedString {
        var result = AttributedString()
        for ch in password {
            var part = AttributedString(String(ch))
            if ch.isNumber {
                part.foregroundColor = AppTheme.cyan
            } else if !ch.isLetter {
                part.foregroundColor = AppTheme.emerald
            } else {
                part.foregroundColor = .primary
            }
            result.append(part)
        }
        return result
    }
}

struct EntryAvatarView: View {
    let entry: VaultEntry
    var size: CGFloat = 36

    var body: some View {
        let color = Color(hex: entry.effectiveColorHex)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(color.opacity(0.18))
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(color.opacity(0.45), lineWidth: 1.2)
            Text(entry.initials)
                .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

struct ColorSwatchPicker: View {
    @Binding var selectedHex: String?
    let fallbackCategory: VaultCategory

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Default (category color) option
                Button {
                    selectedHex = nil
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color(hex: fallbackCategory.accentHex).opacity(0.25))
                            .frame(width: 26, height: 26)
                        Circle()
                            .strokeBorder(
                                selectedHex == nil ? Color.primary : Color.primary.opacity(0.18),
                                lineWidth: selectedHex == nil ? 2 : 1
                            )
                            .frame(width: 26, height: 26)
                        Image(systemName: selectedHex == nil ? "checkmark" : "slash.circle")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(selectedHex == nil ? Color(hex: fallbackCategory.accentHex) : .secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("Use category default color")

                ForEach(EntryColorOption.palette) { option in
                    let isSelected = selectedHex?.caseInsensitiveCompare(option.hex) == .orderedSame
                    Button {
                        selectedHex = option.hex
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(hex: option.hex))
                                .frame(width: 26, height: 26)
                                .shadow(color: isSelected ? Color(hex: option.hex).opacity(0.5) : .clear, radius: 4, y: 1)
                            if isSelected {
                                Circle()
                                    .strokeBorder(.white, lineWidth: 2)
                                    .frame(width: 26, height: 26)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .heavy))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .help(option.name)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

struct SecurityPill: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.emerald)
            Text(text)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.05))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        )
    }
}

extension View {
    func cardSurface(cornerRadius: CGFloat = 14) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.regularMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}
