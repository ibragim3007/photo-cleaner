import SwiftUI

/// The intro's playhead. Advances by the frame time, capped, so a hitch (a busy main thread,
/// a cold shader) pauses the show for a beat instead of skipping the best part of it.
@MainActor
final class CleanseClock {
    private var last: Date?
    private var time = 0.0
    private var rate = 1.0

    var isFastForwarding: Bool { rate > 1 }

    /// The script time for the frame at `date`. Safe to call several times for one frame.
    func time(at date: Date) -> Double {
        if let last {
            let step = min(max(0, date.timeIntervalSince(last)), 1.0 / 24)
            time += step * rate
        }
        last = date
        return time
    }

    /// A tap during the intro: play the rest quickly rather than cut it.
    func fastForward() {
        rate = 4.5
    }

    /// Compiles the dissolve shader up front, so its first frame doesn't stall the intro.
    static func warmUp() async {
        let shader = ShaderLibrary.cleanseDissolve(
            .float(0), .float(1), .float(1), .color(.white), .color(.white)
        )
        try? await shader.compile(as: .layerEffect)
    }
}

/// The launch intro's centerpiece, drawn at `CleanseGeometry.size`: the glass box, the photos,
/// the beam and the dust. Pure function of `time`; once `isSettled` it idles with a soft glint.
struct CleanseHeroView: View {
    let time: Double
    let assets: CleanseAssets?
    /// The intro is over: the box sits clean and half empty and quietly shimmers.
    let isSettled: Bool
    /// The label above the box (only while the intro plays).
    let showsLabel: Bool

    @Environment(\.colorScheme) private var colorScheme

    private let scene = CleanseScene.shared
    private typealias G = CleanseGeometry
    private typealias S = CleanseScript

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let t = time
        let appear = CleanseMath.spring(t - S.boxIn, response: 0.6, damping: 0.8)
        let tilt = S.tilt(at: t)

