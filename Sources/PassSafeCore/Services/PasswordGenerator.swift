import Foundation
import Security

public enum PasswordStrength: Int, Comparable, Sendable {
    case veryWeak = 0
    case weak = 1
    case fair = 2
    case strong = 3
    case fortress = 4

    public static func < (lhs: PasswordStrength, rhs: PasswordStrength) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .veryWeak: return "Very Weak"
        case .weak: return "Weak"
        case .fair: return "Fair"
        case .strong: return "Strong"
        case .fortress: return "Excellent"
        }
    }

    public var normalizedScore: Double {
        switch self {
        case .veryWeak: return 0.15
        case .weak: return 0.35
        case .fair: return 0.58
        case .strong: return 0.82
        case .fortress: return 1.0
        }
    }

    public var colorHex: String {
        switch self {
        case .veryWeak: return "#EF4444"
        case .weak: return "#F97316"
        case .fair: return "#F59E0B"
        case .strong: return "#10B981"
        case .fortress: return "#06B6D4"
        }
    }
}

public enum GeneratorMode: String, CaseIterable, Identifiable, Sendable {
    case random = "Random"
    case passphrase = "Passphrase"

    public var id: String { rawValue }
}

public struct PasswordGeneratorOptions: Equatable, Sendable {
    public var mode: GeneratorMode = .random
    public var length: Int = 20
    public var includeUppercase: Bool = true
    public var includeLowercase: Bool = true
    public var includeNumbers: Bool = true
    public var includeSymbols: Bool = true
    public var excludeAmbiguous: Bool = true

    public var wordCount: Int = 5
    public var separator: String = "-"
    public var capitalizeWords: Bool = true
    public var appendNumber: Bool = true

    public init() {}
}

public enum PasswordGenerator {
    private static let uppercase = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    private static let lowercase = Array("abcdefghijklmnopqrstuvwxyz")
    private static let digits = Array("0123456789")
    private static let symbols = Array("!@#$%^&*()-_=+[]{};:,.?")
    private static let ambiguous: Set<Character> = ["0", "O", "o", "1", "l", "I", "|"]

    // Curated, memorable, unambiguous English word list for passphrases
    private static let words: [String] = [
        "amber", "anchor", "apple", "apron", "atlas", "autumn", "badge", "bamboo",
        "banner", "beacon", "berry", "birch", "blade", "bloom", "breeze", "bridge",
        "bronze", "brook", "cabin", "cactus", "canyon", "carbon", "castle", "cedar",
        "chalk", "charm", "cipher", "citadel", "cloud", "clover", "cobalt", "comet",
        "compass", "copper", "coral", "cosmic", "crane", "creek", "crest", "crimson",
        "crown", "crystal", "daisy", "dawn", "delta", "desert", "diamond", "dolphin",
        "drift", "eagle", "echo", "ember", "emerald", "falcon", "feather", "fern",
        "field", "flame", "flint", "flora", "forest", "forge", "fossil", "frost",
        "galaxy", "garden", "garnet", "glacier", "globe", "grain", "granite", "grove",
        "harbor", "harvest", "haven", "hazel", "hearth", "helmet", "horizon", "island",
        "ivory", "jacket", "jade", "jasmine", "jasper", "journey", "jungle", "kayak",
        "kettle", "knight", "lagoon", "lantern", "larch", "laurel", "lemon", "lilac",
        "linen", "lotus", "lunar", "magnet", "maple", "marble", "meadow", "melon",
        "meteor", "mint", "mirror", "mist", "monarch", "mosaic", "moss", "nebula",
        "nectar", "nickel", "night", "north", "nutmeg", "oasis", "ocean", "olive",
        "onyx", "opal", "orbit", "orchid", "origin", "otter", "oxygen", "paddle",
        "palace", "paper", "pearl", "pebble", "pepper", "petal", "pine", "planet",
        "plasma", "plaza", "plum", "pocket", "pollen", "poplar", "prism", "pulse",
        "quartz", "quest", "quill", "radar", "radius", "raven", "reef", "ridge",
        "ripple", "river", "robin", "rocket", "rowan", "ruby", "saddle", "saffron",
        "sage", "sailor", "salmon", "sand", "sapphire", "saturn", "scarf", "shadow",
        "shell", "shield", "sierra", "signal", "silver", "slate", "solar", "sonnet",
        "spark", "spice", "spiral", "spruce", "star", "steam", "stone", "storm",
        "stream", "summit", "sunset", "swift", "temple", "thistle", "thrush", "thunder",
        "timber", "topaz", "torch", "trail", "tulip", "tundra", "tunnel", "umber",
        "valley", "velvet", "vertex", "vessel", "violet", "voyage", "walnut", "wave",
        "willow", "window", "winter", "wizard", "wonder", "zephyr", "zenith", "zircon"
    ]

