import SwiftUI

/// A glossy gift box with a gold ribbon and bow, drawn in code.
/// `openness` lifts the lid off: 0 closed, 1 flown away.
struct GiftBox: View {
    var size: CGFloat
    var openness: CGFloat = 0
    var paper: DS.Swatch = GiftBox.pinkPaper

    /// Pink → violet wrapping paper.
    static let pinkPaper = DS.Swatch(colors: [Color(hex: 0xFF7AA8), Color(hex: 0xE9487F), Color(hex: 0x8B4BFF)])
    /// The ribbon.
    static let ribbon = DS.Swatch(colors: [Color(hex: 0xFFF1A8), Color(hex: 0xFFD25E), Color(hex: 0xFFA238)])

    var body: some View {
        let boxWidth = size * 0.78
        let boxHeight = size * 0.5
        let lidWidth = size * 0.88
        let lidHeight = size * 0.17
        let ribbonWidth = size * 0.15
        let lidLift = openness * size * 0.95
        let lidFade = 1 - min(1, max(0, openness - 0.55) * 2.4)

        ZStack {
            // Box body.
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.07, style: .continuous)
                    .fill(paper.gradient)
                // Inner shade under the lid line.
                LinearGradient(colors: [.black.opacity(0.22), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.22))
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.07, style: .continuous))
                Rectangle()
                    .fill(GiftBox.ribbon.gradient)
                    .frame(width: ribbonWidth)
                    .overlay { ribbonSheen }
                // Glass sheen on the left.
                LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .leading, endPoint: .init(x: 0.45, y: 0.5))
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.07, style: .continuous))
            }
            .frame(width: boxWidth, height: boxHeight)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.07, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.07, style: .continuous)
                    .strokeBorder(.white.opacity(0.35), lineWidth: max(1, size * 0.008))
            }
            .offset(y: size * 0.2)

            // Lid with the bow.
            ZStack {
                bow
                    .offset(y: -lidHeight * 0.5 - size * 0.08)
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)
                        .fill(LinearGradient(
                            colors: [paper.colors.first ?? .pink, paper.colors.dropFirst().first ?? .pink],
                            startPoint: .top, endPoint: .bottom
                        ))
                    Rectangle()
                        .fill(GiftBox.ribbon.gradient)
                        .frame(width: ribbonWidth)
                        .overlay { ribbonSheen }
                    LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center)
                }
                .frame(width: lidWidth, height: lidHeight)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.05, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)
                        .strokeBorder(.white.opacity(0.45), lineWidth: max(1, size * 0.008))
                }
                .shadow(color: .black.opacity(0.18), radius: size * 0.03, y: size * 0.02)
            }
            .offset(y: -size * 0.13 - lidLift)
            .rotationEffect(.degrees(-28 * openness), anchor: .bottomTrailing)
            .opacity(lidFade)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var ribbonSheen: some View {
        LinearGradient(colors: [.white.opacity(0.5), .clear, .white.opacity(0.15)], startPoint: .leading, endPoint: .trailing)
    }

    /// Two gold loops and a knot.
    private var bow: some View {
        let loop = size * 0.26
        return ZStack {
            BowLoop()
                .fill(GiftBox.ribbon.gradient)
                .overlay { BowLoop().stroke(.white.opacity(0.5), lineWidth: max(1, size * 0.01)) }
                .frame(width: loop, height: loop * 0.72)
                .rotationEffect(.degrees(-18))
                .offset(x: -loop * 0.42)
            BowLoop()
                .fill(GiftBox.ribbon.gradient)
                .overlay { BowLoop().stroke(.white.opacity(0.5), lineWidth: max(1, size * 0.01)) }
                .frame(width: loop, height: loop * 0.72)
                .scaleEffect(x: -1)
                .rotationEffect(.degrees(18))
                .offset(x: loop * 0.42)
            Circle()
                .fill(GiftBox.ribbon.gradient)
                .overlay { Circle().strokeBorder(.white.opacity(0.55), lineWidth: max(1, size * 0.01)) }
                .frame(width: size * 0.12, height: size * 0.12)
        }
        .dsGlow(color: Color(hex: 0xFF8F3D).opacity(0.4), radius: size * 0.03, y: size * 0.01)
    }
}

