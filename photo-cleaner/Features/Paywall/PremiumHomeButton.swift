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

/// Free users' way to the paywall: an amber drop that oozes out of the screen's
/// top-leading corner — from under the status bar and past the screen edge —
/// and carries the Premium label in its lobe.
///
/// Built not to fade into the background:
/// - every time Home appears, the drop crawls out of the corner and wobbles like jelly;
/// - while on screen its edge sways slowly, like a liquid;
/// - its words change (see `PremiumHook`), the gem twists and a light runs across;
/// - the light comes back every few seconds — once, softly;
/// - after a limit runs out it breathes with a warm glow.
/// Reduce Motion keeps it still and just fades it in.
struct PremiumHomeButton: View {
    let hook: PremiumHook
    /// Gem and text, or just the gem when the header is tight.
    var isCompact = false
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOut = false
    @State private var outAt = Date.distantPast
    @State private var sweptAt = Date.distantPast
    @State private var twist = 0
    @State private var breathes = false
    /// The label's top on screen: grows when Home is pulled down.
    @State private var labelTop: CGFloat = 0

    private static let swatch = DS.Swatch.amber
    /// Pause between idle light sweeps.
    private static let sweepEvery: Duration = .seconds(9)
    private static let sweepDuration: TimeInterval = 0.85

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
            // Behind the button, not inside it: a press squeezes the label, the drop stays put.
            .background { drop }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { labelTop = $0 }
            .animation(DS.Motion.standard, value: hook)
            // Hidden up in the corner, then out it crawls.
            .offset(
                x: isOut || reduceMotion ? 0 : -110,
                y: isOut || reduceMotion ? 0 : -120
            )
            .opacity(isOut ? 1 : 0)
            .accessibilityLabel("Премиум")
            .accessibilityValue(hook == .premium ? "" : hook.title)
            .accessibilityHint("Открывает Премиум")
            .task { await play() }
            .onDisappear {
                // Gone for a mode — next time Home shows, the drop crawls out again.
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { isOut = false }
            }
            .onChange(of: hook) { celebrate() }
            .onChange(of: hook.isUrgent) { breathe() }
            .onAppear { breathe() }
    }

    // MARK: Label

    private var label: some View {
        HStack(spacing: 6) {
            gem
            if !isCompact {
                Text(hook.title)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(DS.Palette.textOnColor)
                    .shadow(color: Self.swatch.glow.opacity(0.5), radius: 1, y: 0.5)
                    .lineLimit(1)
                    .id(hook)
                    .transition(.push(from: .bottom))
            }
        }
        .padding(.leading, isCompact ? DS.Spacing.xs : 10)
        .padding(.trailing, isCompact ? DS.Spacing.xs : DS.Spacing.s)
        .frame(minWidth: 34, minHeight: 34)
        .contentShape(.rect)
        .fixedSize()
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

    // MARK: Drop

    /// The label's frame comes in through the geometry reader; the drop grows from it
    /// up and to the left, past the screen corner — the scroll view clips the rest.
    /// Its tip, below and right of the label, is peeled up like a paper corner: a hint that it presses.
    private var drop: some View {
        GeometryReader { geo in
            let label = geo.size
            // Pull Home down and the drop stretches with it, still reaching the top of the screen.
            let reach = max(PremiumDrop.minReach, labelTop + PremiumDrop.minReach * 0.4)
            let size = CGSize(
                width: label.width + PremiumDrop.bleed + PremiumDrop.lobe.width,
                height: label.height + reach + PremiumDrop.lobe.height
            )
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { context in
                let now = context.date
                let outline = PremiumDrop(label: label, wobble: reduceMotion ? nil : wobble(at: now))
                    .path(in: CGRect(origin: .zero, size: size))
                let peel = PremiumDrop.Peel(outline: outline, size: size, depth: peelDepth(at: now))
                ZStack {
                    // The lifted corner's shadow on the background, where the corner used to lie.
                    peel.corner
                        .fill(Self.swatch.glow.opacity(0.4))
                        .blur(radius: 4)
                        .offset(x: 2, y: 3)

                    Group {
                        peel.body.fill(fill(label: label, size: size))
                        shine(at: now, label: label, size: size)
                            .mask(peel.body)
                    }
                    .shadow(
                        color: Self.swatch.glow.opacity(breathes ? 0.6 : 0.32),
                        radius: breathes ? 16 : 10,
                        y: breathes ? 4 : 6
                    )

                    peel.body.stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.55), .white.opacity(0.08)],
                            startPoint: UnitPoint(x: 0.5, y: 1 - (label.height + 30) / size.height),
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )

                    // The underside of the corner, folded back over the drop.
                    peel.flap
                        .fill(backside(peel, size: size))
                        .shadow(color: Color(hex: 0xB4480F).opacity(0.45), radius: 2.5, x: -1.5, y: 2)
                    peel.flap
                        .stroke(.white.opacity(0.7), lineWidth: 0.75)
                }
                .frame(width: size.width, height: size.height)
                .contentShape(peel.body)
            }
            .frame(width: size.width, height: size.height)
            .offset(x: -PremiumDrop.bleed, y: -reach)
            .onTapGesture(perform: action)
        }
        .accessibilityHidden(true)
    }

    /// Paper's back: pale cream at the fold, warming to honey at the tip.
    private func backside(_ peel: PremiumDrop.Peel, size: CGSize) -> LinearGradient {
        func unit(_ point: CGPoint) -> UnitPoint {
            UnitPoint(x: point.x / max(1, size.width), y: point.y / max(1, size.height))
        }
        return LinearGradient(
            colors: [Color(hex: 0xFFF4DA), Color(hex: 0xFFD27A), Color(hex: 0xFFB547)],
            startPoint: unit(peel.foldMid),
            endPoint: unit(peel.tip)
        )
    }

    /// How far the corner is peeled: it lifts with a little flutter once the drop has arrived,
    /// then keeps drifting a touch, like paper in a draft.
    private func peelDepth(at now: Date) -> CGFloat {
        let rest = PremiumDrop.peelDepth
        guard !reduceMotion else { return rest }
        let since = now.timeIntervalSince(outAt) - 0.35
        guard since > 0 else { return 0 }
        let lift = 1 - exp(-since * 5) * cos(since * 11)
        let drift = sin(now.timeIntervalSinceReferenceDate * 1.4) * 1.4
        return rest * CGFloat(lift) + CGFloat(drift)
    }

    /// Honey around the label, deepening to orange at its lower edge.
    private func fill(label: CGSize, size: CGSize) -> LinearGradient {
        let labelTop = 1 - (label.height + PremiumDrop.lobe.height) / size.height
        return LinearGradient(
            colors: Self.swatch.colors,
            startPoint: UnitPoint(x: 0.35, y: labelTop - 0.25),
            endPoint: .bottomTrailing
        )
    }

    /// How hard the edge sways: a big jelly wobble right after the drop arrives, settling into a slow drift.
    private func wobble(at now: Date) -> PremiumDrop.Wobble {
        let t = now.timeIntervalSinceReferenceDate
        let sinceOut = now.timeIntervalSince(outAt)
        let jelly = sinceOut >= 0 ? 6 * exp(-sinceOut * 2.2) : 0
        return PremiumDrop.Wobble(time: t, amplitude: 1.8 + jelly)
    }

    /// One diagonal band of light across the label's part of the drop.
    private func shine(at now: Date, label: CGSize, size: CGSize) -> some View {
        let progress = now.timeIntervalSince(sweptAt) / Self.sweepDuration
        let band: CGFloat = max(28, label.width * 0.5)
        let from = size.width - PremiumDrop.lobe.width - label.width - band * 1.4
        let to = size.width + band * 0.4
        let eased = progress * progress * (3 - 2 * progress)
        return Rectangle()
            .fill(LinearGradient(
                colors: [.white.opacity(0), .white.opacity(0.6), .white.opacity(0)],
                startPoint: .leading,
                endPoint: .trailing
            ))
            .frame(width: band, height: label.height + 60)
            .rotationEffect(.degrees(20))
            .position(
                x: from + (to - from) * eased,
                y: size.height - PremiumDrop.lobe.height - label.height / 2
            )
            .opacity(progress > 0 && progress < 1 ? 1 : 0)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    // MARK: Motion

    /// Each time Home shows up: the drop crawls out, then a twist and a sweep,
    /// then a quiet sweep now and then.
    private func play() async {
        guard !reduceMotion else {
            withAnimation(.easeOut(duration: 0.3)) { isOut = true }
            return
        }
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        outAt = .now
        withAnimation(.spring(response: 0.7, dampingFraction: 0.55)) { isOut = true }
        DSHaptics.shared.play(.tap)
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        celebrate()
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.sweepEvery)
            guard !Task.isCancelled else { return }
            sweptAt = .now
        }
    }

    private func celebrate() {
        guard !reduceMotion else { return }
        twist += 1
        sweptAt = .now
    }

    private func breathe() {
        guard hook.isUrgent, !reduceMotion else {
            withAnimation(DS.Motion.standard) { breathes = false }
            return
        }
        withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { breathes = true }
    }
}

