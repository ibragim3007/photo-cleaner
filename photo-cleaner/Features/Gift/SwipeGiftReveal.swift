import SwiftUI

/// Opening today's gift, full screen: the box flies in, shakes, pops open over a flat disc
/// that grows behind it, and the swipes count up — in step with the haptics. Then what's inside,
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
    @State private var discOn = false
    @State private var shown = 0
    @State private var numberPop = false
    @State private var showsDetails = false
    @State private var showsLadder = false
    @State private var haptics: DSHaptics.Playback?

    private let swatch = SwipeGiftCard.swatch

    var body: some View {
        ZStack {
            backdrop
                .onTapGesture { if showsDetails { onClose() } }

            VStack(spacing: 0) {
                Spacer(minLength: DS.Spacing.xxl)

                ZStack {
                    // A flat disc that grows behind the box as it opens.
                    Circle()
                        .fill(swatch.soft)
                        .frame(width: 260, height: 260)
                        .scaleEffect(discOn ? 1 : 0.3)
                        .opacity(discOn ? 1 : 0)
                    if !boxGone {
                        GiftBox(size: 190, openness: openness)
                            .scaleEffect(boxScale)
                            .rotationEffect(.degrees(boxTilt), anchor: .bottom)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                    number
                }
                // The whole disc, so the headline below never touches it.
                .frame(height: 260)
                // The ladder needs the room on small screens: the disc makes way for it.
                .scaleEffect(showsLadder ? 0.65 : 1)
                .frame(height: showsLadder ? 169 : 260)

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
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .opacity(isOn ? 1 : 0)
        .task { await play() }
        .onDisappear { haptics?.stop() }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: Stage

    private var backdrop: some View {
        DS.Palette.background
            .ignoresSafeArea()
    }

    private var number: some View {
        VStack(spacing: -6) {
            Text("\(shown)")
                .font(.system(size: 112, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(swatch.ink)
                .contentTransition(.identity)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(DS.Format.unitWord(String(localized: "\(gift.available) swipes")))
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.Palette.textPrimary)
        }
        .scaleEffect(numberPop ? 1.08 : 1)
        .opacity(boxGone ? 1 : 0)
        .scaleEffect(boxGone ? 1 : 0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gift.available) swipes")
    }

    // MARK: What's inside

    private var details: some View {
        VStack(spacing: DS.Spacing.s) {
            Text(headline)
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.Palette.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(message)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            chips
                .padding(.top, DS.Spacing.xxs)
        }
        .opacity(showsDetails ? 1 : 0)
        .offset(y: showsDetails ? 0 : 16)
    }

    /// One row when it fits; otherwise the bonus drops below.
    private var chips: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Spacing.xs) {
                dailyChips
                bonusChip
            }
            VStack(spacing: DS.Spacing.xs) {
                HStack(spacing: DS.Spacing.xs) { dailyChips }
                bonusChip
            }
        }
    }

    @ViewBuilder
    private var dailyChips: some View {
        chip(icon: AnyView(DSGlyphView(glyph: .cards, size: 13, weight: 0.12, style: swatch.ink)), text: String(localized: "\(gift.base) per day"))
        if gift.streakBonus > 0 {
            chip(icon: AnyView(Image(systemName: "flame.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(swatch.ink)), text: String(localized: "+\(gift.streakBonus) for your streak"))
        }
    }

    @ViewBuilder
    private var bonusChip: some View {
        if gift.bonus > 0 {
            chip(icon: AnyView(Image(systemName: "gift.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(swatch.ink)), text: String(localized: "+\(gift.bonus) bonus"))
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
        .foregroundStyle(DS.Palette.textPrimary)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 7)
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
    }

    private var ladder: some View {
        VStack(spacing: DS.Spacing.m) {
            SwipeStreakLadder(today: gift.streakDay)
            Text("One swipe a day keeps your streak growing. Miss a day and you're back to \(limits.freeDaily).")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if gift.bonus > 0 {
                Text("Bonus swipes never expire. They're used once your daily ones run out.")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Spacing.m)
        .dsSurface(radius: DS.Radius.l)
    }

    private var buttons: some View {
        VStack(spacing: DS.Spacing.xs) {
            Button {
                DSHaptics.shared.play(.deal)
                onStart()
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    DSGlyphView(glyph: .cards, size: 20, weight: 0.11, style: swatch.onFill)
                    Text("Start Swiping")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: swatch))

            Button {
                DSHaptics.shared.play(.tap)
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { showsLadder.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(showsLadder ? "Got It" : "How to Get More")
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .heavy))
                        .rotationEffect(.degrees(showsLadder ? 180 : 0))
                }
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Palette.textSecondary)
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
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(DS.Palette.surfaceMuted))
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .padding(.trailing, DS.Spacing.screen)
        .padding(.top, DS.Spacing.xs)
        .opacity(showsDetails ? 1 : 0)
        .allowsHitTesting(showsDetails)
        .accessibilityLabel("Close")
    }

    // MARK: Copy

    private var headline: String {
        if gift.isWelcome {
            return String(localized: "You've got \(gift.available) free swipes!")
        }
        if gift.streakDay >= 2 {
            return String(localized: "\(gift.streakDay)-day streak!")
        }
        return String(localized: "Today's swipes")
    }

    private var message: String {
        let top = limits.maxDailyPortion
        if gift.isWelcome {
            return String(localized: "\(gift.daily) for today plus \(gift.welcomeBonus) as a welcome gift. Swipe every day to get up to \(top) a day.")
        }
        let tomorrow = limits.dailyPortion(streakDay: gift.streakDay + 1)
        if gift.streakDay >= 7 {
            return String(localized: "That's the max: \(top) a day. Come back tomorrow to keep it.")
        }
        if tomorrow > gift.daily {
            return String(localized: "Swipe at least one photo and you'll get \(tomorrow) tomorrow. From day 7: \(top).")
        }
        return String(localized: "Keep your streak going. From day 7, you'll get \(top) a day.")
    }

    // MARK: Choreography

    private func play() async {
        if reduceMotion {
            boxGone = true
            shown = gift.available
            discOn = true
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

        // Burst: the lid flies off and the disc grows behind.
        withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { openness = 1 }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.72)) { discOn = true }
        await pause(0.22)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { boxGone = true }

        // Count up, easing out.
        let steps = 36
        for step in 1...steps {
            let progress = Double(step) / Double(steps)
            let eased = 1 - pow(1 - progress, 3)
            shown = Int((Double(gift.available) * eased).rounded())
            await pause(1.0 / Double(steps))
        }
        shown = gift.available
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
