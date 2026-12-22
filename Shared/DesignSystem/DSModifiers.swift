import SwiftUI

// MARK: - Surface

/// Neutral card: flat surface fill and a 1pt hairline border. No shadow.
private struct DSSurfaceModifier: ViewModifier {
    let radius: CGFloat
    let fill: Color

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
            .contentShape(shape)
    }
}

// MARK: - Tile

/// Solid swatch tile: one flat color, clipped to a continuous rounded rectangle.
private struct DSTileModifier: ViewModifier {
    let swatch: DS.Swatch
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(swatch.fill))
            .clipShape(shape)
            .contentShape(shape)
    }
}

// MARK: - Entrance

/// Fade + slight rise on first appearance. Respects Reduce Motion.
private struct DSAppearModifier: ViewModifier {
    let index: Int
    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible || reduceMotion ? 0 : 12)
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

    /// Wraps the view in a solid swatch-colored tile.
    func dsTile(_ swatch: DS.Swatch, radius: CGFloat = DS.Radius.xl) -> some View {
        modifier(DSTileModifier(swatch: swatch, radius: radius))
    }

    /// Standard flat screen background.
    func dsScreenBackground() -> some View {
        background(DS.Palette.background.ignoresSafeArea())
    }

    /// Bottom actions on a solid screen-colored ground: content fades out just above them
    /// and never shows between or under the buttons.
    func dsBottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        let bar = bar()
        return safeAreaInset(edge: .bottom) {
            bar
                .frame(maxWidth: .infinity)
                .background {
                    DS.Palette.background
                        .overlay(alignment: .top) {
                            LinearGradient(
                                colors: [DS.Palette.background.opacity(0), DS.Palette.background],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: DS.Spacing.xl)
                            .offset(y: -DS.Spacing.xl)
                            .allowsHitTesting(false)
                        }
                        .ignoresSafeArea(edges: .bottom)
                }
        }
    }

    /// Staggered entrance animation. `index` sets the delay order.
    func dsAppear(index: Int = 0) -> some View {
        modifier(DSAppearModifier(index: index))
    }

}


// MARK: - Shine

/// A soft diagonal light band that sweeps across its frame, then rests — the one
/// exception to the flat style, kept for the single thing a screen wants noticed.
/// Place it in an overlay and clip to the host shape. Still under Reduce Motion.
struct DSShine: View {
    /// Sweep time, then rest time, in seconds.
    var sweep: Double = 1.1
    var rest: Double = 2.2

    private static let tilt: Double = 18

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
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