        ZStack {
            box(t)
            freeSpace(t)
            CleanseFreeRoom(time: t, isSettled: isSettled)
                .position(x: G.freeRect.midX, y: G.freeRect.midY)
            sparkles(t)
        }
        .frame(width: G.width, height: G.height)
        .overlay { stage(t) }
        .overlay { glint(t) }
        .offset(x: S.shake(at: t))
        .scaleEffect(0.9 + 0.1 * appear)
        .opacity(min(1, max(0, t - S.boxIn) / 0.3))
        .rotation3DEffect(.degrees(16 * tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        .rotation3DEffect(.degrees(-11 * tilt), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .rotationEffect(.degrees(-2.5 * tilt))
        .overlay(alignment: .top) {
            CleanseLabel(time: t)
                .opacity(showsLabel ? CleanseMath.smoothstep(0.2, 0.55, t) : 0)
                .scaleEffect(showsLabel ? 1 : 0.9)
                .animation(.smooth(duration: 0.35), value: showsLabel)
                .alignmentGuide(.top) { $0[.bottom] + 64 }
        }
        .accessibilityHidden(true)
    }

    // MARK: Box

    private func box(_ t: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: G.corner, style: .continuous)
        let alarm = S.alarm(at: t)
        let calm = S.calm(at: t)
        let full = t > S.fillEnd && t < S.sweepStart + 0.4
        let pulse = full ? 0.5 + 0.5 * sin((t - S.fillEnd) * 2 * .pi * 2.4) : 0.5
        let red = DS.Palette.Tint.delete

        return shape
            .fill(DS.Palette.surface.opacity(isDark ? 0.55 : 0.78))
            .overlay { shape.fill(red.opacity(0.1 * alarm)) }
            .overlay { shape.fill(DS.Swatch.ocean.gradient.opacity(0.08 * calm)) }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(isDark ? 0.32 : 0.95), .white.opacity(isDark ? 0.05 : 0.3)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.2
                )
            }
            .overlay { shape.strokeBorder(red.opacity(0.6 * alarm * (0.55 + 0.45 * pulse)), lineWidth: 1.5) }
            .overlay { shape.strokeBorder(DS.Swatch.ocean.gradient.opacity(0.5 * calm), lineWidth: 1.2) }
            .shadow(color: DS.Palette.shadow, radius: 22, y: 12)
            .shadow(color: red.opacity(0.45 * alarm * (0.6 + 0.4 * pulse)), radius: 32)
            .shadow(color: DS.Swatch.ocean.glow.opacity((isDark ? 0.4 : 0.3) * calm), radius: 36, y: 10)
    }

    // MARK: Free space

    /// The empty top half once the keepers have settled: dashed free slots under a soft aurora.
    /// The slots fade out behind the count in the middle.
    private func freeSpace(_ t: Double) -> some View {
        Canvas { context, size in
            let free = S.freeSpace(at: t)
            guard free > 0 else { return }
            let shape = RoundedRectangle(cornerRadius: G.corner, style: .continuous).path(in: CGRect(origin: .zero, size: size))
            context.clip(to: shape)

            var aurora = context
            aurora.opacity = free
            let glows: [(CGPoint, CGFloat, Color, Double)] = [
                (CGPoint(x: size.width * 0.28, y: size.height * 0.16), size.width * 0.62, Color(hex: 0x3FC8FF), 0.26),
                (CGPoint(x: size.width * 0.78, y: size.height * 0.3), size.width * 0.5, Color(hex: 0x9A63FF), 0.2),
                (CGPoint(x: size.width * 0.5, y: size.height * 0.02), size.width * 0.55, Color(hex: 0x4F7BFF), 0.16),
            ]
            for (center, radius, color, strength) in glows {
                aurora.fill(
                    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(
                        Gradient(colors: [color.opacity(strength * (isDark ? 1.3 : 1)), color.opacity(0)]),
                        center: center, startRadius: 0, endRadius: radius
                    )
                )
            }

            for row in 0..<G.firstKeptRow {
                let start = S.settleStart + 0.3 + Double(G.firstKeptRow - 1 - row) * 0.07
                let shown = CleanseMath.smoothstep(start, start + 0.35, t)
                guard shown > 0 else { continue }
                for column in 0..<G.columns {
                    let center = G.center(column: column, row: row)
                    let fromCount = hypot(
                        (center.x - G.freeRect.midX) / 118,
                        (center.y - G.freeRect.midY) / 68
                    )
                    let clear = 0.1 + 0.9 * CleanseMath.smoothstep(0.7, 1.35, fromCount)
                    let ink = shown * clear
                    let side = G.tile * CGFloat(0.8 + 0.2 * shown) - 2
                    let rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
                    let slot = RoundedRectangle(cornerRadius: G.tileCorner, style: .continuous).path(in: rect)
                    context.fill(slot, with: .color(DS.Palette.textPrimary.opacity((isDark ? 0.03 : 0.025) * ink)))
                    context.stroke(
                        slot,
                        with: .color(DS.Palette.textTertiary.opacity((isDark ? 0.5 : 0.6) * ink)),
                        style: StrokeStyle(lineWidth: 1.1, dash: [3.5, 4])
                    )
                }
            }
        }
    }

    /// A few sparkles pop into the free space as the last row lands.
    private func sparkles(_ t: Double) -> some View {
        let spots: [(x: CGFloat, row: CGFloat, size: CGFloat)] = [(0.11, 0.35, 24), (0.88, 0.2, 15), (0.87, 2.75, 11)]
        return ZStack {
            ForEach(spots.indices, id: \.self) { i in
                let spot = spots[i]
                let pop = CleanseMath.spring(t - S.settleEnd + 0.15 - Double(i) * 0.09, response: 0.5, damping: 0.55)
                CleanseTwinkle(size: spot.size, isActive: isSettled, delay: Double(i) * 0.7)
                    .scaleEffect(max(0, pop))
                    .opacity(min(1, max(0, pop * 2)))
                    .position(
                        x: G.width * spot.x,
                        y: G.padding + G.tile / 2 + spot.row * (G.tile + G.gap)
                    )
            }
        }
        .frame(width: G.width, height: G.height)
    }

    // MARK: Glint

    /// A diagonal shine across the clean glass: once as the intro ends, then now and again.
    @ViewBuilder
    private func glint(_ t: Double) -> some View {
        let isDark = isDark
        if isSettled {
            CleanseGlint(progress: 0, isDark: isDark)
                .keyframeAnimator(initialValue: 0.0, repeating: true) { glint, progress in
                    CleanseGlint(progress: progress, isDark: isDark)
                } keyframes: { _ in
                    LinearKeyframe(0, duration: 3.6)
                    CubicKeyframe(1, duration: 1.2)
                }
        } else {
            CleanseGlint(progress: (t - S.settleEnd + 0.1) / 0.8, isDark: isDark)
        }
    }

    // MARK: Stage

    /// Everything that spills past the box: the pile, the beam and the dust.
    private func stage(_ t: Double) -> some View {
        let inset = G.stage
        return ZStack {
            if t < S.sweepEnd + 0.3 {
                junk(t)
            }
            kept(t)
            if t > S.sweepStart, t < S.sweepEnd {
                beam(t)
            }
            if t > S.sweepStart, t < S.sweepEnd + 2.2 {
                dust(t)
            }
        }
        .frame(width: G.stageSize.width, height: G.stageSize.height)
        .offset(x: (inset.trailing - inset.leading) / 2, y: (inset.bottom - inset.top) / 2)
        .allowsHitTesting(false)
    }

    private func junk(_ t: Double) -> some View {
        let front = S.front(at: t) + G.stage.top
        return Canvas { context, _ in
            guard let assets else { return }
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            var images = CleanseImages(context: context, assets: assets)
            for index in scene.junk {
                let tile = scene.tiles[index]
                guard let pose = tile.pose(at: t) else { continue }
                CleanseTilePainter.draw(tile, pose: pose, in: context, images: &images, isDark: isDark)
            }
        }
        .layerEffect(
            ShaderLibrary.cleanseDissolve(
                .float(front),
                .float(S.band),
                .float(2.4),
                .color(Color(hex: 0x6FE0FF)),
                .color(Color(hex: 0xB48CFF))
            ),
            maxSampleOffset: .zero,
            isEnabled: t > S.sweepStart - 0.05
        )
    }

    private func kept(_ t: Double) -> some View {
        Canvas { context, _ in
            guard let assets else { return }
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            var images = CleanseImages(context: context, assets: assets)
            for index in scene.kept {
                let tile = scene.tiles[index]
                guard let pose = tile.pose(at: t) else { continue }
                CleanseTilePainter.draw(tile, pose: pose, in: context, images: &images, isDark: isDark)
            }
        }
    }

    private func beam(_ t: Double) -> some View {
        let p = (t - S.sweepStart) / (S.sweepEnd - S.sweepStart)
        let strength = CleanseMath.smoothstep(0, 0.07, p) * (1 - CleanseMath.smoothstep(0.86, 1, p))
        let y = S.front(at: t)
        let cyan = Color(hex: 0x3FC8FF), blue = Color(hex: 0x4F7BFF), violet = Color(hex: 0x9A63FF)
        let isDark = isDark

        return Canvas { context, _ in
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            context.opacity = strength
            let x0: CGFloat = -26, x1 = G.width + 26

            context.drawLayer { layer in
                layer.blendMode = isDark ? .plusLighter : .normal
                // Afterglow trailing the beam: the cleaned area still shimmers.
                let trail: CGFloat = 130
                layer.fill(
                    Path(CGRect(x: x0, y: y - trail, width: x1 - x0, height: trail)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: cyan.opacity(0), location: 0),
                            .init(color: cyan.opacity(isDark ? 0.12 : 0.1), location: 0.6),
                            .init(color: blue.opacity(isDark ? 0.24 : 0.18), location: 1),
                        ]),
                        startPoint: CGPoint(x: 0, y: y - trail),
                        endPoint: CGPoint(x: 0, y: y)
                    )
                )
                // Bloom.
                var bloom = layer
                bloom.addFilter(.blur(radius: 9))
                bloom.fill(
                    Path(roundedRect: CGRect(x: x0, y: y - 5, width: x1 - x0, height: 10), cornerRadius: 5),
                    with: .linearGradient(
                        Gradient(colors: [cyan, blue, violet]),
                        startPoint: CGPoint(x: x0, y: y), endPoint: CGPoint(x: x1, y: y)
                    )
                )
                // Core.
                layer.fill(
                    Path(roundedRect: CGRect(x: x0, y: y - 1.4, width: x1 - x0, height: 2.8), cornerRadius: 1.4),
                    with: .linearGradient(
                        Gradient(colors: [cyan, .white, .white, violet]),
                        startPoint: CGPoint(x: x0, y: y), endPoint: CGPoint(x: x1, y: y)
                    )
                )
                // Fade the ends.
                layer.blendMode = .destinationIn
                layer.fill(
                    Path(CGRect(x: x0, y: y - 160, width: x1 - x0, height: 200)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.1),
                            .init(color: .black, location: 0.9),
                            .init(color: .clear, location: 1),
                        ]),
                        startPoint: CGPoint(x: x0, y: y), endPoint: CGPoint(x: x1, y: y)
                    )
                )
            }

            // Where the beam meets the glass walls, the rim catches the light.
            guard y > 0, y < G.height else { return }
            var flare = context
            flare.blendMode = isDark ? .plusLighter : .normal
            for x in [CGFloat(0), G.width] {
                let r: CGFloat = 16
                flare.fill(
                    Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                    with: .radialGradient(
                        Gradient(colors: [.white, cyan.opacity(0.6), cyan.opacity(0)]),
                        center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r
                    )
                )
            }
        }
    }

    private func dust(_ t: Double) -> some View {
        let isDark = isDark
        return Canvas { context, _ in
            guard let assets else { return }
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            context.blendMode = isDark ? .plusLighter : .normal
            for particle in scene.particles {
                guard let state = particle.state(at: t) else { continue }
                let base = scene.color(of: particle, assets: assets)
                // On a light background the photo's dark specks read as dirt: cool them to the brand sooner.
                let glow = isDark ? state.glow : 0.45 + 0.55 * state.glow
                let rgb = base + (particle.tint - base) * glow
                let color = Color(red: rgb.x, green: rgb.y, blue: rgb.z)
                let size = state.size
                let rect = CGRect(x: state.position.x - size / 2, y: state.position.y - size / 2, width: size, height: size)
                if particle.isSparkle {
                    let twinkle = 0.6 + 0.4 * sin(t * 19 + particle.swirlPhase)
                    let halo = rect.insetBy(dx: -size * 0.7, dy: -size * 0.7)
                    context.fill(
                        Path(ellipseIn: halo),
                        with: .radialGradient(
                            Gradient(colors: [color.opacity(state.opacity * 0.45), color.opacity(0)]),
                            center: state.position, startRadius: 0, endRadius: halo.width / 2
                        )
                    )
                    context.fill(DSSparkle().path(in: rect), with: .color(color.opacity(state.opacity * twinkle)))
                } else {
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: size * 0.3),
                        with: .color(color.opacity(state.opacity))
                    )
                }
            }
        }
    }
}

