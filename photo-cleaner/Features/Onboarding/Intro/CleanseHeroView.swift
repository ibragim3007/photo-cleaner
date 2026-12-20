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
            .float(0), .float(1), .float(1), .color(DS.Palette.accent), .color(DS.Palette.accentInk)
        )
        try? await shader.compile(as: .layerEffect)
    }
}

/// The launch intro's centerpiece, drawn at `CleanseGeometry.size`: the box, the photos,
/// the beam and the dust. Pure function of `time`. Flat: solid grounds, one brand line.
struct CleanseHeroView: View {
    let time: Double
    let assets: CleanseAssets?
    /// The intro is over: the box sits clean and half empty.
    let isSettled: Bool
    /// The label above the box (only while the intro plays).
    let showsLabel: Bool

    private let scene = CleanseScene.shared
    private typealias G = CleanseGeometry
    private typealias S = CleanseScript

    var body: some View {
        let t = time
        let appear = CleanseMath.spring(t - S.boxIn, response: 0.6, damping: 0.8)
        let tilt = S.tilt(at: t)

        ZStack {
            box(t)
            freeSpace(t)
            CleanseFreeRoom(time: t, isSettled: isSettled)
                .position(x: G.freeRect.midX, y: G.freeRect.midY)
        }
        .frame(width: G.width, height: G.height)
        .overlay { stage(t) }
        .offset(x: S.shake(at: t))
        .scaleEffect(0.9 + 0.1 * appear)
        .opacity(min(1, max(0, t - S.boxIn) / 0.3))
        // The messy pile leans a little and straightens up as it's cleaned.
        .rotationEffect(.degrees(-3 * tilt))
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

    /// A flat card. Its border turns red while it's full and brand blue once it's clean.
    private func box(_ t: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: G.corner, style: .continuous)
        let alarm = S.alarm(at: t)
        let calm = S.calm(at: t)
        let full = t > S.fillEnd && t < S.sweepStart + 0.4
        let pulse = full ? 0.5 + 0.5 * sin((t - S.fillEnd) * 2 * .pi * 2.4) : 0.5

        return shape
            .fill(DS.Palette.surface)
            .overlay { shape.fill(DS.Swatch.delete.soft.opacity(alarm)) }
            .overlay { shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline) }
            .overlay {
                shape.strokeBorder(
                    DS.Swatch.delete.ink.opacity(alarm * (0.6 + 0.4 * pulse)),
                    lineWidth: DS.Line.emphasis
                )
            }
            .overlay { shape.strokeBorder(DS.Palette.accent.opacity(calm), lineWidth: DS.Line.emphasis) }
    }

    // MARK: Free space

    /// The empty top half once the keepers have settled: dashed free slots.
    /// The slots fade out behind the count in the middle.
    private func freeSpace(_ t: Double) -> some View {
        Canvas { context, size in
            let free = S.freeSpace(at: t)
            guard free > 0 else { return }
            let shape = RoundedRectangle(cornerRadius: G.corner, style: .continuous).path(in: CGRect(origin: .zero, size: size))
            context.clip(to: shape)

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
                    context.stroke(
                        slot,
                        with: .color(DS.Palette.stroke.opacity(ink)),
                        style: StrokeStyle(lineWidth: 1.1, dash: [3.5, 4])
                    )
                }
            }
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
        let surface = DS.Palette.surface
        return Canvas { context, _ in
            guard let assets else { return }
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            var images = CleanseImages(context: context, assets: assets)
            for index in scene.junk {
                let tile = scene.tiles[index]
                guard let pose = tile.pose(at: t) else { continue }
                CleanseTilePainter.draw(tile, pose: pose, in: context, images: &images, border: surface)
            }
        }
        .layerEffect(
            ShaderLibrary.cleanseDissolve(
                .float(front),
                .float(S.band),
                .float(2.4),
                .color(DS.Palette.accent),
                .color(DS.Palette.accentInk)
            ),
            maxSampleOffset: .zero,
            isEnabled: t > S.sweepStart - 0.05
        )
    }

    private func kept(_ t: Double) -> some View {
        let surface = DS.Palette.surface
        return Canvas { context, _ in
            guard let assets else { return }
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            var images = CleanseImages(context: context, assets: assets)
            for index in scene.kept {
                let tile = scene.tiles[index]
                guard let pose = tile.pose(at: t) else { continue }
                CleanseTilePainter.draw(tile, pose: pose, in: context, images: &images, border: surface)
            }
        }
    }

    /// The sweep: one solid brand-blue line across the box.
    private func beam(_ t: Double) -> some View {
        let p = (t - S.sweepStart) / (S.sweepEnd - S.sweepStart)
        let strength = CleanseMath.smoothstep(0, 0.07, p) * (1 - CleanseMath.smoothstep(0.86, 1, p))
        let y = S.front(at: t)
        let accent = DS.Palette.accent

        return Canvas { context, _ in
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            context.opacity = strength
            let x0: CGFloat = -14, x1 = G.width + 14
            context.fill(
                Path(roundedRect: CGRect(x: x0, y: y - 2, width: x1 - x0, height: 4), cornerRadius: 2),
                with: .color(accent)
            )
        }
    }

    /// The junk crumbles into specks that turn from the photo's color to the brand blue.
    private func dust(_ t: Double) -> some View {
        let accent = DS.Palette.accent
        return Canvas { context, _ in
            guard let assets else { return }
            context.translateBy(x: G.stage.leading, y: G.stage.top)
            for particle in scene.particles {
                guard let state = particle.state(at: t) else { continue }
                let base = scene.color(of: particle, assets: assets)
                let photo = Color(red: base.x, green: base.y, blue: base.z)
                let size = state.size
                let rect = CGRect(x: state.position.x - size / 2, y: state.position.y - size / 2, width: size, height: size)
                let speck = particle.isSparkle
                    ? Path(ellipseIn: rect)
                    : Path(roundedRect: rect, cornerRadius: size * 0.3)
                let blue = 0.45 + 0.55 * state.glow
                context.fill(speck, with: .color(photo.opacity(state.opacity * (1 - blue))))
                context.fill(speck, with: .color(accent.opacity(state.opacity * blue)))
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
        border: Color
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
            clipped.fill(Path(rect), with: .color(border.opacity(0.6 * pose.flash)))
        }

        // A thin ground-colored frame keeps overlapping photos apart.
        context.stroke(shape, with: .color(border), lineWidth: 1.5)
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
        case .full: String(localized: "Storage full")
        case .cleaning: String(localized: "Cleaning up…")
        case .done: String(localized: "Space freed up")
        }
    }

    var body: some View {
        let tint = phase == .full ? DS.Swatch.delete.ink : DS.Palette.accentInk
        HStack(spacing: DS.Spacing.xs) {
            ZStack {
                Circle()
                    .stroke(DS.Palette.surfaceMuted, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CleanseScript.level(at: time))
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 18, height: 18)

            Text(title)
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(phase == .full ? tint : DS.Palette.textPrimary)
                .id(phase)
                .transition(.opacity)
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs)
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        .animation(.smooth(duration: 0.4), value: phase)
    }
}

