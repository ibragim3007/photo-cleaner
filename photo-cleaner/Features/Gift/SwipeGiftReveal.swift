import SwiftUI

/// Opening today's gift, full screen: the box flies in, shakes, bursts open in light and
/// confetti, and the swipes count up — in step with the haptics. Then what's inside,
/// in plain words, and how to get more tomorrow.
///
/// The gift is already collected when this shows (`DailySwipeQuota.collectGift()`):
/// the animation is the celebration, not the transaction.
struct SwipeGiftReveal: View {
    let gift: SwipeGift
    /// «Начать свайпать».
    let onStart: () -> Void
    /// The cross, or a tap outside once everything is shown.
    let onClose: () -> Void

    @State private var limits = SwipeLimits.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Choreography.
    @State private var isOn = false
    @State private var boxScale: CGFloat = 0.3
    @State private var boxTilt: Double = 0
    @State private var openness: CGFloat = 0
    @State private var boxGone = false
    @State private var flash: Double = 0
    @State private var burstStart: Date?
    @State private var raysOn = false
    @State private var shown = 0
    @State private var numberPop = false
    @State private var showsDetails = false
    @State private var showsLadder = false
    @State private var haptics: DSHaptics.Playback?

    private static let gold = LinearGradient(
        colors: [.white, Color(hex: 0xFFF1A8), Color(hex: 0xFFC94D)],
        startPoint: .top, endPoint: .bottom
    )

