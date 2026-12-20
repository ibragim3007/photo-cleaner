import SwiftUI

/// The gift month that follows a closed paywall, in two acts.
///
/// 1. **Closed** — one box in the middle of the screen, slowly turning rays behind it, and
///    «Открыть подарок». Nothing else to read.
/// 2. **Opening** (~3.3 s) — the box swells and shakes ever harder, bursts in confetti, a gold
///    Premium emblem flies out of it to the top of the screen, and the offer lands under it:
///    one plan, its price against what the same month costs by the week, what's inside, and
///    one button. The haptics follow every beat.
///
/// The purchase itself stays with `PaywallView`: it hands over the footer (button and terms)
/// and starts the countdown once the offer is on screen (`onRevealed`).
struct PaywallGiftStage<Footer: View>: View {
    let gift: PremiumPlan
    /// The paywall's shorter plan, to measure the month against; `nil` to skip the comparison.
    let reference: PremiumPlan?
    /// «Освободите 303 МБ и чистите без лимитов», or the plain promise.
    let subtitle: String
    /// When the offer burns; only shown once the box is open.
    let deadline: Date
    /// «Открыть подарок» was tapped: the show begins.
    let onOpen: () -> Void
    /// The offer is on screen.
    let onRevealed: () -> Void
    /// The buy button, its notes and terms.
    @ViewBuilder let footer: () -> Footer

    private enum Phase: Int, Comparable {
        case closed, opening, burst, revealed
        static func < (a: Phase, b: Phase) -> Bool { a.rawValue < b.rawValue }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space

    @State private var phase = Phase.closed
    // The box.
    @State private var boxScale: CGFloat = 0.6
    @State private var boxTilt: Double = 0
    @State private var openness: CGFloat = 0
    @State private var boxGone = false
    @State private var bob: CGFloat = 1
    // Around it.
    @State private var isOn = false
    @State private var glow: CGFloat = 0
    @State private var spin: Double = 0
    @State private var flash: Double = 0
    @State private var ringOut = false
    @State private var burstDate: Date?
    // What comes out.
    @State private var emblemOut = false
    @State private var step = 0
    @State private var struck = false
    @State private var haptics: DSHaptics.Playback?

    private static var paper: DS.Swatch { .ocean }
    private static var gold: DS.Swatch { .gold }
    private static var boxSize: CGFloat { GiftChoreography.boxSize }
    private static var boxLift: CGFloat { GiftChoreography.boxLift }
    private static var twinkles: [Twinkle] { GiftChoreography.twinkles }
    private static var shakes: [Double] { GiftChoreography.shakes }
    private static var script: [DSHaptics.Beat] { GiftChoreography.script }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                scene
                    .frame(width: geo.size.width, height: geo.size.height)
                    .offset(y: phase == .revealed ? -geo.size.height * 0.5 : 0)
                    .opacity(phase == .revealed ? 0 : 1)

                if phase < .opening {
                    closedChrome
                        .transition(.opacity.combined(with: .offset(y: 16)))
                }

                if phase == .revealed {
                    offer
                }