/// What the cleanup won: «Место для 1 000+ новых фотографий», counted up in the free half of the box.
/// The count runs on its own clock, so it keeps going while the box glides into its slot.
private struct CleanseFreeRoom: View {
    let time: Double
    let isSettled: Bool

    @State private var count = 0.0
    @State private var isCounted = false

    private typealias S = CleanseScript

    var body: some View {
        // «Место для / 1 000+ / новых фотографий»: the number big in the middle, the words
        // around it quiet and alike, each line rising in a beat after the one above.
        VStack(spacing: -6) {
            Text("Room for")
                .modifier(Line(appear: appear(after: -0.1)))

            HStack(alignment: .firstTextBaseline, spacing: 1) {
                CleanseCountText(value: count)
                Text("+")
                    .scaleEffect(isCounted ? 1 : 0.2, anchor: .bottomLeading)
                    .opacity(isCounted ? 1 : 0)
            }
            .font(.system(size: 58, weight: .heavy, design: .rounded))
            .tracking(-1.6)
            .monospacedDigit()
            .foregroundStyle(DS.Palette.accentInk)
            .modifier(Rise(appear: appear(after: 0)))

            Text("new photos")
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

    /// Fades and lifts into place.
    private struct Rise: ViewModifier {
        let appear: Double

        func body(content: Content) -> some View {
            content
                .opacity(appear)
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
                .foregroundStyle(DS.Palette.textSecondary)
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
        Text(Int(value.rounded()).formatted(.number.locale(DS.Format.locale)))
            .contentTransition(.identity)
    }
}