/// The drop's outline. Its frame is the label plus `bleed` up and to the left
/// (past the status bar and the screen edge) and `lobe` around the label's other two sides.
///
///      ┌────────────╮          ← far above the screen
///      │            │
///      │            ╰╮         ← a little neck under the status bar
///      │   ┌───────┐ ╲
///      │   │ label │  )        ← the lobe hugs the label
///      ╰~~~└───────┘_╱         ← a lazy wave back to the screen edge
struct PremiumDrop: Shape {
    struct Wobble {
        var time: TimeInterval
        var amplitude: CGFloat

        func at(_ speed: Double, _ phase: Double) -> CGFloat {
            CGFloat(sin(time * speed + phase)) * amplitude
        }
    }

    /// How far it reaches left of the label: past the screen edge.
    static let bleed: CGFloat = 44
    /// How far it reaches above the label at least: past the status bar. More when Home is pulled down.
    static let minReach: CGFloat = 200
    /// How far the lobe swells past the label on the right and below.
    static let lobe = CGSize(width: 16, height: 13)
    /// How deep the tip is peeled, measured along the diagonal from the frame's corner.
    static let peelDepth: CGFloat = 27

    let label: CGSize
    var wobble: Wobble?

    /// The outline cut along a 45° fold near the frame's bottom-trailing corner:
    /// what stays, what lifts, and the lifted part folded back over the rest.
    struct Peel {
        let body: Path
        /// The part that lifted — its old place, for the shadow.
        let corner: Path
        /// The lifted part mirrored over the fold.
        let flap: Path
        /// Middle of the fold and the flap's far tip, for its gradient.
        let foldMid: CGPoint
        let tip: CGPoint