                confetti
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)
            }
        }
        .opacity(isOn ? 1 : 0)
        .task { await enter() }
        .onDisappear { haptics?.stop() }
    }

    // MARK: - The box and its light

    private var scene: some View {
        TimelineView(.animation(paused: reduceMotion || phase == .revealed)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            ZStack {
                halo(time: time)

                // The flash of the burst: a disc of light spreading from behind the box.
                Circle()
                    .fill(Self.gold.fill)
                    .frame(width: 220, height: 220)
                    .scaleEffect(ringOut ? 3.2 : 0.5)
                    .opacity(flash)
                    .allowsHitTesting(false)

                if !boxGone {
                    GiftBox(size: Self.boxSize, openness: openness, paper: Self.paper)
                        .scaleEffect(boxScale)
                        .rotationEffect(.degrees(boxTilt), anchor: .bottom)
                        .offset(y: reduceMotion ? 0 : sin(time * 1.9) * 7 * bob)
                        .transition(.asymmetric(
                            insertion: .identity,
                            removal: .scale(scale: 0.5).combined(with: .opacity).combined(with: .offset(y: 70))
                        ))
                        .contentShape(Rectangle())
                        .onTapGesture { Task { await open() } }
                        .accessibilityElement()
                        .accessibilityLabel("Подарок")
                        .accessibilityHint("Открыть")
                        .accessibilityAddTraits(.isButton)
                }

                if phase == .burst {
                    VStack(spacing: 0) {
                        emblem
                            .matchedGeometryEffect(id: "emblem", in: space)
                            .scaleEffect(emblemOut ? 1 : 0.15)
                            .opacity(emblemOut ? 1 : 0)
                        Color.clear.frame(height: emblemOut ? 150 : 0)
                    }
                }

                // The shock wave of the burst.
                Circle()
                    .strokeBorder(Self.gold.fill, lineWidth: ringOut ? 1 : 10)
                    .frame(width: 140, height: 140)
                    .scaleEffect(ringOut ? 3.4 : 0.4)
                    .opacity(phase >= .burst && !ringOut ? 0.9 : 0)
            }
            .offset(y: Self.boxLift)
        }
    }

    /// Rays turning slowly behind the box, two flat discs and a few twinkles. Brighter and
    /// faster while it opens.
    private func halo(time: TimeInterval) -> some View {
        ZStack {
            GiftRays(count: 14)
                .fill(Self.gold.soft)
                .frame(width: 560, height: 560)
                .mask {
                    RadialGradient(colors: [.black, .black.opacity(0.5), .clear], center: .center, startRadius: 40, endRadius: 280)
                }
                .rotationEffect(.degrees(reduceMotion ? 0 : time * 7 + spin))
                .scaleEffect(1 + glow * 0.25)
                .opacity(0.75 + glow * 0.25)

            Circle()
                .fill(Self.gold.soft)
                .frame(width: 300, height: 300)
                .scaleEffect(1 + glow * 0.18 + (reduceMotion ? 0 : sin(time * 1.4) * 0.025))
            Circle()
                .fill(Self.gold.soft)
                .frame(width: 200, height: 200)
                .scaleEffect(1 + glow * 0.3)

            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for twinkle in Self.twinkles {
                    let pulse = reduceMotion ? 0.8 : (sin(time * twinkle.speed + twinkle.phase) + 1) / 2
                    let point = CGPoint(
                        x: center.x + twinkle.spot.x * (1 + glow * 0.3),
                        y: center.y + twinkle.spot.y * (1 + glow * 0.3)
                    )
                    let side = twinkle.size * (0.55 + pulse * 0.45)
                    context.opacity = 0.25 + pulse * 0.75
                    context.fill(
                        Sparkle().path(in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)),
                        with: .color(Self.gold.fill)
                    )
                }
            }
            .frame(width: 360, height: 360)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }


    /// The gold Premium emblem — what's inside the box.
    private var emblem: some View {
        DSGlyphView(glyph: .gem, size: 50, weight: 0.085, color: Self.gold.onFill)
            .frame(width: 96, height: 96)
            .dsTile(Self.gold, radius: DS.Radius.xl)
            .accessibilityHidden(true)
    }

    // MARK: - Closed

    private var closedChrome: some View {
        VStack(spacing: 0) {
            VStack(spacing: DS.Spacing.xs) {
                Text("Для вас подарок")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Откройте его, пока он здесь")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, DS.Spacing.xxxl + DS.Spacing.s)

            Spacer()

            Button {
                Task { await open() }
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    Image(systemName: "gift.fill")
                        .font(.system(size: 17, weight: .bold))
                    Text("Открыть подарок")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: Self.gold))
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.s + 28)
        }
    }

    // MARK: - The offer

    private var offer: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    emblem
                        .matchedGeometryEffect(id: "emblem", in: space)
                        .background {
                            GiftRays(count: 14)
                                .fill(Self.gold.soft)
                                .frame(width: 300, height: 300)
                                .mask {
                                    RadialGradient(colors: [.black, .clear], center: .center, startRadius: 30, endRadius: 150)
                                }
                                .opacity(step >= 1 ? 1 : 0)
                                .scaleEffect(step >= 1 ? 1 : 0.4)
                                .allowsHitTesting(false)
                        }
                        .padding(.top, DS.Spacing.xxxl)

                    VStack(spacing: DS.Spacing.xs) {
                        Text("Ваш подарок")
                            .dsFont(DS.Typography.overline)
                            .foregroundStyle(Self.gold.ink)
                        Text("Месяц Премиум")
                            .dsFont(DS.Typography.display)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(subtitle)
                            .dsFont(DS.Typography.callout)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.top, DS.Spacing.l)
                    .landing(step >= 1)

                    priceCard
                        .padding(.top, DS.Spacing.xl)
                        .landing(step >= 2)

                    PaywallGiftCountdown(deadline: deadline)
                        .padding(.top, DS.Spacing.l)
                        .landing(step >= 3)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: DS.Spacing.s) {
                footer()
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.s)
            .landing(step >= 4, distance: 30)
            .allowsHitTesting(step >= 4)
        }
    }

    /// The one plan, said plainly: the price, what the month costs by the week, the saving,
    /// and what it opens.
    private var priceCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                HStack {
                    Text("Премиум на \(gift.period.duration)")
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textSecondary)
                    Spacer(minLength: DS.Spacing.xs)
                    if saving >= 0.01 {
                        Text(DS.Format.reduction(saving))
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DS.Swatch.keep.onFill)
                            .padding(.horizontal, DS.Spacing.xs + 1)
                            .padding(.vertical, DS.Spacing.xxs)
                            .background(Capsule().fill(DS.Swatch.keep.fill))
                            .scaleEffect(struck ? 1 : 0.3)
                            .opacity(struck ? 1 : 0)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.s) {
                    Text(gift.priceText)
                        .font(.system(size: 46, weight: .heavy, design: .rounded))
                        .tracking(-1)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let regularMonth {
                        Text(regularMonth)
                            .font(.system(.title3, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textTertiary)
                            .lineLimit(1)
                            .overlay {
                                Capsule()
                                    .fill(DS.Swatch.delete.fill)
                                    .frame(height: 2.5)
                                    .scaleEffect(x: struck ? 1 : 0, anchor: .leading)
                                    .rotationEffect(.degrees(-8))
                            }
                    }
                }

                Text(weeklyLine)
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle()
                .fill(DS.Palette.hairline)
                .frame(height: DS.Line.hairline)

            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                perk("Свайпы без дневного лимита")
                perk("Удаление похожих, мусора и видео")
                perk("Сжатие без ограничений")
            }
        }
        .padding(DS.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                .fill(DS.Palette.surface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                .strokeBorder(Self.gold.fill, lineWidth: DS.Line.emphasis)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityPrice)
    }

    private func perk(_ text: String) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .black))
                .foregroundStyle(DS.Swatch.keep.onFill)
                .frame(width: 22, height: 22)
                .background(Circle().fill(DS.Swatch.keep.fill))
            Text(text)
                .dsFont(DS.Typography.body)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Numbers

    private var saving: Double { reference.map(gift.saving(against:)) ?? 0 }

    /// What the same month would cost on the shorter plan: «$39.09», when it's dearer.
    private var regularMonth: String? {
        guard let reference, saving >= 0.01 else { return nil }
        return gift.format(reference.weeklyPrice * gift.period.days / 7)
    }

    /// «Это $2.99 в неделю вместо $8.99», or what the price covers.
    private var weeklyLine: String {
        if let reference, saving >= 0.01 {
            return "Это всего \(gift.weeklyPriceText) в неделю вместо \(reference.weeklyPriceText)"
        }
        return "Одна оплата за \(gift.period.duration)"
    }

    private var accessibilityPrice: String {
        var parts = ["Премиум на \(gift.period.duration) за \(gift.priceText)"]
        if let regularMonth { parts.append("вместо \(regularMonth)") }
        parts.append(weeklyLine)
        return parts.joined(separator: ", ")
    }

    // MARK: - Confetti

    @State private var pieces = ConfettiPiece.burst(count: 70)

    private var confetti: some View {
        TimelineView(.animation(paused: burstDate == nil)) { context in
            Canvas { canvas, size in
                guard let burstDate else { return }
                let time = context.date.timeIntervalSince(burstDate)
                guard time < 3.2 else { return }
                let origin = CGPoint(x: size.width / 2, y: size.height / 2 + Self.boxLift)
                for piece in pieces {
                    piece.draw(in: &canvas, from: origin, at: time)
                }
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - Choreography

    private func enter() async {
        if reduceMotion {
            boxScale = 1
            withAnimation(.easeOut(duration: 0.3)) { isOn = true }
            return
        }
        withAnimation(.easeOut(duration: 0.3)) { isOn = true }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.58).delay(0.05)) { boxScale = 1 }
        DSHaptics.shared.play(.tap)

        // Every few seconds the box hops and wiggles, asking to be opened.
        try? await Task.sleep(for: .seconds(2.2))
        while phase == .closed, !Task.isCancelled {
            for angle in [-7.0, 7, -5, 5, 0] {
                guard phase == .closed else { return }
                withAnimation(.easeInOut(duration: 0.08)) { boxTilt = angle }
                try? await Task.sleep(for: .seconds(0.085))
            }
            try? await Task.sleep(for: .seconds(2.6))
        }
    }

    private func open() async {
        guard phase == .closed else { return }
        onOpen()

        if reduceMotion {
            DSHaptics.shared.play(.save)
            withAnimation(.easeOut(duration: 0.35)) {
                phase = .revealed
                step = 4
                struck = true
            }
            onRevealed()
            return
        }

        haptics = DSHaptics.shared.play(script: Self.script)

        // Anticipation: a squash, the light gathers, the shakes grow.
        withAnimation(.easeOut(duration: 0.3)) { phase = .opening }
        withAnimation(.easeIn(duration: 1.45)) {
            glow = 1
            spin = 160
        }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) {
            boxScale = 0.9
            boxTilt = 0
            bob = 0
        }
        await pause(0.3)

        for (index, angle) in Self.shakes.enumerated() {
            withAnimation(.easeInOut(duration: 0.075)) {
                boxTilt = angle
                boxScale = 0.94 + CGFloat(index) * 0.018
            }
            await pause(index < 6 ? 0.1 : 0.08)
        }

        // Burst: the lid flies, a flash, the wave, confetti — and the emblem comes out.
        burstDate = .now
        flash = 0.4
        withAnimation(.easeOut(duration: 0.15)) {
            boxTilt = 0
            boxScale = 1.12
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
            openness = 1
            phase = .burst
        }
        await pause(0.02)
        withAnimation(.easeOut(duration: 0.6)) { flash = 0 }
        withAnimation(.easeOut(duration: 0.75)) { ringOut = true }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.62)) { emblemOut = true }
        await pause(0.45)

        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { boxGone = true }
        await pause(0.5)

        // The emblem rises to its place; the offer lands under it.
        withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { phase = .revealed }
        onRevealed()
        for index in 1...4 {
            await pause(index == 1 ? 0.2 : 0.14)
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { step = index }
            if index == 2 {
                withAnimation(.easeOut(duration: 0.35).delay(0.3)) { struck = true }
            }
        }
    }


    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }
}

