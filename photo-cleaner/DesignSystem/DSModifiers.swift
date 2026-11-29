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
                .shadow(
                    color: swatch.glow.opacity(colorScheme == .dark ? 0.35 : 0.32),
                    radius: 18, x: 0, y: 10
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            .clipShape(shape)
            .contentShape(shape)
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

                ZStack {
                    Circle()
                        .fill(Color(hex: 0x3FC8FF))
                        .frame(width: w * 0.9)
                        .offset(x: -w * 0.35, y: -w * 0.45)
                    Circle()
                        .fill(Color(hex: 0x9A63FF))
                        .frame(width: w * 0.85)
                        .offset(x: w * 0.4, y: -w * 0.35)
                    Circle()
                        .fill(Color(hex: 0x4F7BFF))
                        .frame(width: w * 0.6)
                        .offset(x: 0, y: -w * 0.2)
                }
                .blur(radius: 90)
                .opacity(colorScheme == .dark ? 0.45 : 0.30)
                .frame(width: w)
            }
        }
        .ignoresSafeArea()
    }
}
