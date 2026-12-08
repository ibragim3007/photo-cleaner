import SwiftUI
import UIKit

// MARK: - Burst

/// One-shot particle burst fired when a card is thrown.
struct SwipeBurst: Identifiable {
    struct Particle: Identifiable {
        let id: Int
        let end: CGSize
        let size: CGFloat
        let spin: Double
        let isSparkle: Bool
    }

    let id = UUID()
    let direction: SwipeDirection
    let swatch: DS.Swatch
    let particles: [Particle]

    init(direction: SwipeDirection, swatch: DS.Swatch) {
        self.direction = direction
        self.swatch = swatch
        let base: Double = switch direction {
        case .left: .pi
        case .right: 0
        case .up: -.pi / 2
        case .down: .pi / 2
        }
        particles = (0..<14).map { index in
            let angle = base + Double.random(in: -1.25...1.25)
            let distance = CGFloat.random(in: 70...180)
            return Particle(
                id: index,
                end: CGSize(width: cos(angle) * distance, height: sin(angle) * distance),
                size: .random(in: 8...22),
                spin: .random(in: -200...200),
                isSparkle: index % 3 != 0
            )
        }
    }
}

struct SwipeBurstView: View {
    let burst: SwipeBurst
    @State private var fired = false

    var body: some View {
        let swatch = burst.swatch
        ZStack {
            ForEach(burst.particles) { particle in
                Group {
                    if particle.isSparkle {
                        DSSparkle().fill(swatch.gradient)
                    } else {
                        Circle().fill(.white)
                    }
                }
                .frame(width: particle.size, height: particle.size)
                .rotationEffect(.degrees(fired ? particle.spin : 0))
                .offset(fired ? particle.end : .zero)
                .scaleEffect(fired ? 0.2 : 1)
                .opacity(fired ? 0 : 1)
            }
        }
        // No glow shadow: a shadow over moving particles is an offscreen pass every frame.
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) { fired = true }
        }
    }
}

// MARK: - Ambient palette

/// 3×3 grid of a photo's average colors (row-major, top-left first).
/// Conforms to `VectorArithmetic`, so SwiftUI can interpolate it smoothly.
/// Nonisolated: it's computed off the main thread while a card is baked.
nonisolated struct AmbientPalette: VectorArithmetic, Sendable {
    static let side = 3
    private static let count = side * side * 3

    /// r, g, b for each of the 9 cells.
    private(set) var values: [Double]

    init(values: [Double]) {
        self.values = values.count == Self.count ? values : Array(repeating: 0, count: Self.count)
    }

    /// Soft brand colors used until a photo is loaded.
    static let fallback = AmbientPalette(hexes: [
        0x3FC8FF, 0x4F7BFF, 0x9A63FF,
        0x4F9BFF, 0x6C7BFF, 0xB070FF,
        0x7F8CFF, 0x9A63FF, 0xC07BFF,
    ])

    init(hexes: [UInt32]) {
        self.init(values: hexes.flatMap { hex in
            [Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255]
        })
    }

    /// Samples the image down to 3×3 and makes the colors a bit more vivid.
    init?(image: UIImage) {
        guard let cgImage = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let side = Self.side
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var values: [Double] = []
        values.reserveCapacity(Self.count)
        for cell in 0..<(side * side) {
            values += Self.vivid(
                red: Double(pixels[cell * 4]) / 255,
                green: Double(pixels[cell * 4 + 1]) / 255,
                blue: Double(pixels[cell * 4 + 2]) / 255
            )
        }
        self.init(values: values)
    }

    func color(at index: Int) -> (red: Double, green: Double, blue: Double) {
        (values[index * 3], values[index * 3 + 1], values[index * 3 + 2])
    }

    func mixed(with other: AmbientPalette, by amount: Double) -> AmbientPalette {
        var delta = other - self
        delta.scale(by: max(0, min(1, amount)))
        return self + delta
    }

    private static func vivid(red: Double, green: Double, blue: Double) -> [Double] {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: red, green: green, blue: blue, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Leave near-greys alone so B/W photos don't get a random tint.
        let boosted = saturation < 0.06 ? saturation : min(1, saturation * 1.45 + 0.05)
        let color = UIColor(hue: hue, saturation: boosted, brightness: min(0.95, max(0.3, brightness)), alpha: 1)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &alpha)
        return [Double(r), Double(g), Double(b)]
    }

    // MARK: VectorArithmetic

    static var zero: AmbientPalette { AmbientPalette(values: Array(repeating: 0, count: count)) }

    static func + (lhs: AmbientPalette, rhs: AmbientPalette) -> AmbientPalette {
        AmbientPalette(values: zip(lhs.values, rhs.values).map(+))
    }

    static func - (lhs: AmbientPalette, rhs: AmbientPalette) -> AmbientPalette {
        AmbientPalette(values: zip(lhs.values, rhs.values).map(-))
    }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }
}