// MARK: - Pieces

/// The numbers of the show, kept apart: a generic view can't store statics.
private enum GiftChoreography {
    static let boxSize: CGFloat = 210
    /// The box sits a little above the middle, where the eye lands.
    static let boxLift: CGFloat = -14

    static let twinkles: [Twinkle] = [
        Twinkle(spot: CGPoint(x: -128, y: -92), size: 18, speed: 2.1, phase: 0),
        Twinkle(spot: CGPoint(x: 134, y: -60), size: 13, speed: 2.7, phase: 1.3),
        Twinkle(spot: CGPoint(x: -150, y: 54), size: 11, speed: 3.1, phase: 2.2),
        Twinkle(spot: CGPoint(x: 118, y: 104), size: 16, speed: 2.4, phase: 0.7),
        Twinkle(spot: CGPoint(x: 22, y: -150), size: 10, speed: 3.4, phase: 1.9),
        Twinkle(spot: CGPoint(x: -40, y: 142), size: 9, speed: 2.9, phase: 2.8),
    ]

    static let shakes: [Double] = [-4, 4, -6, 6, -8, 8, -11, 11, -14, 14, -17, 17]

    /// Taps rising with the shakes, a heavy thump with a rumble at the burst, a lift as
    /// the emblem comes out, and two soft landings as the offer arrives.
    static let script: [DSHaptics.Beat] = {
        var beats: [DSHaptics.Beat] = [.tap(at: 0, intensity: 0.6, sharpness: 0.5)]
        var time = 0.3
        for index in shakes.indices {
            beats.append(.tap(at: time, intensity: 0.3 + Float(index) * 0.055, sharpness: 0.75))
            time += index < 6 ? 0.1 : 0.08
        }
        beats.append(.tap(at: time, intensity: 1, sharpness: 0.45))
        beats.append(.buzz(at: time, duration: 0.45, intensity: 0.75, sharpness: 0.15))
        beats.append(.tap(at: time + 0.25, intensity: 0.5, sharpness: 0.9))
        let land = time + 0.97
        beats.append(.tap(at: land, intensity: 0.7, sharpness: 0.6))
        beats.append(.tap(at: land + 0.34, intensity: 0.45, sharpness: 0.8))
        beats.append(.tap(at: land + 0.48, intensity: 0.6, sharpness: 0.7))
        return beats
    }()
}