    /// Returns a cryptographically secure random integer in `0..<upperBound` with zero modulo bias.
    public static func secureRandomInt(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        let bound = UInt32(upperBound)
        let limit = UInt32.max - (UInt32.max % bound)
        var value: UInt32 = 0
        repeat {
            let status = SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt32>.size, &value)
            precondition(status == errSecSuccess, "CSPRNG failure")
        } while value >= limit
        return Int(value % bound)
    }

    public static func generate(options: PasswordGeneratorOptions = PasswordGeneratorOptions()) -> String {
        switch options.mode {
        case .random:
            return generateRandom(options: options)
        case .passphrase:
            return generatePassphrase(options: options)
        }
    }

    private static func generateRandom(options: PasswordGeneratorOptions) -> String {
        let filter: ([Character]) -> [Character] = { chars in
            options.excludeAmbiguous ? chars.filter { !ambiguous.contains($0) } : chars
        }

        var groups: [[Character]] = []
        if options.includeUppercase { groups.append(filter(uppercase)) }
        if options.includeLowercase { groups.append(filter(lowercase)) }
        if options.includeNumbers { groups.append(filter(digits)) }
        if options.includeSymbols { groups.append(filter(symbols)) }

        if groups.isEmpty {
            groups = [filter(lowercase), filter(uppercase), filter(digits)]
        }

        let pool = groups.flatMap { $0 }
        let targetLength = max(8, min(64, options.length))
        var chars: [Character] = []
        chars.reserveCapacity(targetLength)

        // Guarantee at least one character from each enabled group
        for group in groups where chars.count < targetLength {
            chars.append(group[secureRandomInt(upperBound: group.count)])
        }

        while chars.count < targetLength {
            chars.append(pool[secureRandomInt(upperBound: pool.count)])
        }

        // Fisher-Yates shuffle using CSPRNG
        for i in stride(from: chars.count - 1, through: 1, by: -1) {
            let j = secureRandomInt(upperBound: i + 1)
            if i != j {
                chars.swapAt(i, j)
            }
        }
        return String(chars)
    }

    private static func generatePassphrase(options: PasswordGeneratorOptions) -> String {
        let count = max(3, min(10, options.wordCount))
        var selected: [String] = []
        selected.reserveCapacity(count)
        for _ in 0..<count {
            var word = words[secureRandomInt(upperBound: words.count)]
            if options.capitalizeWords {
                word = word.prefix(1).uppercased() + word.dropFirst()
            }
            selected.append(word)
        }
        var phrase = selected.joined(separator: options.separator)
        if options.appendNumber {
            let number = secureRandomInt(upperBound: 90) + 10
            phrase += options.separator + String(number)
        }
        return phrase
    }

    /// Estimates entropy in bits for display and strength assessment.
    public static func estimateEntropyBits(for password: String) -> Double {
        guard !password.isEmpty else { return 0 }

        var hasLower = false
        var hasUpper = false
        var hasDigit = false
        var hasSymbol = false

        for ch in password {
            if ch.isLowercase { hasLower = true }
            else if ch.isUppercase { hasUpper = true }
            else if ch.isNumber { hasDigit = true }
            else { hasSymbol = true }
        }

        var charsetSize = 0
        if hasLower { charsetSize += 26 }
        if hasUpper { charsetSize += 26 }
        if hasDigit { charsetSize += 10 }
        if hasSymbol { charsetSize += 32 }

        let base = Double(password.count) * log2(Double(max(charsetSize, 1)))

        // Mild penalty for very low character uniqueness (e.g. "aaaaaaaa")
        let uniqueRatio = Double(Set(password).count) / Double(password.count)
        let uniquenessFactor = password.count >= 12 ? max(0.55, uniqueRatio * 1.15) : max(0.45, uniqueRatio)
        return min(256, base * min(1.0, uniquenessFactor))
    }

    public static func assessStrength(of password: String) -> PasswordStrength {
        guard !password.isEmpty else { return .veryWeak }

        // Check for trivial common patterns
        let lowered = password.lowercased()
        let commonBad = ["password", "123456", "qwerty", "letmein", "admin", "welcome", "passcode"]
        let isCommon = commonBad.contains { lowered.contains($0) } && password.count < 14

        if isCommon || password.count < 8 {
            return password.count < 6 ? .veryWeak : .weak
        }

        let bits = estimateEntropyBits(for: password)
        switch bits {
        case ..<36: return .veryWeak
        case ..<50: return .weak
        case ..<68: return .fair
        case ..<95: return .strong
        default: return .fortress
        }
    }
}
