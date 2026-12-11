import SwiftUI

/// What the Premium button on Home says. It changes on its own, so the button never
/// turns into wallpaper:
///
/// - **Hit a limit today** → «Снять лимит» (or «Все похожие» for «Похожие»), with a breathing glow.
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

    /// A free limit ran out today: the button glows until tomorrow.
    var isUrgent: Bool { self == .limit || self == .similarLimit }

    /// Benefits taking turns on ordinary days.
    private static let rotation: [PremiumHook] = [.unlimited, .similar, .periods, .premium]
    /// Visits that just say «Премиум» before the rotation starts.
    private static let introVisits = 3

    @MainActor
    static func current(visit: Int) -> PremiumHook {
        if DailySwipeQuota.photos.isExhausted || DailySwipeQuota.videos.isExhausted { return .limit }
        if DailySwipeQuota.similarGroups.isExhausted { return .similarLimit }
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

/// Gold pill in the top-leading corner of Home that opens the paywall.
///
/// Built not to fade into the background:
/// - its words change (see `PremiumHook`);
/// - each time Home appears the gem gives a little twist and a light sweeps across;
/// - while on screen, the light sweeps again every few seconds — once, softly;
/// - after a limit runs out it breathes with a warm glow.
/// Reduce Motion keeps it still.
struct PremiumHomeButton: View {
    let hook: PremiumHook
    /// Gem and text, or just the gem when the header is tight.
    var isCompact = false
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var twist = 0
    @State private var sweep = 0
    @State private var breathes = false

    private static let swatch = DS.Swatch.amber
    /// Pause between idle light sweeps.
    private static let sweepEvery: Duration = .seconds(9)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                gem
                if !isCompact {
                    Text(hook.title)
                        .font(.system(.footnote, design: .rounded, weight: .bold))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .shadow(color: Self.swatch.glow.opacity(0.45), radius: 1, y: 0.5)
                        .lineLimit(1)
                        .id(hook)
                        .transition(.asymmetric(
                            insertion: .push(from: .bottom),
                            removal: .push(from: .bottom)
                        ))
                }
            }
            .padding(.leading, isCompact ? DS.Spacing.xs : 10)
            .padding(.trailing, isCompact ? DS.Spacing.xs : DS.Spacing.s)
            .frame(minWidth: 34, minHeight: 34)
            .background { pill }
            .overlay { shine }
            .clipShape(.capsule)
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            }
            .shadow(
                color: Self.swatch.glow.opacity(breathes ? 0.6 : 0.3),
                radius: breathes ? 12 : 7,
                y: breathes ? 3 : 4
            )
            .contentShape(.capsule)
            .fixedSize()
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .animation(DS.Motion.standard, value: hook)
        .accessibilityLabel("Премиум")
        .accessibilityValue(hook == .premium ? "" : hook.title)
        .accessibilityHint("Открывает Премиум")
        .task { await play() }
        .onChange(of: hook) { celebrate() }
        .onChange(of: hook.isUrgent) { breathe() }
        .onAppear { breathe() }
    }

    // MARK: Look

    private var pill: some View {
        ZStack {
            Capsule().fill(Self.swatch.gradient)
            // Glass sheen on the upper half, like the glossy tiles.
            Capsule().fill(
                LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0)], startPoint: .top, endPoint: .center)
            )
        }
    }

    private var gem: some View {
        DSGlyphView(glyph: .gem, size: 17, weight: 0.1, color: DS.Palette.textOnColor)
            .shadow(color: Self.swatch.glow.opacity(0.5), radius: 1, y: 0.5)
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

    /// One diagonal band of light crossing the pill per `sweep`.
    private var shine: some View {
        GeometryReader { geo in
            let band = max(24, geo.size.width * 0.5)
            Rectangle()
                .fill(LinearGradient(
                    colors: [.white.opacity(0), .white.opacity(0.65), .white.opacity(0)],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
                .frame(width: band)
                .rotationEffect(.degrees(20))
                .frame(maxHeight: .infinity)
                .keyframeAnimator(initialValue: 0.0, trigger: sweep) { view, progress in
                    view.offset(x: -band * 1.3 + (geo.size.width + band * 2.6) * progress)
                } keyframes: { _ in
                    // Starts off the leading edge every time, ends off the trailing one.
                    LinearKeyframe(0, duration: 0.001)
                    CubicKeyframe(1, duration: 0.85)
                }
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Motion

    /// Each time Home shows up: twist + sweep, then a quiet sweep now and then.
    private func play() async {
        guard !reduceMotion else { return }
        try? await Task.sleep(for: .milliseconds(650))
        guard !Task.isCancelled else { return }
        celebrate()
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.sweepEvery)
            guard !Task.isCancelled else { return }
            sweep += 1
        }
    }

    private func celebrate() {
        guard !reduceMotion else { return }
        twist += 1
        sweep += 1
    }

    private func breathe() {
        guard hook.isUrgent, !reduceMotion else {
            withAnimation(DS.Motion.standard) { breathes = false }
            return
        }
        withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { breathes = true }
    }
}

private struct GemPose {
    var angle: Double = 0
    var scale: Double = 1
}

/// Premium is on: a quiet glass badge in the same corner — a small reward, not a button.
struct PremiumStatusBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            DSGlyphView(glyph: .gem, size: 16, weight: 0.1, style: DS.Swatch.gold.gradient)
            Text("Премиум")
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .foregroundStyle(DS.Palette.Tint.amber)
        }
        .padding(.leading, 10)
        .padding(.trailing, DS.Spacing.s)
        .frame(minHeight: 34)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Премиум активен")
    }
}

#Preview("Premium button") {
    VStack(alignment: .leading, spacing: DS.Spacing.m) {
        ForEach(PremiumHook.allCases, id: \.self) { hook in
            PremiumHomeButton(hook: hook) {}
        }
        PremiumHomeButton(hook: .premium, isCompact: true) {}
        PremiumStatusBadge()
    }
    .padding()
    .dsScreenBackground()
}