private extension View {
    /// Comes up into place once `isOn`.
    func landing(_ isOn: Bool, distance: CGFloat = 18) -> some View {
        opacity(isOn ? 1 : 0)
            .offset(y: isOn ? 0 : distance)
    }
}

private struct Twinkle {
    let spot: CGPoint
    let size: CGFloat
    let speed: Double
    let phase: Double
}

/// Thin wedges fanning out from the center, like light from an open box.
private struct GiftRays: Shape {
    var count: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = max(rect.width, rect.height) / 2
        let half = Double.pi / Double(count) * 0.42
        for index in 0..<count {
            let angle = Double(index) / Double(count) * 2 * .pi
            path.move(to: center)
            path.addArc(
                center: center, radius: radius,
                startAngle: .radians(angle - half), endAngle: .radians(angle + half),
                clockwise: false
            )
            path.closeSubpath()
        }
        return path
    }
}

/// A four-pointed twinkle.
private struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let w = rect.width / 2
        let h = rect.height / 2
        let pinch: CGFloat = 0.16
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - h))
        path.addQuadCurve(to: CGPoint(x: c.x + w, y: c.y), control: CGPoint(x: c.x + w * pinch, y: c.y - h * pinch))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + h), control: CGPoint(x: c.x + w * pinch, y: c.y + h * pinch))
        path.addQuadCurve(to: CGPoint(x: c.x - w, y: c.y), control: CGPoint(x: c.x - w * pinch, y: c.y + h * pinch))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - h), control: CGPoint(x: c.x - w * pinch, y: c.y - h * pinch))
        path.closeSubpath()
        return path
    }
}

