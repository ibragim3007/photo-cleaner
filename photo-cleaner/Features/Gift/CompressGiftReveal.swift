import SwiftUI

/// Opening the swipe bar's prize, full screen, in the paywall gift's manner: the box flies in,
/// swells and shakes ever harder over turning rays, bursts in a flash and confetti, and three
/// compression tiles pop out of it one by one. Then «+3 сжатия» in plain words and the way
/// to spend them.
///
/// The compressions are already on the balance when this shows (`CompressGift.open()`):
/// the animation is the celebration, not the transaction.
struct CompressGiftReveal: View {
    /// «Перейти к сжатию видео».
    let onCompress: () -> Void
    /// «Позже», or the cross.
    let onClose: () -> Void

    private let count = CompressGift.size

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // The box and its light.
    @State private var isOn = false
    @State private var boxScale: CGFloat = 0.3
    @State private var boxTilt: Double = 0
    @State private var openness: CGFloat = 0
    @State private var boxGone = false
    @State private var glow: CGFloat = 0
    @State private var spin: Double = 0
    @State private var flash: Double = 0
    @State private var ringOut = false
    @State private var burstDate: Date?
    @State private var revealDate: Date?
    // What comes out.
    @State private var tilesOut = 0
    @State private var showsDetails = false
    @State private var haptics: DSHaptics.Playback?

    @State private var pieces = ConfettiPiece.burst(count: 60)
    @State private var drift = DriftDot.field(count: 22)

    private static let gold = DS.Swatch.gold
    private static let tile = DS.Swatch.grape
    private static let boxSize: CGFloat = 190
    private static let stageSide: CGFloat = 360

    /// Where each tile lands around the box's middle, and its tilt.
    private static let spots: [(x: CGFloat, y: CGFloat, angle: Double)] = [
        (-96, 10, -10), (0, -22, 0), (96, 10, 10),
    ]

