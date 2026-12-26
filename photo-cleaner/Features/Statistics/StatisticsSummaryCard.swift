import SwiftUI

/// The statistics at a glance, for the top of Settings: the figures and the way to the next
/// achievement. Quiet on purpose — the loud blue card waits on the screen it opens.
struct StatisticsSummaryCard: View {
    let stats: CleanupStats
    let progress: AchievementProgress
    /// A hidden vault's achievements aren't counted or suggested.
    var isVaultHidden = false

    private var achievements: [Achievement] {
        AchievementSection.shown(isVaultHidden: isVaultHidden).flatMap(\.achievements)
    }

    private var unlockedCount: Int { achievements.filter(progress.isUnlocked).count }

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

            // At the very start there's only the goal: a row of zeros is no reward.
            if stats.freed > 0 || unlockedCount > 0 { figures }

            goal
                .padding(DS.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous).fill(DS.Palette.surfaceMuted))
        }
        .padding(DS.Spacing.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var goal: some View {
        if let next = progress.nearest(among: achievements) {
            AchievementGoal(achievement: next, progress: progress)
        } else {
            Text("All achievements earned. You're a legend!")
                .dsFont(DS.Typography.headline)
                .multilineTextAlignment(.leading)
        }
    }

    private var figures: some View {
        HStack(alignment: .top, spacing: DS.Spacing.s) {
            if stats.freed > 0 {
                figure(DS.Format.bytes(stats.freed), title: "Space freed")
            }
            if stats.deletedFiles > 0 {
                figure(stats.deletedFiles.formatted(.number.locale(DS.Format.locale)), title: "Files deleted")
            }
            figure(
                String(localized: "\(unlockedCount) of \(achievements.count)"),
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

/// An achievement still ahead, with a bar and what's left. Takes the text color from outside.
struct AchievementGoal: View {
    let achievement: Achievement
    let progress: AchievementProgress
    /// What the bar shows while the figure is still counting up; the progress by default. 0…1.
    var shown: Double?
    var fill: Color = DS.Palette.accent
    var track: Color = DS.Palette.stroke

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            AchievementBadge(achievement: achievement, isUnlocked: true, size: 52)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        title
                        Spacer(minLength: DS.Spacing.xs)
                        left
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        left
                    }
                }
                AchievementBar(progress: shown ?? progress.fraction(achievement), fill: fill, track: track)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(achievement.title)
            .dsFont(DS.Typography.callout)
            .fontWeight(.semibold)
            .lineLimit(1)
    }

    private var left: some View {
        Text(achievement.standing(in: progress))
            .dsFont(DS.Typography.caption)
            .monospacedDigit()
            .lineLimit(1)
    }
}

#Preview("Summary") {
    VStack(spacing: 24) {
        StatisticsSummaryCard(stats: CleanupStats(), progress: AchievementProgress()).dsSurface()
        StatisticsSummaryCard(stats: CleanupStats(freed: 183_000_000, deletedFiles: 42), progress: AchievementProgress(values: [.space: 183_000_000, .albums: 9])).dsSurface()
        StatisticsSummaryCard(stats: CleanupStats(freed: 260_000_000_000, deletedFiles: 48_210), progress: AchievementProgress(values: [.space: 260_000_000_000])).dsSurface()
    }
    .padding()
    .dsScreenBackground()
}