// MARK: - Tiles

/// Resolves each photo at most once per frame.
private struct CleanseImages {
    let context: GraphicsContext
    let assets: CleanseAssets
    private var photos: [Int: GraphicsContext.ResolvedImage] = [:]
    private var blurred: [Int: GraphicsContext.ResolvedImage] = [:]

    init(context: GraphicsContext, assets: CleanseAssets) {
        self.context = context
        self.assets = assets
    }

    mutating func photo(_ index: Int) -> GraphicsContext.ResolvedImage {
        if let image = photos[index] { return image }
        let image = context.resolve(Image(uiImage: assets.photos[index]))
        photos[index] = image
        return image
    }

    mutating func blurredPhoto(_ index: Int) -> GraphicsContext.ResolvedImage {
        if let image = blurred[index] { return image }
        let image = context.resolve(Image(uiImage: assets.blurred[index]))
        blurred[index] = image
        return image
    }
}

private enum CleanseTilePainter {
    static func draw(
        _ tile: CleanseTile,
        pose: CleanseTile.Pose,
        in parent: GraphicsContext,
        images: inout CleanseImages,
        isDark: Bool
    ) {
        var context = parent
        context.opacity = pose.opacity
        context.translateBy(x: pose.center.x, y: pose.center.y)
        context.rotate(by: .radians(pose.rotation))
        context.scaleBy(x: pose.scale, y: pose.scale)

        let side = CleanseGeometry.tile
        let rect = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
        let corner = CleanseGeometry.tileCorner
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: rect)