        init(outline: Path, size: CGSize, depth: CGFloat) {
            // The fold is the line x + y = k; its far side, toward the corner, peels.
            let k = size.width + size.height - max(0, depth)
            var beyond = Path()
            beyond.move(to: CGPoint(x: k + 400, y: -400))
            beyond.addLine(to: CGPoint(x: -400, y: k + 400))
            beyond.addLine(to: CGPoint(x: k + 400, y: k + 400))
            beyond.closeSubpath()

            body = outline.subtracting(beyond)
            corner = outline.intersection(beyond)
            // Mirror over x + y = k: (x, y) → (k − y, k − x).
            flap = corner.applying(CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: k, ty: k))

            // The corner's middle, dropped onto the fold line.
            let lifted = corner.boundingRect
            let off = (lifted.midX + lifted.midY - k) / 2
            foldMid = CGPoint(x: lifted.midX - off, y: lifted.midY - off)
            let flapBox = flap.boundingRect
            tip = CGPoint(x: flapBox.minX, y: flapBox.minY)
        }
    }

    func path(in rect: CGRect) -> Path {
        let w = { (speed: Double, phase: Double) in wobble?.at(speed, phase) ?? 0 }
        let width = rect.width, height = rect.height
        let labelRight = width - Self.lobe.width
        let labelTop = height - Self.lobe.height - label.height
        let labelLeft = labelRight - label.width

        // Narrower up top, so even mid-wobble it keeps clear of the Dynamic Island.
        let top = CGPoint(x: labelRight - 40 + w(0.9, 0.4) * 0.5, y: 0)
        let neck = CGPoint(x: labelRight - 16 + w(1.3, 1.1) * 0.7, y: labelTop - 14)
        let bulge = CGPoint(x: width + w(1.7, 2.3), y: labelTop + label.height * 0.55)
        let bottom = CGPoint(x: labelRight - 10, y: height + w(1.1, 0.7) * 0.8)
        let dip = CGPoint(x: labelLeft + 4 + w(0.8, 3.0), y: height - 12 + w(1.5, 1.9))
        let edge = CGPoint(x: 0, y: height - 2)

        var path = Path()
        path.move(to: .zero)
        path.addLine(to: top)
        path.addCurve(
            to: neck,
            control1: CGPoint(x: top.x, y: neck.y - 70),
            control2: CGPoint(x: neck.x, y: neck.y - 22)
        )
        path.addCurve(
            to: bulge,
            control1: CGPoint(x: neck.x, y: neck.y + 12),
            control2: CGPoint(x: bulge.x, y: labelTop - 2)
        )
        path.addCurve(
            to: bottom,
            control1: CGPoint(x: bulge.x, y: height - 4),
            control2: CGPoint(x: bottom.x + 10, y: bottom.y)
        )
        path.addCurve(
            to: dip,
            control1: CGPoint(x: bottom.x - 34, y: bottom.y),
            control2: CGPoint(x: dip.x + 34, y: dip.y)
        )
        path.addCurve(
            to: edge,
            control1: CGPoint(x: dip.x - 28, y: dip.y),
            control2: CGPoint(x: edge.x + 24, y: edge.y)
        )
        path.closeSubpath()
        return path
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

#Preview("Premium drop") {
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