// MARK: - Ambient mesh background

/// Living background: a mesh gradient built from the photo's own 3×3 colors.
/// Animatable, so palette changes glide instead of cutting.
///
/// It only moves when something happens — the finger drags, a card leaves (the mesh
/// glides to a new `phase`), a photo loads. When idle it's a still image, so the GPU
/// does nothing instead of redrawing the whole screen 30 times a second.
struct SwipeAmbientMesh: View, Animatable {
    var palette: AmbientPalette
    /// Grows by 1 per card; each step shifts the mesh to a new pose.
    var phase: Double

    var animatableData: AnimatablePair<AmbientPalette, Double> {
        get { AnimatablePair(palette, phase) }
        set {
            palette = newValue.first
            phase = newValue.second
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MeshGradient(
            width: AmbientPalette.side,
            height: AmbientPalette.side,
            points: Self.points(at: reduceMotion ? 0 : phase * 2.6),
            colors: meshColors,
            smoothsColors: true,
            colorSpace: .perceptual
        )
        .overlay { veil }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Photo colors softened toward white (light) or near-black (dark).
    private var meshColors: [Color] {
        let isDark = colorScheme == .dark
        let target: Double = isDark ? 0.03 : 0.98
        // Dark mode leans harder toward black so the toolbar and buttons read on any photo.
        let amount: Double = isDark ? 0.68 : 0.45
        return (0..<(AmbientPalette.side * AmbientPalette.side)).map { index in
            let c = palette.color(at: index)
            func soften(_ v: Double) -> Double {
                let clamped = max(0, min(1, v))
                return clamped + (target - clamped) * amount
            }
            return Color(.sRGB, red: soften(c.red), green: soften(c.green), blue: soften(c.blue))
        }
    }

    /// Edges fade into the base background so the toolbar and buttons stay legible.
    private var veil: some View {
        let base = DS.Palette.background
        let isDark = colorScheme == .dark
        return LinearGradient(
            stops: [
                .init(color: base.opacity(isDark ? 0.85 : 0.6), location: 0),
                .init(color: base.opacity(isDark ? 0.15 : 0), location: isDark ? 0.3 : 0.25),
                .init(color: base.opacity(isDark ? 0.15 : 0), location: isDark ? 0.7 : 0.75),
                .init(color: base.opacity(isDark ? 0.8 : 0.5), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Inner mesh points drift on slow, out-of-phase sine waves.
    private static func points(at time: Double) -> [SIMD2<Float>] {
        func wave(_ speed: Double, _ phase: Double, _ amplitude: Double) -> Float {
            Float(amplitude * sin(time * speed + phase))
        }
        func point(_ x: Float, _ y: Float) -> SIMD2<Float> { SIMD2(x, y) }

        return [
            point(0, 0), point(0.5 + wave(0.21, 0, 0.14), 0), point(1, 0),
            point(0, 0.5 + wave(0.17, 1, 0.12)),
            point(0.5 + wave(0.23, 2, 0.16), 0.5 + wave(0.19, 3, 0.16)),
            point(1, 0.5 + wave(0.15, 4, 0.12)),
            point(0, 1), point(0.5 + wave(0.2, 5, 0.14), 1), point(1, 1),
        ]
    }
}
