import Foundation

public struct SecurityAuditReport: Equatable, Sendable {
    public let totalCount: Int
    public let weakEntries: [VaultEntry]
    public let reusedEntries: [VaultEntry]
    public let oldEntries: [VaultEntry]
    public let healthScore: Int // 0...100

    public var issueCount: Int {
        Set(weakEntries.map(\.id) + reusedEntries.map(\.id) + oldEntries.map(\.id)).count
    }

    public var strongCount: Int {
        max(0, totalCount - weakEntries.count)
    }

    public static let empty = SecurityAuditReport(
        totalCount: 0,
        weakEntries: [],
        reusedEntries: [],
        oldEntries: [],
        healthScore: 100
    )
}

public enum SecurityAudit {
    public static func analyze(entries: [VaultEntry], now: Date = Date()) -> SecurityAuditReport {
        guard !entries.isEmpty else { return .empty }

        let oneYearAgo = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? now.addingTimeInterval(-31_536_000)

        var weak: [VaultEntry] = []
        var old: [VaultEntry] = []
        var hashBuckets: [String: [VaultEntry]] = [:]

        for entry in entries {
            let strength = PasswordGenerator.assessStrength(of: entry.password)
            if strength <= .weak {
                weak.append(entry)
            }
            if entry.passwordChangedAt < oneYearAgo {
                old.append(entry)
            }
            if !entry.password.isEmpty {
                let hash = VaultCrypto.sha256Hex(entry.password)
                hashBuckets[hash, default: []].append(entry)
            }
        }

        let reusedIDs = Set(
            hashBuckets.values
                .filter { $0.count > 1 }
                .flatMap { $0.map(\.id) }
        )
        let reused = entries.filter { reusedIDs.contains($0.id) }

        let total = Double(entries.count)
        let weakPenalty = (Double(weak.count) / total) * 55.0
        let reusedPenalty = (Double(reused.count) / total) * 35.0
        let oldPenalty = (Double(old.count) / total) * 10.0
        let score = max(0, min(100, Int((100.0 - weakPenalty - reusedPenalty - oldPenalty).rounded())))

        return SecurityAuditReport(
            totalCount: entries.count,
            weakEntries: weak,
            reusedEntries: reused,
            oldEntries: old,
            healthScore: score
        )
    }
}