/// One scrap of the burst: flies out of the box, slows in the air, falls and fades,
/// flipping as it goes.
private struct ConfettiPiece {
    enum Kind { case strip, dot, sparkle }

    let kind: Kind
    let angle: Double
    let speed: Double
    let spin: Double
    let flip: Double
    let size: CGSize
    let color: Color

    static func burst(count: Int) -> [ConfettiPiece] {
        let colors: [Color] = [
            DS.Swatch.gold.fill, DS.Swatch.gold.fill, DS.Swatch.ocean.fill,
            DS.Swatch.sunset.fill, DS.Swatch.keep.fill, DS.Swatch.grape.fill, DS.Swatch.sky.fill,
        ]
        return (0..<count).map { index in
            let kind: Kind = index % 7 == 0 ? .sparkle : (index % 3 == 0 ? .dot : .strip)
            let size: CGSize = switch kind {
            case .strip: CGSize(width: .random(in: 6...9), height: .random(in: 12...18))
            case .dot: CGSize(width: 8, height: 8)
            case .sparkle: CGSize(width: 16, height: 16)
            }
            return ConfettiPiece(
                kind: kind,
                // Mostly upward, a fan wider than a half circle.
                angle: .random(in: (-Double.pi * 1.08)...(Double.pi * 0.08)),
                speed: .random(in: 420...1050),
                spin: .random(in: -9...9),
                flip: .random(in: 5...13),
                size: size,
                color: kind == .sparkle ? DS.Swatch.gold.fill : colors.randomElement()!
            )
        }
    }

    func draw(in canvas: inout GraphicsContext, from origin: CGPoint, at time: Double) {
        let drag = 2.6
        let travel = (1 - exp(-drag * time)) / drag
        let x = origin.x + cos(angle) * speed * travel
        let y = origin.y + sin(angle) * speed * travel + 260 * time * time
        let fade = time < 1.7 ? 1 : max(0, 1 - (time - 1.7) / 1.1)
        guard fade > 0 else { return }

        var piece = canvas
        piece.opacity = fade
        piece.translateBy(x: x, y: y)
        piece.rotate(by: .radians(spin * time))
        let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        switch kind {
        case .strip:
            piece.scaleBy(x: 1, y: max(0.15, abs(cos(flip * time))))
            piece.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
        case .dot:
            piece.fill(Path(ellipseIn: rect), with: .color(color))
        case .sparkle:
            let scale = 0.6 + 0.4 * abs(sin(flip * time * 0.5))
            piece.scaleBy(x: scale, y: scale)
            piece.fill(Sparkle().path(in: rect), with: .color(color))
        }
    }
}

#Preview("Подарок") {
    PaywallGiftStage(
        gift: .demo("$rc_monthly", .month, 999, "999 ₽"),
        reference: .demo("$rc_weekly", .week, 599, "599 ₽"),
        subtitle: "Освободите 11 ГБ и чистите без лимитов целый месяц",
        deadline: .now + 300,
        onOpen: {},
        onRevealed: {}
    ) {
        Button("Забрать за 999 ₽") {}
            .buttonStyle(.dsPrimary)
        Text("999 ₽ в месяц · Отмена в любой момент")
            .dsFont(DS.Typography.caption)
            .foregroundStyle(DS.Palette.textSecondary)
    }
    .background(DS.Palette.background.ignoresSafeArea())
    .preferredColorScheme(.dark)
}