    var body: some View {
        ZStack {
            backdrop
                .onTapGesture { if showsDetails { onClose() } }

            VStack(spacing: 0) {
                Spacer(minLength: DS.Spacing.xxl)

                ZStack {
                    if !boxGone {
                        GiftBox(size: 190, openness: openness)
                            .scaleEffect(boxScale)
                            .rotationEffect(.degrees(boxTilt), anchor: .bottom)
                            .dsGlow(color: Color(hex: 0xFF4F8B).opacity(0.5), radius: 30, y: 16)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                    number
                }
                .frame(height: 220)

                details
                    .padding(.top, DS.Spacing.l)

                Spacer(minLength: DS.Spacing.l)

                if showsLadder {
                    ladder
                        .padding(.bottom, DS.Spacing.l)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                buttons
            }
            .padding(.horizontal, DS.Spacing.screen + DS.Spacing.xs)
            .padding(.bottom, DS.Spacing.l)

            Color.white
                .opacity(flash)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .opacity(isOn ? 1 : 0)
        .task { await play() }
        .onDisappear { haptics?.stop() }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: Stage

    /// The dark stage, with the rays and confetti laid over it — overlays, so their
    /// oversized frames never push the content around.
    private var backdrop: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x0C0618)
                RadialGradient(
                    colors: [Color(hex: 0xFF4F8B).opacity(0.55), Color(hex: 0x7B4DFF).opacity(0.3), .clear],
                    center: .init(x: 0.5, y: 0.3), startRadius: 0, endRadius: 420
                )
                .scaleEffect(raysOn ? 1.1 : 0.7)
            }
            .overlay {
                GiftRays(color: Color(hex: 0xFFE7A0).opacity(0.22))
                    .frame(width: 700, height: 700)
                    .scaleEffect(raysOn ? 1 : 0.3)
                    .opacity(raysOn ? 1 : 0)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.36)
            }
            .overlay {
                if let burstStart {
                    GiftConfetti(start: burstStart)
                }
            }
            .clipped()
        }
        .ignoresSafeArea()
    }

    private var number: some View {
        VStack(spacing: -6) {
            Text("\(shown)")
                .font(.system(size: 112, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Self.gold)
                .dsGlow(color: Color(hex: 0xFFB53D).opacity(0.7), radius: 24)
                .contentTransition(.identity)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(DS.Format.plural(gift.total, "свайп", "свайпа", "свайпов"))
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
        }
        .scaleEffect(numberPop ? 1.08 : 1)
        .opacity(boxGone ? 1 : 0)
        .scaleEffect(boxGone ? 1 : 0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gift.total) \(DS.Format.plural(gift.total, "свайп", "свайпа", "свайпов"))")
    }

    // MARK: What's inside

    private var details: some View {
        VStack(spacing: DS.Spacing.s) {
            Text(headline)
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(message)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            chips
                .padding(.top, DS.Spacing.xxs)
        }
        .opacity(showsDetails ? 1 : 0)
        .offset(y: showsDetails ? 0 : 16)
    }

    private var chips: some View {
        HStack(spacing: DS.Spacing.xs) {
            chip(icon: AnyView(DSGlyphView(glyph: .cards, size: 13, weight: 0.12, style: Color.white)), text: "\(gift.base) на день")
            if gift.streakBonus > 0 {
                chip(icon: AnyView(Image(systemName: "flame.fill").font(.system(size: 12, weight: .bold))), text: "+\(gift.streakBonus) за серию")
            }
            if gift.isWelcome {
                chip(icon: AnyView(DSSparkle().fill(.white).frame(width: 12, height: 12)), text: "+\(gift.welcomeBonus) бонус")
            }
        }
    }

    private func chip(icon: AnyView, text: String) -> some View {
        HStack(spacing: 5) {
            icon
            Text(text)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 7)
        .background(Capsule().fill(.white.opacity(0.14)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
    }

    private var ladder: some View {
        VStack(spacing: DS.Spacing.m) {
            SwipeStreakLadder(today: gift.streakDay, onDark: true)
            Text("Хватит одного свайпа в день, чтобы серия росла. Пропустили день — снова \(limits.freeDaily).")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if gift.isWelcome {
                Text("Бонусные свайпы не сгорают — их тратим, когда кончатся дневные.")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Spacing.m)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(.white.opacity(0.07))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                }
        }
    }

    private var buttons: some View {
        VStack(spacing: DS.Spacing.xs) {
            Button {
                DSHaptics.shared.play(.deal)
                onStart()
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    DSGlyphView(glyph: .cards, size: 20, weight: 0.11, style: SwipeGiftCard.swatch.colors[1])
                    Text("Начать свайпать")
                }
                .dsFont(DS.Typography.button)
                .foregroundStyle(SwipeGiftCard.swatch.colors[1])
                .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
                .background {
                    Capsule()
                        .fill(.white)
                        .overlay { DSShine(sweep: 1.1, rest: 2.2).clipShape(Capsule()).opacity(0.7) }
                }
                .dsGlow(color: Color(hex: 0xFF4F8B).opacity(0.45), radius: 18, y: 8)
            }
            .buttonStyle(DSPressableButtonStyle())

            Button {
                DSHaptics.shared.play(.tap)
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { showsLadder.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(showsLadder ? "Понятно" : "Как получить больше")
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .heavy))
                        .rotationEffect(.degrees(showsLadder ? 180 : 0))
                }
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.95))
        }
        .opacity(showsDetails ? 1 : 0)
        .offset(y: showsDetails ? 0 : 24)
        .allowsHitTesting(showsDetails)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 36, height: 36)
                .background(Circle().fill(.white.opacity(0.12)))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .padding(.trailing, DS.Spacing.screen)
        .padding(.top, DS.Spacing.xs)
        .opacity(showsDetails ? 1 : 0)
        .allowsHitTesting(showsDetails)
        .accessibilityLabel("Закрыть")
    }

    // MARK: Copy

    private var headline: String {
        if gift.isWelcome {
            return "У вас \(gift.total) бесплатных \(DS.Format.plural(gift.total, "свайп", "свайпа", "свайпов"))!"
        }
        if gift.streakDay >= 2 {
            return "\(gift.streakDay) \(DS.Format.plural(gift.streakDay, "день", "дня", "дней")) подряд!"
        }
        return "Свайпы на сегодня"
    }

    private var message: String {
        let top = limits.maxDailyPortion
        if gift.isWelcome {
            return "\(gift.daily) на сегодня и \(gift.welcomeBonus) в подарок за старт. Свайпайте каждый день — до \(top) в день."
        }
        let tomorrow = limits.dailyPortion(streakDay: gift.streakDay + 1)
        if gift.streakDay >= 7 {
            return "Это максимум — \(top) в день. Заходите завтра, чтобы его сохранить."
        }
        if tomorrow > gift.daily {
            return "Свайпните хотя бы одно фото — и завтра будет \(tomorrow). С 7-го дня — \(top)."
        }
        return "Держите серию — с 7-го дня будет \(top) в день."
    }

    // MARK: Choreography

    private func play() async {
        if reduceMotion {
            boxGone = true
            shown = gift.total
            raysOn = true
            withAnimation(.easeOut(duration: 0.3)) { isOn = true }
            withAnimation(.easeOut(duration: 0.3).delay(0.2)) { showsDetails = true }
            DSHaptics.shared.play(.save)
            return
        }

        haptics = DSHaptics.shared.play(script: Self.script(count: countTicks))

        withAnimation(.easeOut(duration: 0.25)) { isOn = true }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) { boxScale = 1 }
        await pause(0.55)

        // Anticipation: ever harder shakes, the box swelling a little.
        for (index, angle) in [-8.0, 8, -12, 12, -16, 16, 0].enumerated() {
            withAnimation(.easeInOut(duration: 0.07)) {
                boxTilt = angle
                boxScale = 1 + CGFloat(index) * 0.018
            }
            await pause(0.075)
        }

        // Burst.
        withAnimation(.easeOut(duration: 0.08)) { flash = 0.85 }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { openness = 1 }
        burstStart = .now
        withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { raysOn = true }
        await pause(0.1)
        withAnimation(.easeOut(duration: 0.5)) { flash = 0 }
        await pause(0.12)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { boxGone = true }

        // Count up, easing out.
        let steps = 36
        for step in 1...steps {
            let progress = Double(step) / Double(steps)
            let eased = 1 - pow(1 - progress, 3)
            shown = Int((Double(gift.total) * eased).rounded())
            await pause(1.0 / Double(steps))
        }
        shown = gift.total
        withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) { numberPop = true }
        await pause(0.18)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { numberPop = false }

        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { showsDetails = true }
    }

    private var countTicks: Int { 14 }

    /// Shakes rising, a big thump at the burst, then ticks thinning out as the number climbs,
    /// and a final double tap as it lands.
    private static func script(count: Int) -> [DSHaptics.Beat] {
        var beats: [DSHaptics.Beat] = [.tap(at: 0.05, intensity: 0.5, sharpness: 0.4)]
        let shakeStart = 0.55
        for index in 0..<7 {
            beats.append(.tap(at: shakeStart + Double(index) * 0.075, intensity: 0.35 + Float(index) * 0.08, sharpness: 0.7))
        }
        let burst = shakeStart + 7 * 0.075
        beats.append(.tap(at: burst, intensity: 1, sharpness: 0.5))
        beats.append(.buzz(at: burst, duration: 0.35, intensity: 0.7, sharpness: 0.2))
        let countStart = burst + 0.22
        for index in 0..<count {
            let progress = Double(index) / Double(count)
            // The count eases out, so the ticks do too.
            let time = countStart + (1 - pow(1 - progress, 1.0 / 3.0)) * 1.0
            beats.append(.tap(at: time, intensity: 0.45, sharpness: 0.9))
        }
        let land = countStart + 1.02
        beats.append(.tap(at: land, intensity: 1, sharpness: 0.6))
        beats.append(.tap(at: land + 0.1, intensity: 0.7, sharpness: 0.8))
        return beats
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }
}

#Preview("Welcome") {
    SwipeGiftReveal(gift: SwipeGift(base: 100, streakBonus: 0, welcomeBonus: 50, streakDay: 1), onStart: {}, onClose: {})
}

#Preview("Day 3") {
    SwipeGiftReveal(gift: SwipeGift(base: 100, streakBonus: 50, welcomeBonus: 0, streakDay: 3), onStart: {}, onClose: {})
}