        // Cheap soft shadow: two offset layers instead of a blur per tile.
        let shadow = Color.black.opacity(isDark ? 0.35 : 0.1)
        context.fill(
            RoundedRectangle(cornerRadius: corner + 2, style: .continuous).path(in: rect.insetBy(dx: -2, dy: -2).offsetBy(dx: 0, dy: 4)),
            with: .color(shadow.opacity(0.5))
        )
        context.fill(
            RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: rect.offsetBy(dx: 0, dy: 1.5)),
            with: .color(shadow)
        )

        var clipped = context
        clipped.clip(to: shape)
        switch tile.look {
        case .photo(let index):
            drawPhoto(images.photo(index), tile: tile, in: rect, context: clipped)
        case .blurred(let index):
            drawPhoto(images.blurredPhoto(index), tile: tile, in: rect, context: clipped)
        case .dark(let index):
            drawPhoto(images.photo(index), tile: tile, in: rect, context: clipped)
            clipped.fill(Path(rect), with: .color(.black.opacity(0.58)))
        case .screenshot(let variant):
            drawScreenshot(variant: variant, in: rect, context: clipped)
        }
        if pose.flash > 0.01 {
            clipped.fill(Path(rect), with: .color(.white.opacity(0.7 * pose.flash)))
        }

        context.stroke(shape, with: .color(.white.opacity(isDark ? 0.22 : 0.9)), lineWidth: 1.2)
    }

    private static func drawPhoto(_ image: GraphicsContext.ResolvedImage, tile: CleanseTile, in rect: CGRect, context: GraphicsContext) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = max(rect.width / size.width, rect.height / size.height) * tile.zoom
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        let origin = CGPoint(
            x: rect.minX - (drawn.width - rect.width) * tile.anchor.x,
            y: rect.minY - (drawn.height - rect.height) * tile.anchor.y
        )
        context.draw(image, in: CGRect(origin: origin, size: drawn))
    }

    /// A fake app screen: an article, a chat or a photo grid, light or dark, in its own accent.
    private static func drawScreenshot(variant: Int, in rect: CGRect, context: GraphicsContext) {
        let s = rect.width
        let dark = CleanseScreenshot.isDark(variant)
        let bg = CleanseScreenshot.background(variant)
        let rgb = CleanseScreenshot.accent(variant)
        let accent = Color(red: rgb.x, green: rgb.y, blue: rgb.z)
        /// Text-ish grays: `level` 0 is the strongest ink.
        let ink = { (level: Double) in Color(white: dark ? 0.85 - level * 0.55 : 0.2 + level * 0.6) }
        context.fill(Path(rect), with: .color(Color(red: bg.x, green: bg.y, blue: bg.z)))

        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color, radius: CGFloat? = nil) {
            let r = CGRect(x: rect.minX + x * s, y: rect.minY + y * s, width: width * s, height: height * s)
            context.fill(Path(roundedRect: r, cornerRadius: radius ?? r.height / 2), with: .color(color))
        }

        // Status bar.
        box(0.1, 0.06, 0.18, 0.035, ink(0.6))
        box(0.74, 0.06, 0.16, 0.035, ink(0.6))

        switch CleanseScreenshot.layout(variant) {
        case .article:
            box(0.12, 0.17, 0.5, 0.075, ink(0))
            box(0.12, 0.32, 0.76, 0.26, accent.opacity(0.85), radius: s * 0.06)
            box(0.12, 0.65, 0.72, 0.045, ink(0.7))
            box(0.12, 0.74, 0.6, 0.045, ink(0.7))
            box(0.12, 0.83, 0.66, 0.045, ink(0.7))
        case .chat:
            box(0.3, 0.16, 0.4, 0.06, ink(0.2))
            let bubbles: [(x: CGFloat, w: CGFloat, mine: Bool)] = [(0.1, 0.52, false), (0.4, 0.5, true), (0.1, 0.42, false), (0.34, 0.56, true)]
            for (n, bubble) in bubbles.enumerated() {
                box(bubble.x, 0.3 + CGFloat(n) * 0.155, bubble.w, 0.11,
                    bubble.mine ? accent.opacity(0.9) : ink(0.8).opacity(dark ? 0.6 : 0.5), radius: s * 0.05)
            }
        case .gallery:
            box(0.1, 0.16, 0.42, 0.07, ink(0))
            for row in 0..<3 {
                for column in 0..<3 {
                    let k = Double((row * 3 + column + variant) % 5)
                    box(0.1 + CGFloat(column) * 0.275, 0.3 + CGFloat(row) * 0.215, 0.25, 0.19,
                        accent.opacity(0.35 + 0.13 * k), radius: s * 0.03)
                }
            }
        }
    }
}