    var body: some View {
        ZStack {
            DS.Palette.background.ignoresSafeArea()

            if revealDate != nil {
                drifting
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                Spacer(minLength: DS.Spacing.l)

                TimelineView(.animation(paused: reduceMotion)) { context in
                    stage(time: context.date.timeIntervalSinceReferenceDate)
                }
                .frame(height: 300)
                .overlay {
                    confetti
                        .frame(width: 900, height: 1400)
                        .allowsHitTesting(false)
                }

                details
                    .padding(.top, DS.Spacing.l)

                Spacer(minLength: DS.Spacing.l)

                buttons
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.l)
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .opacity(isOn ? 1 : 0)
        .task { await play() }
        .onDisappear { haptics?.stop() }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: - Stage

    private func stage(time: TimeInterval) -> some View {
        ZStack {
            halo(time: time)

            // The flash of the burst.
            Circle()
                .fill(Self.gold.fill)
                .frame(width: 200, height: 200)
                .scaleEffect(ringOut ? 3 : 0.5)
                .opacity(flash)

            if !boxGone {
                GiftBox(size: Self.boxSize, openness: openness, paper: Self.tile)
                    .scaleEffect(boxScale)
                    .rotationEffect(.degrees(boxTilt), anchor: .bottom)
                    .offset(y: reduceMotion ? 0 : sin(time * 1.9) * 5 * (openness > 0 ? 0 : 1))
                    .transition(.scale(scale: 0.5).combined(with: .opacity).combined(with: .offset(y: 40)))
            }

            ForEach(0..<count, id: \.self) { index in
                tile(index: index, time: time)
            }

            // The shock wave.
            Circle()
                .strokeBorder(Self.gold.fill, lineWidth: ringOut ? 1 : 10)
                .frame(width: 130, height: 130)
                .scaleEffect(ringOut ? 3.2 : 0.4)
                .opacity(burstDate != nil && !ringOut ? 0.9 : 0)
        }
        .frame(width: Self.stageSide, height: Self.stageSide)
        .accessibilityElement()
        .accessibilityLabel(Text("\(count) free compressions"))
    }

    /// One compression: a violet tile with the squeeze glyph, out of the box and floating.
    private func tile(index: Int, time: TimeInterval) -> some View {
        let spot = Self.spots[index % Self.spots.count]
        let isOut = tilesOut > index
        let float = reduceMotion || !showsDetails ? 0 : sin(time * 1.6 + Double(index) * 1.3) * 5
        return DSGlyphView(glyph: .squeeze, size: 36, weight: 0.1, color: Self.tile.onFill)
            .frame(width: 78, height: 78)
            .dsTile(Self.tile, radius: DS.Radius.l)
            // An edge of the ground keeps it apart from the rays and the box.
            .background {
                RoundedRectangle(cornerRadius: DS.Radius.l + 4, style: .continuous)
                    .fill(DS.Palette.background)
                    .padding(-4)
            }
            .rotationEffect(.degrees(isOut ? spot.angle : 0))
            .scaleEffect(isOut ? 1 : 0.3)
            .offset(x: isOut ? spot.x : 0, y: isOut ? spot.y + float : Self.boxSize * 0.15)
            .opacity(isOut ? 1 : 0)
    }

    /// Rays turning slowly behind, two flat discs and a few twinkles — brighter while it opens.
    private func halo(time: TimeInterval) -> some View {
        ZStack {
            GiftRays(count: 14)
                .fill(Self.gold.soft)
                .frame(width: 520, height: 520)
                .mask {
                    RadialGradient(colors: [.black, .black.opacity(0.5), .clear], center: .center, startRadius: 40, endRadius: 260)
                }
                .rotationEffect(.degrees(reduceMotion ? 0 : time * 7 + spin))
                .scaleEffect(1 + glow * 0.25)
                .opacity(0.75 + glow * 0.25)

            Circle()
                .fill(Self.gold.soft)
                .frame(width: 280, height: 280)
                .scaleEffect(1 + glow * 0.18 + (reduceMotion ? 0 : sin(time * 1.4) * 0.025))
            Circle()
                .fill(Self.gold.soft)
                .frame(width: 190, height: 190)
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
            .frame(width: 340, height: 340)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let twinkles: [Twinkle] = [
        Twinkle(spot: CGPoint(x: -128, y: -92), size: 18, speed: 2.1, phase: 0),
        Twinkle(spot: CGPoint(x: 134, y: -60), size: 13, speed: 2.7, phase: 1.3),
        Twinkle(spot: CGPoint(x: -150, y: 54), size: 11, speed: 3.1, phase: 2.2),
        Twinkle(spot: CGPoint(x: 118, y: 104), size: 16, speed: 2.4, phase: 0.7),
        Twinkle(spot: CGPoint(x: 22, y: -140), size: 10, speed: 3.4, phase: 1.9),
    ]

    // MARK: - Words and buttons

    private var details: some View {
        VStack(spacing: DS.Spacing.xs) {
            Text("+\(count) compressions")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .monospacedDigit()
            Text("A gift for today's cleanup. Compress any \(count) photos or videos for free. They don't expire.")
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, DS.Spacing.s)
        .opacity(showsDetails ? 1 : 0)
        .offset(y: showsDetails ? 0 : 16)
    }

    private var buttons: some View {
        VStack(spacing: DS.Spacing.xs) {
            Button {
                DSHaptics.shared.play(.tap)
                onCompress()
            } label: {
                HStack(spacing: DS.Spacing.xs) {
                    DSGlyphView(glyph: .squeeze, size: 20, weight: 0.11, color: Self.tile.onFill)
                    Text("Go to Video Compression")
                }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: Self.tile))

            Button {
                DSHaptics.shared.play(.tap)
                onClose()
            } label: {
                Text("Later")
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

    // MARK: - Confetti

    private var confetti: some View {
        TimelineView(.animation(paused: burstDate == nil)) { context in
            Canvas { canvas, size in
                guard let burstDate else { return }
                let time = context.date.timeIntervalSince(burstDate)
                guard time < 3.2 else { return }
                let origin = CGPoint(x: size.width / 2, y: size.height / 2)
                for piece in pieces {
                    piece.draw(in: &canvas, from: origin, at: time)
                }
            }
        }
        .accessibilityHidden(true)
    }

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

    private static let shakes: [Double] = [-4, 4, -6, 6, -9, 9, -12, 12, -15, 15]

    private func play() async {
        if reduceMotion {
            boxGone = true
            tilesOut = count
            revealDate = .now
            withAnimation(.easeOut(duration: 0.3)) { isOn = true }
            withAnimation(.easeOut(duration: 0.3).delay(0.2)) { showsDetails = true }
            DSHaptics.shared.play(.save)
            return
        }

        haptics = DSHaptics.shared.play(script: Self.script(tiles: count))

        // The box flies in.
        withAnimation(.easeOut(duration: 0.25)) { isOn = true }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) { boxScale = 1 }
        await pause(0.55)

        // Anticipation: the light gathers, the shakes grow.
        withAnimation(.easeIn(duration: 1.0)) {
            glow = 1
            spin = 120
        }
        for (index, angle) in Self.shakes.enumerated() {
            withAnimation(.easeInOut(duration: 0.075)) {
                boxTilt = angle
                boxScale = 0.96 + CGFloat(index) * 0.016
            }
            await pause(index < 5 ? 0.1 : 0.08)
        }

        // Burst: the lid flies off, a flash, the wave, confetti.
        burstDate = .now
        flash = 0.4
        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) {
            boxTilt = 0
            boxScale = 1.06
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { openness = 1 }
        await pause(0.02)
        withAnimation(.easeOut(duration: 0.6)) { flash = 0 }
        withAnimation(.easeOut(duration: 0.75)) { ringOut = true }
        withAnimation(.easeOut(duration: 1.2)) { glow = 0.4 }

        // The compressions pop out one by one.
        await pause(0.12)
        for index in 1...count {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { tilesOut = index }
            await pause(0.16)
        }

        // The empty box steps aside; the words land.
        await pause(0.3)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            boxGone = true
            glow = 0
        }
        revealDate = .now
        await pause(0.2)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { showsDetails = true }
    }

    /// Taps rising with the shakes, a thump with a rumble at the burst, a pop per tile,
    /// and a soft landing as the words arrive.
    private static func script(tiles: Int) -> [DSHaptics.Beat] {
        var beats: [DSHaptics.Beat] = [.tap(at: 0.05, intensity: 0.5, sharpness: 0.4)]
        var time = 0.55
        for index in shakes.indices {
            beats.append(.tap(at: time, intensity: 0.3 + Float(index) * 0.06, sharpness: 0.75))
            time += index < 5 ? 0.1 : 0.08
        }
        beats.append(.tap(at: time, intensity: 1, sharpness: 0.45))
        beats.append(.buzz(at: time, duration: 0.4, intensity: 0.75, sharpness: 0.15))
        var pop = time + 0.14
        for _ in 0..<tiles {
            beats.append(.tap(at: pop, intensity: 0.7, sharpness: 0.9))
            pop += 0.16
        }
        beats.append(.tap(at: pop + 0.5, intensity: 0.5, sharpness: 0.7))
        return beats
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }
}

extension CompressGiftReveal {
    /// From anywhere in the app: back to Home, then into «Сжатие видео».
    @MainActor
    static func openVideoCompression() {
        NotificationRouter.shared.pendingRoute = AppRoute(mode: .compressVideos)
    }
}

#Preview("Compress gift") {
    CompressGiftReveal(onCompress: {}, onClose: {})
}
