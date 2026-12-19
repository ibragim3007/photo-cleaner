import SwiftUI

/// A flat gift box with a gold ribbon and bow, drawn in code — solid fills only,
/// like the app icon. `openness` lifts the lid off: 0 closed, 1 flown away.
struct GiftBox: View {
    var size: CGFloat
    var openness: CGFloat = 0
    var paper: DS.Swatch = GiftBox.pinkPaper

    /// The wrapping paper.
    static let pinkPaper = DS.Swatch.sunset
    /// The ribbon.
    static let ribbon = DS.Swatch.gold

    var body: some View {
        let boxWidth = size * 0.74
        let boxHeight = size * 0.5
        let lidWidth = size * 0.86
        let lidHeight = size * 0.18
        let ribbonWidth = size * 0.15
        let lidLift = openness * size * 0.95
        let lidFade = 1 - min(1, max(0, openness - 0.55) * 2.4)
        let boxShape = RoundedRectangle(cornerRadius: size * 0.07, style: .continuous)
        let lidShape = RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)

        ZStack {
            // Box body.
            ZStack {
                boxShape.fill(paper.fill)
                Rectangle()
                    .fill(GiftBox.ribbon.fill)
                    .frame(width: ribbonWidth)
            }
            .frame(width: boxWidth, height: boxHeight)
            .clipShape(boxShape)
            .offset(y: size * 0.2)

            // Lid with the bow.
            ZStack {
                bow
                    .offset(y: -lidHeight * 0.5 - size * 0.08)
                ZStack {
                    lidShape.fill(paper.fill)
                    Rectangle()
                        .fill(GiftBox.ribbon.fill)
                        .frame(width: ribbonWidth)
                }
                .frame(width: lidWidth, height: lidHeight)
                .clipShape(lidShape)
            }
            // A small gap between lid and box draws the seam — no shading needed.
            .offset(y: -size * 0.165 - lidLift)
            .rotationEffect(.degrees(-28 * openness), anchor: .bottomTrailing)
            .opacity(lidFade)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Two gold loops and a knot.
    private var bow: some View {
        let loop = size * 0.26
        return ZStack {
            BowLoop()
                .fill(GiftBox.ribbon.fill)
                .frame(width: loop, height: loop * 0.72)
                .rotationEffect(.degrees(-18))
                .offset(x: -loop * 0.42)
            BowLoop()
                .fill(GiftBox.ribbon.fill)
                .frame(width: loop, height: loop * 0.72)
                .scaleEffect(x: -1)
                .rotationEffect(.degrees(18))
                .offset(x: loop * 0.42)
            Circle()
                .fill(GiftBox.ribbon.fill)
                .frame(width: size * 0.12, height: size * 0.12)
        }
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

#Preview("Gift box") {
    VStack(spacing: 40) {
        GiftBox(size: 160)
        GiftBox(size: 160, openness: 0.5)
    }
    .padding()
    .dsScreenBackground()
}