// MARK: - Pieces

/// The status above the box: a usage ring and what's happening.
private struct CleanseLabel: View {
    let time: Double

    private enum Phase { case full, cleaning, done }

    private var phase: Phase {
        if time < CleanseScript.sweepStart + 0.15 { return .full }
        if time < CleanseScript.settleEnd - 0.1 { return .cleaning }
        return .done
    }

    private var title: String {
        switch phase {
        case .full: "Память заполнена"
        case .cleaning: "Наводим порядок…"
        case .done: "Место освобождено"
        }
    }

    var body: some View {
        let alarm = CleanseScript.alarm(at: time)
        let red = DS.Palette.Tint.delete
        HStack(spacing: DS.Spacing.xs) {
            ZStack {
                Circle()
                    .stroke(DS.Palette.textTertiary.opacity(0.35), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CleanseScript.level(at: time))
                    .stroke(
                        AngularGradient(colors: phase == .full ? DS.Swatch.delete.colors : DS.Swatch.ocean.colors, center: .center),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 18, height: 18)

            Text(title)
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(phase == .full ? red : DS.Palette.textPrimary)
                .id(phase)
                .transition(.blurReplace)
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs)
        .glassEffect(.regular.tint((phase == .full ? red : DS.Palette.accent).opacity(0.12 + 0.1 * alarm)), in: .capsule)
        .animation(.smooth(duration: 0.4), value: phase)
    }
}

/// What the cleanup won: «Место для 1 000+ новых фотографий», counted up in the free half of the box.
/// The count runs on its own clock, so it keeps going while the box glides into its slot.
private struct CleanseFreeRoom: View {
    let time: Double
    let isSettled: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var count = 0.0
    @State private var isCounted = false

