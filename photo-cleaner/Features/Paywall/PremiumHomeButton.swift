import SwiftUI

/// What the Premium button on Home says. It changes on its own, so the button never
/// turns into wallpaper:
///
/// - **Hit a limit today** → «Снять лимит» (or «Все похожие» for «Похожие»).
///   That's when Premium is worth the most, so the button says exactly that.
/// - **First visits** → «Премиум», so people learn what the gold pill is.
/// - **After that** → a different benefit on every return to Home.
enum PremiumHook: String, CaseIterable {
    case premium
    case unlimited
    case similar
    case periods
    case limit
    /// «Похожие» ran out of free groups today.
    case similarLimit

    var title: String {
        switch self {
        case .premium: "Премиум"
        case .unlimited: "Без лимитов"
        case .similar: "Все похожие"
        case .periods: "По месяцам"
        case .limit: "Снять лимит"
        case .similarLimit: "Все похожие"
        }
    }

    /// A free limit ran out today.
    var isUrgent: Bool { self == .limit || self == .similarLimit }

    /// Benefits taking turns on ordinary days.
    private static let rotation: [PremiumHook] = [.unlimited, .similar, .periods, .premium]
    /// Visits that just say «Премиум» before the rotation starts.
    private static let introVisits = 3

    @MainActor
    static func current(visit: Int) -> PremiumHook {
        if DailySwipeQuota.photos.isExhausted { return .limit }
        if visit < introVisits { return .premium }
        return rotation[(visit - introVisits) % rotation.count]
    }
}

/// Counts returns to Home — the Premium button's hook moves on with each one.
@MainActor
enum HomeVisits {
    private static let key = "home.visits"

    /// Visits so far.
    static var current: Int { UserDefaults.standard.integer(forKey: key) }

    /// Starts a new visit and returns its number (0 for the very first).
    static func next(defaults: UserDefaults = .standard) -> Int {
        let visit = defaults.integer(forKey: key)
        defaults.set(visit + 1, forKey: key)
        return visit
    }
}

/// Free users' way to the paywall: a flat gold pill with the gem and the hook.
/// The gem gives a short twist when it appears and when the hook changes.
struct PremiumHomeButton: View {
    let hook: PremiumHook
    /// Gem and text, or just the gem when the header is tight.
    var isCompact = false
    /// Quiet outline instead of gold, while something else on Home has the spotlight.
    var isMuted = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var twist = 0

    private static let swatch = DS.Swatch.gold

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
            .animation(DS.Motion.standard, value: hook)
            .accessibilityLabel("Премиум")
            .accessibilityValue(hook == .premium ? "" : hook.title)
            .accessibilityHint("Открывает Премиум")
            .task(id: hook) {
                guard !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                twist += 1
            }
    }

    // MARK: Label

    private var label: some View {
        HStack(spacing: 6) {
            gem
            if !isCompact {
                Text(hook.title)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(contentColor)
                    .lineLimit(1)
                    .id(hook)
                    .transition(.push(from: .bottom))
            }
        }
        .padding(.leading, isCompact ? DS.Spacing.xs : 10)
        .padding(.trailing, isCompact ? DS.Spacing.xs : DS.Spacing.s)
        .frame(minWidth: controlSize, minHeight: controlSize)
        .background(Capsule().fill(backgroundColor))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: isMuted && colorScheme == .dark ? DS.Line.hairline : 0))
        .animation(DS.Motion.standard, value: isMuted)
        .contentShape(.capsule)
        .fixedSize()
    }

    private var controlSize: CGFloat {
        colorScheme == .light ? DS.Size.iconBadge : DS.Size.brandMark
    }

    private var backgroundColor: Color {
        if !isMuted { return Self.swatch.fill }
        return colorScheme == .light ? DS.Palette.surfaceMuted : .clear
    }

    private var contentColor: Color {
        isMuted ? DS.Palette.textSecondary : Self.swatch.onFill
    }

    private var gem: some View {
        DSGlyphView(glyph: .gem, size: 17, weight: 0.1, color: contentColor)
            .keyframeAnimator(initialValue: GemPose(), trigger: twist) { view, pose in
                view
                    .rotationEffect(.degrees(pose.angle))
                    .scaleEffect(pose.scale)
            } keyframes: { _ in
                KeyframeTrack(\.angle) {
                    CubicKeyframe(-18, duration: 0.14)
                    CubicKeyframe(14, duration: 0.16)
                    CubicKeyframe(-6, duration: 0.14)
                    SpringKeyframe(0, duration: 0.3)
                }
                KeyframeTrack(\.scale) {
                    CubicKeyframe(1.28, duration: 0.18)
                    SpringKeyframe(1, duration: 0.5, spring: .bouncy)
                }
            }
    }
}

private struct GemPose {
    var angle: Double = 0
    var scale: Double = 1
}

/// Premium is on: a quiet flat badge in the same corner — a small reward, not a button.
struct PremiumStatusBadge: View {
    var isCompact = false

    var body: some View {
        HStack(spacing: 6) {
            DSGlyphView(glyph: .gem, size: 16, weight: 0.1, color: DS.Swatch.gold.ink)
            if !isCompact {
                Text("Премиум")
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(DS.Swatch.gold.ink)
            }
        }
        .padding(.leading, isCompact ? DS.Spacing.xs : 10)
        .padding(.trailing, isCompact ? DS.Spacing.xs : DS.Spacing.s)
        .frame(minWidth: isCompact ? DS.Size.iconBadge : nil, minHeight: isCompact ? DS.Size.iconBadge : DS.Size.brandMark)
        .background(Capsule().fill(isCompact ? DS.Swatch.gold.soft : DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: isCompact ? 0 : DS.Line.hairline))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Премиум активен")
    }
}

#Preview("Premium pill") {
    ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.xl) {
            PremiumHomeButton(hook: .unlimited) {}
            Text("Что чистим?").dsFont(DS.Typography.display)
            PremiumStatusBadge()
        }
        .padding(.horizontal, DS.Spacing.screen)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .dsScreenBackground()
}
