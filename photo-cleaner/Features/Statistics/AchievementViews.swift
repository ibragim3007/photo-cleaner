import SwiftUI

/// One achievement up close: when it was earned, or how much is left.
struct AchievementSheet: View {
    let achievement: Achievement
    let freed: Int64

    @State private var height: CGFloat = 420

    private var isUnlocked: Bool { achievement.bytes <= freed }

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            AchievementBadge(achievement: achievement, isUnlocked: isUnlocked, size: 148)

            VStack(spacing: DS.Spacing.xs) {
                Text(achievement.title)
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(isUnlocked ? achievement.detail : String(localized: "Free up \(achievement.bytesText) to earn it"))
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)

            if isUnlocked {
                Text(earned)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            } else {
                VStack(spacing: DS.Spacing.xs) {
                    AchievementBar(progress: achievement.progress(at: freed))
                    Text("\(DS.Format.bytes(achievement.bytes - freed)) to go")
                        .dsFont(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.top, DS.Spacing.xxl)
        .padding(.bottom, DS.Spacing.xl)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.sheet)
    }

    private var earned: String {
        guard let date = CleanupStats.date(of: achievement) else {
            return String(localized: "\(achievement.bytesText) freed")
        }
        return "\(String(localized: "\(achievement.bytesText) freed")) · \(DS.Format.date(date))"
    }
}

/// The reward: the new badge pops in under a burst of confetti. The button works from the start.
struct AchievementCelebration: View {
    let achievement: Achievement
    /// Earned along with it.
    let others: Int

    @State private var isShown = false
    @State private var pieces = ConfettiPiece.burst(count: 90)
    @State private var burst: Date?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let badge: CGFloat = 208
    /// Seconds until the last scrap has faded.
    private static let burstLength = 2.8

    var body: some View {
        VStack(spacing: DS.Spacing.xxl) {
            Spacer()

            AchievementBadge(achievement: achievement, isUnlocked: true, size: Self.badge)
                .scaleEffect(isShown || reduceMotion ? 1 : 0.3)
                .rotationEffect(.degrees(isShown || reduceMotion ? 0 : -25))
                .opacity(isShown ? 1 : 0)
                .background { confetti }

            VStack(spacing: DS.Spacing.xs) {
                Text("New achievement")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.accentInk)
                Text(achievement.title)
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(achievement.detail)
                    .dsFont(DS.Typography.body)
                    .foregroundStyle(DS.Palette.textSecondary)
                if others > 0 {
                    Text("And \(others) more achievements")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .padding(.top, DS.Spacing.xs)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            Spacer()
            Spacer()

            Button("Awesome!") { dismiss() }
                .buttonStyle(.dsPrimary)
        }
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.bottom, DS.Spacing.m)
        .frame(maxWidth: .infinity)
        .dsScreenBackground()
        .task {
            // The cover slides up first.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            DSHaptics.shared.play(.save)
            if !reduceMotion { burst = .now }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.6)) { isShown = true }
            try? await Task.sleep(for: .seconds(Self.burstLength))
            burst = nil
        }
    }

    /// Bigger than any screen, so no scrap is cut off at the badge's frame.
    @ViewBuilder
    private var confetti: some View {
        if let burst {
            TimelineView(.animation) { context in
                Canvas { canvas, size in
                    let time = context.date.timeIntervalSince(burst)
                    for piece in pieces {
                        piece.draw(in: &canvas, from: CGPoint(x: size.width / 2, y: size.height / 2), at: time)
                    }
                }
            }
            .frame(width: 1000, height: 1800)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

#Preview("Celebration") {
    AchievementCelebration(achievement: .rocket, others: 2)
}

#Preview("Locked") {
    AchievementSheet(achievement: .moon, freed: 12_000_000_000)
}