    private typealias S = CleanseScript

    var body: some View {
        let glow = DS.Swatch.keep.glow.opacity((colorScheme == .dark ? 0.5 : 0.25) * (isCounted ? 1 : 0.55))

        // «Место для / 1 000+ / новых фотографий»: the number big in the middle, the words
        // around it quiet and alike, each line rising in a beat after the one above.
        VStack(spacing: -6) {
            Text("Место для")
                .modifier(Line(appear: appear(after: -0.1)))

            HStack(alignment: .firstTextBaseline, spacing: 1) {
                CleanseCountText(value: count)
                    .foregroundStyle(DS.Swatch.keep.gradient)
                Text("+")
                    .foregroundStyle(DS.Swatch.keep.glow)
                    .scaleEffect(isCounted ? 1 : 0.2, anchor: .bottomLeading)
                    .opacity(isCounted ? 1 : 0)
            }
            .font(.system(size: 58, weight: .heavy, design: .rounded))
            .tracking(-1.6)
            .monospacedDigit()
            .shadow(color: glow, radius: isCounted ? 20 : 10)
            .modifier(Rise(appear: appear(after: 0)))

            Text("новых фотографий")
                .modifier(Line(appear: appear(after: 0.1)))
        }
        .fixedSize()
        .onChange(of: time >= S.countStart, initial: true) { _, isDue in
            if isDue { startCount() }
        }
    }

