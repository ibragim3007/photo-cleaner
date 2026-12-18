import SwiftUI

// MARK: - Surface

/// Neutral card background: surface fill, 1px hairline border, soft shadow.
private struct DSSurfaceModifier: ViewModifier {
    let radius: CGFloat
    let fill: Color
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape
                    .fill(fill)
                    .shadow(color: DS.Palette.shadow, radius: 18, x: 0, y: 8)
            }
            .overlay {
                shape.strokeBorder(DS.Palette.hairline, lineWidth: 1 / displayScale)
            }
            .contentShape(shape)
    }
}

// MARK: - Glossy

/// Signature look: vivid gradient, top sheen, light rim and a colored glow.
private struct DSGlossyModifier: ViewModifier {
    let swatch: DS.Swatch
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(swatch.gradient)

                    // The light theme is flat: no bloom, no sheen, no glow.
                    if colorScheme == .dark {
                    // Soft light bloom in the top-leading corner.
                    GeometryReader { geo in
                        Circle()
                            .fill(.white.opacity(0.28))
                            .frame(width: geo.size.width * 0.9)
                            .blur(radius: 40)
                            .offset(x: -geo.size.width * 0.35, y: -geo.size.width * 0.45)
                    }
                    .clipShape(shape)

                    // Glass sheen on the upper half.
                    shape.fill(
                        LinearGradient(
                            colors: [.white.opacity(0.22), .white.opacity(0)],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                    }
                }
                .dsGlow(color: swatch.glow.opacity(0.35), radius: 18, x: 0, y: 10)
            }
            .overlay {
                if colorScheme == .dark {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.55), .white.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            // Light theme: a neutral lift instead of the colored glow (outside the clip).
            .background {
                if colorScheme == .light {
                    shape.fill(DS.Palette.surface).shadow(color: DS.Palette.shadow, radius: 14, x: 0, y: 6)
                }
            }
    }
}

// MARK: - Glow

private struct DSGlowModifier: ViewModifier {
    let color: Color
    let radius: CGFloat
    let x: CGFloat
    let y: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.shadow(color: colorScheme == .dark ? color : .clear, radius: radius, x: x, y: y)
    }
}

// MARK: - Entrance

/// Fade + slight rise and scale on first appearance. Respects Reduce Motion.
private struct DSAppearModifier: ViewModifier {
    let index: Int
    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible || reduceMotion ? 0 : 18)
            .scaleEffect(isVisible || reduceMotion ? 1 : 0.96)
            .onAppear {
                guard !isVisible else { return }
                withAnimation(DS.Motion.entrance.delay(Double(index) * DS.Motion.stagger)) {
                    isVisible = true
                }
            }
    }
}

extension View {
    /// Wraps the view in a neutral design-system card surface.
    func dsSurface(radius: CGFloat = DS.Radius.l, fill: Color = DS.Palette.surface) -> some View {
        modifier(DSSurfaceModifier(radius: radius, fill: fill))
    }

    /// Wraps the view in the signature glossy gradient tile.
    func dsGlossy(_ swatch: DS.Swatch, radius: CGFloat = DS.Radius.xl) -> some View {
        modifier(DSGlossyModifier(swatch: swatch, radius: radius))
    }

    /// Standard screen background with the brand aurora glow.
    func dsScreenBackground() -> some View {
        background(DSAuroraBackground())
    }

    /// Colored glow under the view — dark theme only; the light theme stays flat.
    func dsGlow(color: Color, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        modifier(DSGlowModifier(color: color, radius: radius, x: x, y: y))
    }

    /// Staggered entrance animation. `index` sets the delay order.
    func dsAppear(index: Int = 0) -> some View {
        modifier(DSAppearModifier(index: index))
    }
}

// MARK: - Background

/// Neutral background with a soft brand-colored glow at the top.
struct DSAuroraBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .top) {
                DS.Palette.background

                if colorScheme == .dark {
                ZStack {
                    Circle()
                        .fill(Color(hex: 0x3FC8FF))
                        .frame(width: w * 0.9)
                        .offset(x: -w * 0.35, y: -w * 0.45)
                    Circle()
                        .fill(Color(hex: 0x2E8BFF))
                        .frame(width: w * 0.85)
                        .offset(x: w * 0.4, y: -w * 0.35)
                    Circle()
                        .fill(Color(hex: 0x4F7BFF))
                        .frame(width: w * 0.6)
                        .offset(x: 0, y: -w * 0.2)
                }
                .blur(radius: 90)
                .opacity(0.45)
                .frame(width: w)
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Shine

/// A soft diagonal light band that sweeps across its frame, then rests.
/// Place it in an overlay and clip to the host shape. Still under Reduce Motion.
struct DSShine: View {
    /// Sweep time, then rest time, in seconds.
    var sweep: Double = 1.1
    var rest: Double = 2.2

    private static let tilt: Double = 18

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if reduceMotion || colorScheme == .light {
            Color.clear
        } else {
            TimelineView(.animation) { context in
                let period = sweep + rest
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
                let progress = min(1, t / sweep)
                // Ease in-out so the band glides rather than ticks.
                let eased = progress * progress * (3 - 2 * progress)
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let band = w * 0.38
                    // The tilted band is far taller than its host, so its ends never
                    // show: only the soft vertical stripe crosses the shape.
                    let lean = h * tan(Self.tilt * .pi / 180) / 2
                    let travel = band + lean
                    LinearGradient(
                        colors: [.white.opacity(0), .white.opacity(0.38), .white.opacity(0)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: band, height: h * 3 + band * 2)
                    .rotationEffect(.degrees(Self.tilt))
                    .position(x: -travel + (w + travel * 2) * eased, y: h / 2)
                }
                .clipped()
            }
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
