import SwiftUI

/// The gift month that follows a closed paywall, in two acts.
///
/// 1. **Closed** — one box in the middle of the screen, slowly turning rays behind it, and
///    «Открыть подарок». Nothing else to read.
/// 2. **Opening** (~3.3 s) — the box swells and shakes ever harder, bursts in confetti, the lid
///    pops off to one side and a gold Premium emblem peeks out. The open box rises to the top
///    with its light, and the offer lands under it: «Поздравляем!», then one card — the saving
///    on its corner, the minutes left in big tiles, the price on a dark plate. One button.
///    The haptics follow every beat; a few scraps of confetti keep drifting down.
///
/// The purchase itself stays with `PaywallView`: it hands over the footer (the button) and
/// starts the countdown once the offer is on screen (`onRevealed`).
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
    /// The buy button and its notes.
    @ViewBuilder let footer: () -> Footer

    private enum Phase: Int, Comparable {
        case closed, opening, burst, revealed
        static func < (a: Phase, b: Phase) -> Bool { a.rawValue < b.rawValue }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var phase = Phase.closed
    // The box.
    @State private var boxScale: CGFloat = 0.6
    @State private var boxTilt: Double = 0
    @State private var openness: CGFloat = 0
    @State private var bob: CGFloat = 1
    // Around it.
    @State private var isOn = false
    @State private var glow: CGFloat = 0
    @State private var spin: Double = 0
    @State private var flash: Double = 0
    @State private var ringOut = false
    @State private var burstDate: Date?
    @State private var revealDate: Date?
    // What comes out.
    @State private var emblemOut = false
    /// The open box sits in the offer's header and scrolls with it.
    @State private var docked = false
    @State private var step = 0
    @State private var struck = false
    @State private var haptics: DSHaptics.Playback?

    @State private var pieces = ConfettiPiece.burst(count: 70)
    @State private var drift = DriftDot.field(count: 26)

    private typealias Layout = GiftChoreography

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if phase == .revealed {
                    drifting
                        .frame(width: geo.size.width, height: geo.size.height)
                        .allowsHitTesting(false)
                }

                if !docked {
                    TimelineView(.animation(paused: reduceMotion)) { context in
                        stage(time: context.date.timeIntervalSinceReferenceDate)
                            .scaleEffect(phase == .revealed ? Layout.dockedScale : 1)
                            .position(
                                x: geo.size.width / 2,
                                y: phase == .revealed ? Layout.dockY : geo.size.height / 2 + Layout.boxLift
                            )
                    }
                }

                if phase < .opening {
                    closedChrome
                        .frame(width: geo.size.width, height: geo.size.height)
                        .transition(.opacity.combined(with: .offset(y: 16)))
                }

                if phase == .revealed {
                    offer
                        .frame(width: geo.size.width, height: geo.size.height)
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

    /// Light, flash, the box (with what's inside) and the shock wave, around the box's middle.
    private func stage(time: TimeInterval) -> some View {
        ZStack {
            halo(time: time)

            // The flash of the burst: a disc of light spreading from behind the box.
            Circle()
                .fill(Layout.gold.fill)
                .frame(width: 220, height: 220)
                .scaleEffect(ringOut ? 3.2 : 0.5)
                .opacity(flash)

            prize(time: time)

            // The shock wave of the burst.
            Circle()
                .strokeBorder(Layout.gold.fill, lineWidth: ringOut ? 1 : 10)
                .frame(width: 140, height: 140)
                .scaleEffect(ringOut ? 3.4 : 0.4)
                .opacity(phase >= .burst && !ringOut ? 0.9 : 0)
        }
        .frame(width: Layout.stageSide, height: Layout.stageSide)
    }

    /// The box, and the emblem rising out of it: in front of the lid, behind the box's front.
    private func prize(time: TimeInterval) -> some View {
        let box = GiftBox(size: Layout.boxSize, openness: openness, paper: Layout.paper)
        return ZStack {
            box
            emblem
                // An edge of the ground keeps it apart from the gold ribbon behind and below.
                .background {
                    RoundedRectangle(cornerRadius: DS.Radius.xl + 5, style: .continuous)
                        .fill(DS.Palette.background)
                        .padding(-5)
                }
                .rotationEffect(.degrees(emblemOut ? -8 : 0))
                .scaleEffect(emblemOut ? 1 : 0.45)
                .offset(x: emblemOut ? -6 : 0, y: emblemOut ? -Layout.boxSize * 0.22 : Layout.boxSize * 0.19)
                .opacity(emblemOut ? 1 : 0)
            // The box's front again, over the emblem's lower edge.
            box.mask(alignment: .top) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: Layout.boxSize * 0.45)
                    Color.black
                }
            }
        }
        .scaleEffect(boxScale)
        .rotationEffect(.degrees(boxTilt), anchor: .bottom)
        .offset(y: reduceMotion ? 0 : sin(time * 1.9) * 7 * bob)
        .contentShape(Rectangle())
        .onTapGesture { Task { await open() } }
        .accessibilityElement()
        .accessibilityLabel(phase == .closed ? Text("Gift") : Text("Opened gift: Premium"))
        .accessibilityHint(phase == .closed ? Text("Open") : Text(verbatim: ""))
        .accessibilityAddTraits(phase == .closed ? .isButton : [])
    }

    /// Rays turning slowly behind the box, two flat discs and a few twinkles. Brighter and
    /// faster while it opens.
    private func halo(time: TimeInterval) -> some View {
        ZStack {
            GiftRays(count: 14)
                .fill(Layout.gold.soft)
                .frame(width: 560, height: 560)
                .mask {
                    RadialGradient(colors: [.black, .black.opacity(0.5), .clear], center: .center, startRadius: 40, endRadius: 280)
                }
                .rotationEffect(.degrees(reduceMotion ? 0 : time * 7 + spin))
                .scaleEffect(1 + glow * 0.25)
                .opacity(0.75 + glow * 0.25)

            Circle()
                .fill(Layout.gold.soft)
                .frame(width: 300, height: 300)
                .scaleEffect(1 + glow * 0.18 + (reduceMotion ? 0 : sin(time * 1.4) * 0.025))
            Circle()
                .fill(Layout.gold.soft)
                .frame(width: 200, height: 200)
                .scaleEffect(1 + glow * 0.3)

            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for twinkle in Layout.twinkles {
                    let pulse = reduceMotion ? 0.8 : (sin(time * twinkle.speed + twinkle.phase) + 1) / 2
                    let point = CGPoint(
                        x: center.x + twinkle.spot.x * (1 + glow * 0.3),
                        y: center.y + twinkle.spot.y * (1 + glow * 0.3)
                    )
                    let side = twinkle.size * (0.55 + pulse * 0.45)
                    context.opacity = 0.25 + pulse * 0.75
                    context.fill(
                        Sparkle().path(in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)),
                        with: .color(Layout.gold.fill)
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
        DSGlyphView(glyph: .gem, size: 50, weight: 0.085, color: Layout.gold.onFill)
            .frame(width: 96, height: 96)
            .dsTile(Layout.gold, radius: DS.Radius.xl)
            .accessibilityHidden(true)
    }

    // MARK: - Closed

    private var closedChrome: some View {
        VStack(spacing: 0) {
            VStack(spacing: DS.Spacing.xs) {
                Text("A gift for you")
                    .dsFont(DS.Typography.display)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Open it while it's here")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .padding(.top, DS.Spacing.xl)

            Spacer()

            Button {
                Task { await open() }
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    Image(systemName: "gift.fill")
                        .font(.system(size: 17, weight: .bold))
                    Text("Open the Gift")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: Layout.gold))
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.s)
        }
    }

    // MARK: - The offer

    private var offer: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    // Where the open box comes to rest.
                    Color.clear
                        .frame(height: Layout.slotHeight)
                        .overlay(alignment: .top) {
                            if docked {
                                TimelineView(.animation(paused: reduceMotion)) { context in
                                    stage(time: context.date.timeIntervalSinceReferenceDate)
                                        .scaleEffect(Layout.dockedScale)
                                        .offset(y: Layout.dockY - Layout.stageSide / 2)
                                }
                            }
                        }

                    VStack(spacing: DS.Spacing.xs) {
                        Text("Congratulations!")
                            .dsFont(DS.Typography.display)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(unlockLine)
                            .dsFont(DS.Typography.callout)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, DS.Spacing.s)
                    .landing(step >= 1)

                    offerCard
                        .padding(.top, DS.Spacing.xl)
                        .landing(step >= 2)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()

            VStack(spacing: DS.Spacing.s) {
                footer()
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.s)
            .landing(step >= 3, distance: 30)
            .allowsHitTesting(step >= 3)
        }
    }

    /// «Вы открыли скидку 67% на месяц Премиум. Освободите 11 ГБ и чистите без лимитов».
    private var unlockLine: String {
        let opened = saving >= 0.01
            ? String(localized: "You unlocked \(percentOff) off a month of Premium.")
            : String(localized: "You unlocked a month of Premium.")
        return "\(opened) \(subtitle)"
    }

    /// The saving on the corner, the time left, the price: three things, top to bottom.
    private var offerCard: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
        return VStack(spacing: DS.Spacing.m) {
            Text("Special Offer")
                .dsFont(DS.Typography.cardTitle)
                .foregroundStyle(DS.Palette.textPrimary)

            GiftCountdownTiles(deadline: deadline)

            pricePlate
                .padding(.top, DS.Spacing.xxs)
        }
        .padding(.top, DS.Spacing.l)
        .padding(.bottom, DS.Spacing.l)
        .padding(.horizontal, DS.Spacing.m)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                shape.fill(DS.Palette.surface)
                // A soft hill under the numbers.
                Ellipse()
                    .fill(DS.Palette.accentSoft)
                    .frame(width: 640, height: 300)
                    .offset(y: 150)
            }
            .clipShape(shape)
        }
        .overlay(alignment: .topLeading) {
            if saving >= 0.01 {
                GiftCornerRibbon(text: DS.Format.reduction(saving))
                    .scaleEffect(struck ? 1 : 0.4, anchor: .topLeading)
                    .opacity(struck ? 1 : 0)
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityPrice)
    }

    /// «$12.99 в месяц» big, and under it the price it replaces and what a week comes to.
    private var pricePlate: some View {
        VStack(spacing: DS.Spacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(gift.priceText)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .tracking(-0.6)
                    .monospacedDigit()
                Text(gift.period.billingSuffix)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            HStack(spacing: 6) {
                if let regularMonth {
                    Text(regularMonth)
                        .overlay {
                            Capsule()
                                .fill(DS.Swatch.delete.fill)
                                .frame(height: 2)
                                .scaleEffect(x: struck ? 1 : 0, anchor: .leading)
                        }
                    Text("·")
                }
                Text("\(gift.weeklyPriceText) per week")
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .opacity(0.72)
        }
        .foregroundStyle(DS.Palette.background)
        .padding(.vertical, DS.Spacing.s)
        .padding(.horizontal, DS.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(DS.Palette.textPrimary)
        )
    }

    // MARK: - Numbers

    private var saving: Double { reference.map(gift.saving(against:)) ?? 0 }

    /// «67%».
    private var percentOff: String { "\(Int((saving * 100).rounded()))%" }

    /// What the same month would cost on the shorter plan: «$39.09», when it's dearer.
    private var regularMonth: String? {
        guard let reference, saving >= 0.01 else { return nil }
        return gift.format(reference.weeklyPrice * gift.period.days / 7)
    }

    private var accessibilityPrice: String {
        var parts = [String(localized: "Special offer: Premium for \(gift.priceText) \(gift.period.billingSuffix)")]
        if let regularMonth { parts.append(String(localized: "instead of \(regularMonth)")) }
        if saving >= 0.01 { parts.append(String(localized: "\(percentOff) off")) }
        parts.append(String(localized: "\(gift.weeklyPriceText) per week"))
        return parts.joined(separator: ", ")
    }

    // MARK: - Confetti

    private var confetti: some View {
        TimelineView(.animation(paused: burstDate == nil)) { context in
            Canvas { canvas, size in
                guard let burstDate else { return }
                let time = context.date.timeIntervalSince(burstDate)
                guard time < 3.2 else { return }
                let origin = CGPoint(x: size.width / 2, y: size.height / 2 + Layout.boxLift)
                for piece in pieces {
                    piece.draw(in: &canvas, from: origin, at: time)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Soft dots falling slowly behind the offer, for as long as it's up.
    private var drifting: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            Canvas { canvas, size in
                let time = revealDate.map { context.date.timeIntervalSince($0) } ?? 0
                let appear = min(1, time / 1.2)
                for dot in drift {
                    dot.draw(in: &canvas, size: size, at: reduceMotion ? 0 : time, alpha: appear)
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
            openness = Layout.restingOpenness
            emblemOut = true
            bob = 0
            boxTilt = 0
            revealDate = .now
            withAnimation(.easeOut(duration: 0.35)) {
                phase = .revealed
                docked = true
                step = 3
                struck = true
            }
            onRevealed()
            return
        }

        haptics = DSHaptics.shared.play(script: Layout.script)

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

        for (index, angle) in Layout.shakes.enumerated() {
            withAnimation(.easeInOut(duration: 0.075)) {
                boxTilt = angle
                boxScale = 0.94 + CGFloat(index) * 0.018
            }
            await pause(index < 6 ? 0.1 : 0.08)
        }

        // Burst: the lid pops off to one side, a flash, the wave, confetti — and the emblem
        // rises out of the box.
        burstDate = .now
        flash = 0.4
        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) {
            boxTilt = 0
            boxScale = 1.06
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.5)) {
            openness = Layout.restingOpenness
            phase = .burst
        }
        await pause(0.02)
        withAnimation(.easeOut(duration: 0.6)) { flash = 0 }
        withAnimation(.easeOut(duration: 0.75)) { ringOut = true }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.08)) { emblemOut = true }
        withAnimation(.easeOut(duration: 1.2)) { glow = 0.4 }
        await pause(0.85)

        // The open box rises to the top; the offer lands under it.
        revealDate = .now
        withAnimation(.spring(response: 0.75, dampingFraction: 0.84)) {
            phase = .revealed
            boxScale = 1
            glow = 0
        }
        onRevealed()
        for index in 1...3 {
            await pause(index == 1 ? 0.3 : 0.16)
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { step = index }
            if index == 2 {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.62).delay(0.3)) { struck = true }
            }
        }
        // Settled: the box moves into the header, where it scrolls with the offer.
        await pause(0.5)
        docked = true
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }
}

