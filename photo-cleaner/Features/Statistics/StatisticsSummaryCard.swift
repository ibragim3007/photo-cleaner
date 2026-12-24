import SwiftUI

/// The statistics at a glance, for the top of Settings: the figures and the way to the next
/// achievement. Quiet on purpose — the loud blue card waits on the screen it opens.
struct StatisticsSummaryCard: View {
    let stats: CleanupStats

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            HStack(spacing: DS.Spacing.s) {
                DSIconBadge(systemName: "chart.bar.fill", tint: DS.Swatch.keep.ink)
                Text("Statistics")
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                Spacer(minLength: DS.Spacing.xs)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }

            // Before the first cleanup there's only the goal: a row of zeros is no reward.
            if stats.freed > 0 { figures }

            AchievementGoal(freed: stats.freed)
                .padding(DS.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).fill(DS.Palette.surfaceMuted))
        }
        .padding(DS.Spacing.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var figures: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            figure(DS.Format.bytes(stats.freed), title: "Space freed")
            if stats.deletedFiles > 0 {
                figure(stats.deletedFiles.formatted(.number.locale(DS.Format.locale)), title: "Files deleted")
            }
            figure(
                String(localized: "\(Achievement.unlocked(at: stats.freed).count) of \(Achievement.allCases.count)"),
                title: "Achievements"
            )
        }
    }

    private func figure(_ value: String, title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .dsFont(DS.Typography.cardTitle)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
            Text(title)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The closest achievement still ahead, with a bar and what's left. Takes the text color from outside.
struct AchievementGoal: View {
    let freed: Int64
    /// What the bar shows while the figure is still counting up; `freed` by default.
    var shown: Double?
    var fill: Color = DS.Palette.accent
    var track: Color = DS.Palette.stroke

    var body: some View {
        if let next = Achievement.next(after: freed) {
            HStack(spacing: DS.Spacing.s) {
                AchievementBadge(achievement: next, isUnlocked: true, size: 52)
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            title(next)
                            Spacer(minLength: DS.Spacing.xs)
                            left(next)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            title(next)
                            left(next)
                        }
                    }
                    AchievementBar(progress: (shown ?? Double(freed)) / Double(next.bytes), fill: fill, track: track)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("All achievements earned. You're a legend!")
                .dsFont(DS.Typography.headline)
                .multilineTextAlignment(.leading)
        }
    }

    private func title(_ next: Achievement) -> some View {
        Text(next.title)
            .dsFont(DS.Typography.callout)
            .fontWeight(.semibold)
            .lineLimit(1)
    }

    private func left(_ next: Achievement) -> some View {
        Text("\(DS.Format.bytes(next.bytes - freed)) to go")
            .dsFont(DS.Typography.caption)
            .monospacedDigit()
            .lineLimit(1)
    }
}

#Preview("Summary") {
    VStack(spacing: 24) {
        StatisticsSummaryCard(stats: CleanupStats()).dsSurface()
        StatisticsSummaryCard(stats: CleanupStats(freed: 183_000_000, deletedFiles: 42)).dsSurface()
        StatisticsSummaryCard(stats: CleanupStats(freed: 260_000_000_000, deletedFiles: 48_210)).dsSurface()
    }
    .padding()
    .dsScreenBackground()
}
