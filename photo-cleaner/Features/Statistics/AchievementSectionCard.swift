import SwiftUI

/// One thing people do and what it earns: the way to the next step first, then the badges.
struct AchievementSectionCard: View {
    let section: AchievementSection
    let progress: AchievementProgress
    /// Badges shown in color. New ones wait for their celebration.
    let revealed: Set<Achievement>
    let open: (Achievement) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let columns = 3

    var body: some View {
        let achievements = section.achievements
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    Text(section.title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: DS.Spacing.xs)
                    Text("\(achievements.filter(revealed.contains).count) of \(achievements.count)")
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textSecondary)
                        .contentTransition(.numericText())
                }
                if let next { bar(to: next) }
            }

            // A lone badge on the last line would look forgotten: it takes the whole line instead.
            let inRows = typeSize.isAccessibilitySize ? 0 : achievements.count - (achievements.count % Self.columns == 1 ? 1 : 0)
            if inRows > 0 {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs, alignment: .top), count: Self.columns),
                    spacing: DS.Spacing.l
                ) {
                    ForEach(achievements.prefix(inRows)) { cell($0) }
                }
            }
            ForEach(achievements.dropFirst(inRows)) { wideCell($0) }
        }
        .padding(DS.Spacing.l)
        .dsSurface()
    }

    // MARK: Progress

    /// The space has its bar in the blue card right above.
    private var next: Achievement? {
        section == .space ? nil : progress.next(in: section.tracks[0])
    }

    private func bar(to next: Achievement) -> some View {
        HStack(spacing: DS.Spacing.s) {
            AchievementBar(progress: progress.fraction(next))
            Text(next.standing(in: progress))
                .dsFont(DS.Typography.caption)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(next.title))
        .accessibilityValue(next.standing(in: progress))
    }

    // MARK: Badges

    private func cell(_ achievement: Achievement) -> some View {
        button(achievement) {
            VStack(spacing: DS.Spacing.xs) {
                badge(achievement, size: 76)
                VStack(spacing: 2) { words(achievement) }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func wideCell(_ achievement: Achievement) -> some View {
        button(achievement) {
            HStack(spacing: DS.Spacing.m) {
                badge(achievement, size: 76)
                VStack(alignment: .leading, spacing: 2) { words(achievement) }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    private func button(_ achievement: Achievement, @ViewBuilder label: () -> some View) -> some View {
        Button {
            DSHaptics.shared.play(.tap)
            open(achievement)
        } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(revealed.contains(achievement) ? Text("Unlocked") : Text("Locked"))
    }

    private func badge(_ achievement: Achievement, size: CGFloat) -> some View {
        AchievementBadge(achievement: achievement, isUnlocked: revealed.contains(achievement), size: size)
            .animation(reduceMotion ? nil : DS.Motion.entrance, value: revealed)
    }

    @ViewBuilder
    private func words(_ achievement: Achievement) -> some View {
        Text(achievement.title)
            .dsFont(DS.Typography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(revealed.contains(achievement) ? DS.Palette.textPrimary : DS.Palette.textSecondary)
        Text(achievement.goalText)
            .dsFont(DS.Typography.caption)
            .foregroundStyle(DS.Palette.textSecondary)
    }
}