    /// 0…1 fade-in of a line, `delay` seconds after the count starts.
    private func appear(after delay: Double) -> Double {
        CleanseMath.smoothstep(S.countStart - 0.05 + delay, S.countStart + 0.35 + delay, time)
    }

    /// Fades, unblurs and lifts into place.
    private struct Rise: ViewModifier {
        let appear: Double

        func body(content: Content) -> some View {
            content
                .opacity(appear)
                .blur(radius: 6 * (1 - appear))
                .offset(y: 12 * (1 - appear))
                .scaleEffect(0.94 + 0.06 * appear)
        }
    }

    /// The words around the number. A fixed size: the box is a picture, scaled as a whole.
    private struct Line: ViewModifier {
        let appear: Double

        func body(content: Content) -> some View {
            content
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .tracking(-0.2)
                .foregroundStyle(DS.Palette.textPrimary.opacity(0.88))
                .modifier(Rise(appear: appear))
        }
    }

    private func startCount() {
        guard count == 0 else { return }
        let target = Double(S.freedPhotos)
        guard !isSettled else {
            count = target
            isCounted = true
            return
        }
        withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: S.countDuration)) {
            count = target
        } completion: {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.5)) { isCounted = true }
        }
    }
}

/// A whole number that counts through every value on its way when animated: "1 000", Russian grouping.
private struct CleanseCountText: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(Int(value.rounded()).formatted(.number.locale(Locale(identifier: "ru_RU"))))
            .contentTransition(.identity)
    }
}

/// A diagonal sheen sweeping over the glass. `progress` 0…1 crosses it once; outside that it's hidden.
private struct CleanseGlint: View {
    let progress: Double
    let isDark: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let band = w * 0.55
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(isDark ? 0.16 : 0.42), location: 0.5),
                    .init(color: .white.opacity(0), location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: band, height: geo.size.height * 1.6)
            .rotationEffect(.degrees(22))
            .offset(x: -band + (w + band * 1.6) * CGFloat(progress), y: -geo.size.height * 0.3)
            .blendMode(isDark ? .plusLighter : .normal)
        }
        .opacity(progress > 0 && progress < 1 ? 1 : 0)
        .clipShape(RoundedRectangle(cornerRadius: CleanseGeometry.corner, style: .continuous))
        .allowsHitTesting(false)
    }
}

/// A brand-colored sparkle that gently twinkles once the intro is over.
private struct CleanseTwinkle: View {
    let size: CGFloat
    let isActive: Bool
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBright = false

    var body: some View {
        DSSparkle()
            .fill(DS.Swatch.ocean.gradient)
            .frame(width: size, height: size)
            .shadow(color: DS.Swatch.ocean.colors[0].opacity(0.6), radius: size * 0.3)
            .scaleEffect(isBright ? 1 : 0.78)
            .opacity(isBright ? 1 : 0.7)
            .onChange(of: isActive, initial: true) { _, active in
                guard active, !reduceMotion, !isBright else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true).delay(delay)) {
                    isBright = true
                }
            }
    }
}