/// One loop of the bow: a teardrop lying on its side, the point at the knot (trailing edge).
private struct BowLoop: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let knot = CGPoint(x: rect.maxX, y: rect.midY)
        path.move(to: knot)
        path.addCurve(
            to: CGPoint(x: rect.minX + rect.width * 0.05, y: rect.minY + rect.height * 0.2),
            control1: CGPoint(x: rect.maxX - rect.width * 0.25, y: rect.minY - rect.height * 0.15),
            control2: CGPoint(x: rect.minX + rect.width * 0.25, y: rect.minY - rect.height * 0.05)
        )
        path.addCurve(
            to: CGPoint(x: rect.minX + rect.width * 0.05, y: rect.maxY - rect.height * 0.2),
            control1: CGPoint(x: rect.minX - rect.width * 0.08, y: rect.minY + rect.height * 0.45),
            control2: CGPoint(x: rect.minX - rect.width * 0.08, y: rect.maxY - rect.height * 0.45)
        )
        path.addCurve(
            to: knot,
            control1: CGPoint(x: rect.minX + rect.width * 0.25, y: rect.maxY + rect.height * 0.05),
            control2: CGPoint(x: rect.maxX - rect.width * 0.25, y: rect.maxY + rect.height * 0.15)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Light rays

/// Soft rays turning slowly behind a reveal, fading out from the center.
struct GiftRays: View {
    var color: Color = .white
    var count = 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60) * 6
            Canvas { canvas, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = max(size.width, size.height)
                let half = Double.pi / Double(count) * 0.42
                for index in 0..<count {
                    let angle = Double(index) / Double(count) * 2 * .pi + turn * .pi / 180
                    var ray = Path()
                    ray.move(to: center)
                    ray.addLine(to: CGPoint(x: center.x + cos(angle - half) * radius, y: center.y + sin(angle - half) * radius))
                    ray.addLine(to: CGPoint(x: center.x + cos(angle + half) * radius, y: center.y + sin(angle + half) * radius))
                    ray.closeSubpath()
                    canvas.fill(ray, with: .color(color))
                }
            }
        }
        .mask {
            RadialGradient(colors: [.white, .white.opacity(0.4), .clear], center: .center, startRadius: 0, endRadius: 220)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Confetti

/// A one-shot burst of confetti from the center, then falling. Stateless: every particle's
/// path comes from its seed and the time since `start`.
struct GiftConfetti: View {
    let start: Date
    var colors: [Color] = GiftConfetti.palette
    var count = 90
    var duration: TimeInterval = 2.8

    static let palette = [
        Color(hex: 0xFFD25E), Color(hex: 0xFF7AA8), Color(hex: 0x8B4BFF),
        Color(hex: 0x52E5B9), Color(hex: 0x37A2FF), .white,
    ]

    private struct Particle {
        let angle: Double
        let speed: Double
        let spin: Double
        let size: CGFloat
        let shape: Int
        let color: Int
        let wobble: Double
    }

    private let particles: [Particle]

    init(start: Date, colors: [Color] = GiftConfetti.palette, count: Int = 90, duration: TimeInterval = 2.8) {
        self.start = start
        self.colors = colors
        self.count = count
        self.duration = duration
        var generator = SeededGenerator(seed: 7)
        particles = (0..<count).map { _ in
            Particle(
                angle: Double.random(in: 0..<(2 * .pi), using: &generator),
                speed: Double.random(in: 260...720, using: &generator),
                spin: Double.random(in: -9...9, using: &generator),
                size: CGFloat.random(in: 6...12, using: &generator),
                shape: Int.random(in: 0..<3, using: &generator),
                color: Int.random(in: 0..<colors.count, using: &generator),
                wobble: Double.random(in: 0..<(2 * .pi), using: &generator)
            )
        }
    }

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            Canvas { canvas, size in
                guard t >= 0, t <= duration else { return }
                let center = CGPoint(x: size.width / 2, y: size.height * 0.36)
                let gravity = 900.0
                let drag = 2.2
                for particle in particles {
                    // Velocity decays with drag; gravity pulls down the whole time.
                    let travel = particle.speed * (1 - exp(-drag * t)) / drag
                    let x = center.x + cos(particle.angle) * travel + sin(t * 4 + particle.wobble) * 10
                    let y = center.y + sin(particle.angle) * travel * 0.8 + 0.5 * gravity * t * t * 0.55
                    let fade = t > duration - 0.7 ? max(0, (duration - t) / 0.7) : 1
                    var piece = canvas
                    piece.opacity = fade
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(particle.spin * t))
                    // A paper flip: the piece narrows and widens as it turns.
                    piece.scaleBy(x: abs(cos(t * 5 + particle.wobble)) * 0.8 + 0.2, y: 1)
                    let s = particle.size
                    let rect = CGRect(x: -s / 2, y: -s / 4, width: s, height: s / 2)
                    let path: Path = switch particle.shape {
                    case 0: Path(roundedRect: rect, cornerRadius: 1.5)
                    case 1: Path(ellipseIn: CGRect(x: -s / 3, y: -s / 3, width: s * 0.66, height: s * 0.66))
                    default: DSSparkle().path(in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
                    }
                    piece.fill(path, with: .color(colors[particle.color]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Deterministic randomness, so confetti looks the same on every redraw.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

#Preview("Gift box") {
    VStack(spacing: 40) {
        GiftBox(size: 160)
        GiftBox(size: 160, openness: 0.5)
    }
    .padding()
    .background(Color(hex: 0x1A1030))
}