// MARK: - Pieces

/// The numbers of the show, kept apart: a generic view can't store statics.
private enum GiftChoreography {
    static let paper = DS.Swatch.ocean
    static let gold = DS.Swatch.gold

    static let boxSize: CGFloat = 210
    /// The box sits a little above the middle, where the eye lands.
    static let boxLift: CGFloat = -14
    /// The light, the box and the wave are laid out on a square this wide, around the box.
    static let stageSide: CGFloat = 400
    /// How far the lid stays off once the box is open: up and tilted, still in view.
    static let restingOpenness: CGFloat = 0.42

    /// The open box in the offer's header: its size, and where its middle sits from the top.
    /// The open box reaches ~0.83 × its size above the middle (bow on the lifted lid) and
    /// ~0.45 × below.
    static let dockedScale: CGFloat = 0.64
    static let dockY: CGFloat = DS.Spacing.s + boxSize * 0.83 * dockedScale
    static let slotHeight: CGFloat = dockY + boxSize * 0.45 * dockedScale + DS.Spacing.xl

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

struct Twinkle {
    let spot: CGPoint
    let size: CGFloat
    let speed: Double
    let phase: Double
}

/// Thin wedges fanning out from the center, like light from an open box.
struct GiftRays: Shape {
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
struct Sparkle: Shape {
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
struct ConfettiPiece {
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


/// «59:59» in two big tiles, minutes and seconds, each split like a flip clock. Red in the
/// last minute.
private struct GiftCountdownTiles: View {
    let deadline: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = deadline == .distantFuture ? Int(PaywallSchedule.giftLifetime.components.seconds) : max(0, Int(deadline.timeIntervalSince(context.date).rounded(.up)))
            let urgent = left < 60
            HStack(alignment: .top, spacing: DS.Spacing.xs) {
                tile(left / 60, label: "min", urgent: urgent)
                Text(":")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(DS.Palette.textTertiary)
                    .frame(height: 76)
                tile(left % 60, label: "sec", urgent: urgent)
            }
            .animation(DS.Motion.standard, value: left)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Offer expires in \(left / 60) min \(left % 60) sec")
        }
    }

