import SwiftUI

/// Step 1: what the app is, in one line — opened by the launch intro.
///
/// The intro (`CleanseHeroView`) plays big in the middle of the screen: a glass box crammed
/// with photos, a beam that turns the junk to dust, the keepers settling into half the box.
/// Then the box glides into its place as the hero and the welcome copy rises in around it.
/// A tap fast-forwards; Reduce Motion and VoiceOver open the settled screen straight away.
struct OnboardingWelcomePage: View {
    let onContinue: () -> Void

    /// The intro plays once per launch; coming back to this page shows it settled.
    private static var introPlayed = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var assets: CleanseAssets?
    @State private var clock: CleanseClock?
    @State private var haptics: DSHaptics.Playback?
    /// The intro is over: the hero idles.
    @State private var isSettled = false
    /// The welcome copy is in and the hero sits in its slot.
    @State private var isRevealed = false
    /// Where the hero sits once revealed, in the page's coordinates.
    @State private var heroSlot: CGRect = .zero

    private static let space = "welcomePage"

    var body: some View {
        GeometryReader { geo in
            ZStack {
                content
                hero(in: geo.size)
            }
            .coordinateSpace(.named(Self.space))
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: skip)
        .task { await start() }
    }

    // MARK: Layout

    private var content: some View {
        VStack(spacing: 0) {
            brand
                .introReveal(isRevealed, order: 0)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.s)

            Spacer(minLength: DS.Spacing.m)

            Color.clear
                .frame(maxWidth: .infinity)
                .frame(maxHeight: CleanseGeometry.height)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { heroSlot = $0 }

            Spacer(minLength: DS.Spacing.l)

            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                Text("Освободите память iPhone")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .tracking(-0.8)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .introReveal(isRevealed, order: 1)

                HStack(spacing: DS.Spacing.xs) {
                    DSGlyphView(glyph: .shield, size: 16, weight: 0.11, style: DS.Swatch.ocean.gradient)
                    Text("Фото в безопасности — доступ есть только у вас")
                        .dsFont(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .introReveal(isRevealed, order: 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Spacing.screen + DS.Spacing.xxs)
            .padding(.bottom, DS.Spacing.xl)

            OnboardingFooter(title: "Начать", action: onContinue)
                .introReveal(isRevealed, order: 3)
        }
        .allowsHitTesting(isRevealed)
        .accessibilityHidden(!isRevealed)
    }

    private var brand: some View {
        HStack(spacing: DS.Spacing.s) {
            Image("BrandMark")
                .resizable()
                .scaledToFill()
                .frame(width: DS.Size.brandMark, height: DS.Size.brandMark)
                .clipShape(RoundedRectangle(cornerRadius: DS.Size.brandMark * 0.26, style: .continuous))
                .shadow(color: DS.Swatch.ocean.glow.opacity(0.35), radius: 8, y: 4)
                .accessibilityHidden(true)
            Text("Photo Cleaner")
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)
            Spacer()
        }
    }

    // MARK: Hero

    /// Big and centered while the intro plays, then glides into its slot.
    private func hero(in size: CGSize) -> some View {
        let box = CleanseGeometry.size
        let introScale = min(1, (size.width - 40) / box.width, (size.height - 250) / box.height)
        let introCenter = CGPoint(x: size.width / 2, y: size.height / 2 + 46)
        let hasSlot = heroSlot.width > 0 && heroSlot.height > 0
        let slotScale = hasSlot ? min(0.9, heroSlot.width / box.width, heroSlot.height / box.height) : introScale
        let slotCenter = hasSlot ? CGPoint(x: heroSlot.midX, y: heroSlot.midY) : introCenter

        return TimelineView(.animation(paused: clock == nil || isSettled)) { timeline in
            let t = isSettled ? CleanseScript.end : (clock?.time(at: timeline.date) ?? 0)
            CleanseHeroView(time: t, assets: assets, isSettled: isSettled, showsLabel: !isRevealed)
                .onChange(of: t >= CleanseScript.end) { _, isDone in
                    if isDone { settle() }
                }
        }
        .frame(width: box.width, height: box.height)
        .modifier(CleanseIdleFloat(isActive: isSettled))
        .scaleEffect(isRevealed ? slotScale : introScale)
        .position(isRevealed ? slotCenter : introCenter)
        .animation(.spring(response: 0.95, dampingFraction: 0.86), value: isRevealed)
        .opacity(assets == nil ? 0 : 1)
        .animation(.easeOut(duration: 0.3), value: assets == nil)
        .allowsHitTesting(false)
    }

    // MARK: Flow

    private func start() async {
        let skipsIntro = reduceMotion || voiceOver || Self.introPlayed
        if skipsIntro {
            isSettled = true
            isRevealed = true
        }
        if assets == nil {
            async let loaded = Task.detached(priority: .userInitiated) { CleanseAssets.load() }.value
            if !skipsIntro { await CleanseClock.warmUp() }
            assets = await loaded
        }
        guard !skipsIntro, clock == nil else { return }
        clock = CleanseClock()
        haptics = DSHaptics.shared.play(script: CleanseScene.shared.hapticScript)
    }

    /// A tap during the intro plays the rest quickly.
    private func skip() {
        guard let clock, !isSettled, !clock.isFastForwarding else { return }
        clock.fastForward()
        haptics?.stop()
        haptics = nil
    }

    private func settle() {
        guard !isSettled else { return }
        Self.introPlayed = true
        if clock?.isFastForwarding == true {
            DSHaptics.shared.play(.keep)
        }
        isSettled = true
        isRevealed = true
    }
}

// MARK: - Motion

private extension View {
    /// Hidden while the intro plays, then rises in, staggered by `order`.
    func introReveal(_ isRevealed: Bool, order: Int) -> some View {
        opacity(isRevealed ? 1 : 0)
            .offset(y: isRevealed ? 0 : 26)
            .blur(radius: isRevealed ? 0 : 8)
            .animation(DS.Motion.entrance.delay(0.3 + Double(order) * 0.08), value: isRevealed)
    }
}

/// The settled hero hovers gently. Off with Reduce Motion.
private struct CleanseIdleFloat: ViewModifier {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false

    func body(content: Content) -> some View {
        content
            .offset(y: isUp ? -6 : 0)
            .onChange(of: isActive, initial: true) { _, active in
                guard active, !reduceMotion, !isUp else { return }
                withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true).delay(1.2)) {
                    isUp = true
                }
            }
    }
}

#Preview {
    OnboardingWelcomePage {}
        .background(OnboardingBackground())
}
