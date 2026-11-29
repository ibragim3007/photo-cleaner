import SwiftUI

/// Soft rounded mountain. `peak` is in unit coordinates of the rect,
/// `spread` is the half-width of the base relative to rect width.
struct DSMountain: Shape {
    var peak: CGPoint
    var spread: CGFloat

    func path(in rect: CGRect) -> Path {
        let px = rect.minX + peak.x * rect.width
        let py = rect.minY + peak.y * rect.height
        let half = spread * rect.width
        let left = px - half
        let right = px + half
        let base = rect.maxY + 1

        var path = Path()
        path.move(to: CGPoint(x: left, y: base))
        path.addCurve(
            to: CGPoint(x: px, y: py),
            control1: CGPoint(x: left + half * 0.45, y: base - (base - py) * 0.55),
            control2: CGPoint(x: px - half * 0.28, y: py)
        )
        path.addCurve(
            to: CGPoint(x: right, y: base),
            control1: CGPoint(x: px + half * 0.28, y: py),
            control2: CGPoint(x: right - half * 0.45, y: base - (base - py) * 0.55)
        )
        path.closeSubpath()
        return path
    }
}

/// Four-point sparkle, as on the app icon.
struct DSSparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let pinch = 0.07
        let dx = rect.width * pinch
        let dy = rect.height * pinch

        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY), control: CGPoint(x: c.x + dx, y: c.y - dy))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: c.x + dx, y: c.y + dy))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.midY), control: CGPoint(x: c.x - dx, y: c.y + dy))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: c.x - dx, y: c.y - dy))
        path.closeSubpath()
        return path
    }
}