    private func tile(_ value: Int, label: LocalizedStringKey, urgent: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
        return VStack(spacing: DS.Spacing.xxs) {
            Text(String(format: "%02d", value))
                .font(.system(size: 42, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(urgent ? DS.Swatch.delete.ink : DS.Palette.textPrimary)
                .contentTransition(.numericText(countsDown: true))
                .frame(width: 84, height: 76)
                .background(shape.fill(DS.Palette.surfaceMuted))
                .overlay {
                    // The flip-clock seam.
                    Rectangle()
                        .fill(DS.Palette.surface)
                        .frame(height: 2)
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(urgent ? DS.Swatch.delete.fill : DS.Palette.hairline, lineWidth: urgent ? DS.Line.emphasis : DS.Line.hairline) }
            Text(label)
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }
}

/// The saving, across the card's top-left corner.
private struct GiftCornerRibbon: View {
    let text: String
    var side: CGFloat = 84

    var body: some View {
        ZStack {
            CornerTriangle()
                .fill(DS.Swatch.sunset.fill)
            Text(text)
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DS.Swatch.sunset.onFill)
                .rotationEffect(.degrees(-45))
                .offset(x: -side * 0.17, y: -side * 0.17)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The top-left half of a square.
private struct CornerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// One soft dot drifting down behind the offer, swaying a little, coming back from the top.
struct DriftDot {
    let x: CGFloat
    let start: CGFloat
    let speed: CGFloat
    let sway: CGFloat
    let radius: CGFloat
    let color: Color

    static func field(count: Int) -> [DriftDot] {
        let colors: [Color] = [
            DS.Swatch.gold.fill, DS.Swatch.ocean.fill, DS.Swatch.keep.fill,
            DS.Swatch.sunset.fill, DS.Swatch.sky.fill, DS.Swatch.grape.fill,
        ]
        return (0..<count).map { _ in
            DriftDot(
                x: .random(in: 0...1),
                start: .random(in: 0...1),
                speed: .random(in: 14...38),
                sway: .random(in: 4...14),
                radius: .random(in: 3...6.5),
                color: colors.randomElement()!
            )
        }
    }

    func draw(in canvas: inout GraphicsContext, size: CGSize, at time: Double, alpha: Double) {
        let span = size.height + 40
        let y = (start * span + speed * CGFloat(time)).truncatingRemainder(dividingBy: span) - 20
        let x = x * size.width + sin(CGFloat(time) * 0.9 + start * 10) * sway
        var dot = canvas
        dot.opacity = 0.45 * alpha
        dot.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
    }
}

#Preview("Подарок") {
    PaywallGiftStage(
        gift: .demo("$rc_monthly", .month, 999, "999 ₽"),
        reference: .demo("$rc_weekly", .week, 599, "599 ₽"),
        subtitle: "Free up 11 GB and clean without limits.",
        deadline: .now + 3600,
        onOpen: {},
        onRevealed: {}
    ) {
        Button {} label: { Text(verbatim: "Claim for $9.99") }
            .buttonStyle(.dsPrimary)
    }
    .background(DS.Palette.background.ignoresSafeArea())
    .preferredColorScheme(.dark)
}
