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

    /// Staggered entrance animation. `index` sets the delay order.
    func dsAppear(index: Int = 0) -> some View {
        modifier(DSAppearModifier(index: index))
    }

}

