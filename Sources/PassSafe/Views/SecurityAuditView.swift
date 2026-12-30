import SwiftUI
import PassSafeCore

struct SecurityAuditSummaryColumn: View {
    let report: SecurityAuditReport
    let onSelectEntry: (VaultEntry) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Security Audit")
                    .font(.title3.weight(.bold))
                    .padding(.horizontal, 4)

                auditFilterCard(
                    title: "Weak Passwords",
                    subtitle: "Short or easy to guess",
                    count: report.weakEntries.count,
                    color: AppTheme.danger,
                    icon: "exclamationmark.triangle.fill",
                    entries: report.weakEntries
                )

                auditFilterCard(
                    title: "Reused Passwords",
                    subtitle: "Same password on multiple sites",
                    count: report.reusedEntries.count,
                    color: AppTheme.amber,
                    icon: "arrow.triangle.2.circlepath",
                    entries: report.reusedEntries
                )

                auditFilterCard(
                    title: "Older than 1 Year",
                    subtitle: "Consider rotating periodically",
                    count: report.oldEntries.count,
                    color: AppTheme.violet,
                    icon: "clock.badge.exclamationmark.fill",
                    entries: report.oldEntries
                )
            }
            .padding(14)
        }
    }

    private func auditFilterCard(
        title: String,
        subtitle: String,
        count: Int,
        color: Color,
        icon: String,
        entries: [VaultEntry]
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(count == 0 ? AppTheme.emerald : color)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(count)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(count == 0 ? AppTheme.emerald : color)
            }

            if !entries.isEmpty {
                Divider()
                ForEach(entries.prefix(6)) { entry in
                    Button {
                        onSelectEntry(entry)
                    } label: {
                        HStack(spacing: 8) {
                            EntryAvatarView(entry: entry, size: 24)
                            Text(entry.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 12)
    }
}

struct SecurityAuditView: View {
    let report: SecurityAuditReport
    let onFixEntry: (VaultEntry) -> Void
    let onCopyPassword: (VaultEntry) -> Void

    private var scoreColor: Color {
        if report.healthScore >= 85 { return AppTheme.emerald }
        if report.healthScore >= 60 { return AppTheme.amber }
        return AppTheme.danger
    }

    private var scoreLabel: String {
        if report.totalCount == 0 { return "Add passwords to inspect vault health" }
        if report.healthScore >= 90 { return "Excellent security hygiene!" }
        if report.healthScore >= 75 { return "Good — a few items can be strengthened" }
        if report.healthScore >= 50 { return "Fair — update weak or reused passwords" }
        return "Needs attention — fix flagged items below"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Health Score Header Card
                HStack(spacing: 24) {
                    ZStack {
                        Circle()
                            .stroke(Color.primary.opacity(0.08), lineWidth: 12)
                        Circle()
                            .trim(from: 0, to: CGFloat(report.healthScore) / 100.0)
                            .stroke(scoreColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.spring(response: 0.6, dampingFraction: 0.8), value: report.healthScore)

                        VStack(spacing: 0) {
                            Text("\(report.healthScore)")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(scoreColor)
                            Text("SCORE")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 112, height: 112)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Vault Security Health")
                            .font(.title2.weight(.bold))
                        Text(scoreLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 16) {
                            statBadge(label: "Total", value: "\(report.totalCount)", color: .primary)
                            statBadge(label: "Weak", value: "\(report.weakEntries.count)", color: report.weakEntries.isEmpty ? AppTheme.emerald : AppTheme.danger)
                            statBadge(label: "Reused", value: "\(report.reusedEntries.count)", color: report.reusedEntries.isEmpty ? AppTheme.emerald : AppTheme.amber)
                            statBadge(label: "Old", value: "\(report.oldEntries.count)", color: report.oldEntries.isEmpty ? AppTheme.emerald : AppTheme.violet)
                        }
                        .padding(.top, 4)
                    }

                    Spacer()
                }
                .padding(24)
                .cardSurface(cornerRadius: 16)

                if report.issueCount == 0 && report.totalCount > 0 {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(AppTheme.emerald)
                        Text("All Passwords Look Strong & Unique")
                            .font(.headline)
                        Text("No weak, reused, or outdated passwords were detected in your vault.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(36)
                    .cardSurface(cornerRadius: 16)
                }

                if !report.weakEntries.isEmpty {
                    issueSection(
                        title: "Weak Passwords",
                        icon: "exclamationmark.triangle.fill",
                        color: AppTheme.danger,
                        entries: report.weakEntries
                    )
                }

                if !report.reusedEntries.isEmpty {
                    issueSection(
                        title: "Reused Passwords",
                        icon: "arrow.triangle.2.circlepath",
                        color: AppTheme.amber,
                        entries: report.reusedEntries
                    )
                }

                if !report.oldEntries.isEmpty {
                    issueSection(
                        title: "Passwords Older Than 1 Year",
                        icon: "clock.badge.exclamationmark.fill",
                        color: AppTheme.violet,
                        entries: report.oldEntries
                    )
                }
            }
            .padding(28)
            .frame(maxWidth: 740, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statBadge(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func issueSection(title: String, icon: String, color: Color, entries: [VaultEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Text(title)
                    .font(.headline)
                Spacer()
                Text("\(entries.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(color.opacity(0.14)))
            }

            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                    if idx > 0 { Divider().padding(.leading, 56) }
                    HStack(spacing: 12) {
                        EntryAvatarView(entry: entry, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                                .font(.subheadline.weight(.semibold))
                            Text(entry.username.isEmpty ? entry.category.rawValue : entry.username)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            onCopyPassword(entry)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                                .frame(width: 28, height: 28)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("Copy password")

                        Button {
                            onFixEntry(entry)
                        } label: {
                            Text("Update")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7).fill(color))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                }
            }
            .cardSurface(cornerRadius: 13)
        }
    }
}
