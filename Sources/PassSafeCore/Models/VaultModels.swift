import Foundation

public enum VaultCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case logins = "Logins"
    case finance = "Finance"
    case work = "Work"
    case personal = "Personal"
    case developer = "Developer"
    case wifi = "Wi-Fi"
    case other = "Other"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .logins: return "globe"
        case .finance: return "creditcard.fill"
        case .work: return "briefcase.fill"
        case .personal: return "person.fill"
        case .developer: return "terminal.fill"
        case .wifi: return "wifi"
        case .other: return "key.fill"
        }
    }

    public var accentHex: String {
        switch self {
        case .logins: return "#10B981"
        case .finance: return "#F59E0B"
        case .work: return "#3B82F6"
        case .personal: return "#EC4899"
        case .developer: return "#8B5CF6"
        case .wifi: return "#06B6D4"
        case .other: return "#64748B"
        }
    }
}

public struct CustomField: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var label: String
    public var value: String
    public var isSecret: Bool

    public init(id: UUID = UUID(), label: String = "", value: String = "", isSecret: Bool = false) {
        self.id = id
        self.label = label
        self.value = value
        self.isSecret = isSecret
    }
}

public struct EntryColorOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let hex: String

    public init(name: String, hex: String) {
        self.id = hex
        self.name = name
        self.hex = hex
    }

    public static let palette: [EntryColorOption] = [
        EntryColorOption(name: "Emerald", hex: "#10B981"),
        EntryColorOption(name: "Cyan", hex: "#06B6D4"),
        EntryColorOption(name: "Blue", hex: "#3B82F6"),
        EntryColorOption(name: "Indigo", hex: "#6366F1"),
        EntryColorOption(name: "Violet", hex: "#8B5CF6"),
        EntryColorOption(name: "Pink", hex: "#EC4899"),
        EntryColorOption(name: "Rose", hex: "#F43F5E"),
        EntryColorOption(name: "Orange", hex: "#F97316"),
        EntryColorOption(name: "Amber", hex: "#F59E0B"),
        EntryColorOption(name: "Lime", hex: "#84CC16"),
        EntryColorOption(name: "Slate", hex: "#64748B")
    ]
}

public struct VaultEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var username: String
    public var password: String
    public var url: String
    public var category: VaultCategory
    public var notes: String
    public var isFavorite: Bool
    public var customFields: [CustomField]
    public var colorHex: String?
    public var sortOrder: Int?
    public var createdAt: Date
    public var updatedAt: Date
    public var passwordChangedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        username: String = "",
        password: String,
        url: String = "",
        category: VaultCategory = .logins,
        notes: String = "",
        isFavorite: Bool = false,
        customFields: [CustomField] = [],
        colorHex: String? = nil,
        sortOrder: Int? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        passwordChangedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.username = username
        self.password = password
        self.url = url
        self.category = category
        self.notes = notes
        self.isFavorite = isFavorite
        self.customFields = customFields
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.passwordChangedAt = passwordChangedAt
    }

    /// Returns the user-assigned color code if set, otherwise falls back to the category color.
    public var effectiveColorHex: String {
        if let colorHex, !colorHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return colorHex
        }
        return category.accentHex
    }

    /// Returns the friendly label for the assigned color code, if it matches the palette.
    public var colorTagName: String? {
        guard let colorHex else { return nil }
        return EntryColorOption.palette.first { $0.hex.caseInsensitiveCompare(colorHex) == .orderedSame }?.name
    }

    public var displayHost: String? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let parsed = URL(string: normalized), let host = parsed.host, !host.isEmpty else {
            return trimmed
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public var normalizedURL: URL? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let parsed = URL(string: normalized),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return parsed
    }

    public var initials: String {
        let words = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
            .prefix(2)
        if words.isEmpty { return "?" }
        return words.compactMap { $0.first.map { String($0).uppercased() } }.joined()
    }
}

public struct VaultPayload: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var entries: [VaultEntry]
    public var updatedAt: Date

    public init(schemaVersion: Int = 1, entries: [VaultEntry] = [], updatedAt: Date = Date()) {
        self.schemaVersion = schemaVersion
        self.entries = entries
        self.updatedAt = updatedAt
    }
}

public enum SidebarFilter: Hashable, Identifiable, Sendable {
    case all
    case favorites
    case category(VaultCategory)
    case securityAudit

    public var id: String {
        switch self {
        case .all: return "all"
        case .favorites: return "favorites"
        case .category(let cat): return "cat-\(cat.rawValue)"
        case .securityAudit: return "audit"
        }
    }

    public var title: String {
        switch self {
        case .all: return "All Passwords"
        case .favorites: return "Favorites"
        case .category(let cat): return cat.rawValue
        case .securityAudit: return "Security Audit"
        }
    }

    public var symbolName: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .favorites: return "star.fill"
        case .category(let cat): return cat.symbolName
        case .securityAudit: return "checkmark.shield.fill"
        }
    }
}

public enum SortOption: String, CaseIterable, Identifiable, Sendable {
    case recentlyUpdated = "Recently Updated"
    case custom = "Custom Order"
    case titleAZ = "Name (A–Z)"
    case titleZA = "Name (Z–A)"
    case newestFirst = "Newest First"

    public var id: String { rawValue }
}

public enum AutoLockInterval: Int, CaseIterable, Identifiable, Codable, Sendable {
    case thirtySeconds = 30
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300
    case fifteenMinutes = 900

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .thirtySeconds: return "30 seconds"
        case .oneMinute: return "1 minute"
        case .twoMinutes: return "2 minutes"
        case .fiveMinutes: return "5 minutes"
        case .fifteenMinutes: return "15 minutes"
        }
    }
}

public enum ClipboardClearInterval: Int, CaseIterable, Identifiable, Codable, Sendable {
    case fifteenSeconds = 15
    case thirtySeconds = 30
    case sixtySeconds = 60
    case disabled = 0

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .fifteenSeconds: return "15 seconds"
        case .thirtySeconds: return "30 seconds"
        case .sixtySeconds: return "60 seconds"
        case .disabled: return "Never (Not Recommended)"
        }
    }
}
