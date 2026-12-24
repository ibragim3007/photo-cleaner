import SwiftUI

/// Hand-drawn line icons for places where SF Symbols feel generic.
/// Every glyph is drawn in a unit square and stroked with round caps, so it
/// scales cleanly from 16 to 64 pt and matches the soft brand shapes.
enum DSGlyph: CaseIterable {
    /// Cut diamond — "no quality loss".
    case gem
    /// Arrows squeezing a frame — "smaller file".
    case squeeze
    /// Corner brackets around a play mark — resolution / frame size.
    case frame
    /// Chip with pins — codec.
    case chip
    /// Shield with a check — originals stay safe.
    case shield
    /// Four-point sparkle — already optimal.
    case sparkle
    /// Feather — light file.
    case feather
    /// Speaker with sound waves — video sound on.
    case soundOn
    /// Speaker with a cross — video muted.
    case soundOff
    /// Core, ring and a dotted halo — Live Photo motion.
    case live
    /// 3×3 grid with the middle cell marked — "stays in the same place".
    case gridSpot
    /// Two stacked frames — exact copies of one photo.
    case copies
    /// Phone with an island and a home bar — keep the app open.
    case phone
    /// Eight-tooth gear with a hub — settings.
    case gear
    /// Page with a folded corner and text lines — legal documents.
    case document
    /// Soft five-point star — rate the app.
    case star
    /// Bin with a lid and two ribs — delete.
    case trash
    /// Frame split by a divider with a round handle — before / after.
    case compare
    /// 2×2 rounded tiles — the grid view of a mode.
    case grid
    /// Tilted card between two outward chevrons — the swipe view of a mode.
    case cards
    /// Padlock with a keyhole — the vault, "hide".
    case lock
    /// Padlock with the shackle swung open — the vault is open.
    case unlock
    /// Arrow rising out of a tray — back to the photo library.
    case restore
    /// Open ring with an arrowhead turning back — start a pass over from the beginning.
    case restart
    /// Three soft dots in a row — «more actions».
    case more
    /// Arrow rising out of an open tray — share.
    case share
    /// Cup with two handles on a stand — the photo tournament.
    case trophy
}

/// A `DSGlyph` stroked with any style.
struct DSGlyphView<Style: ShapeStyle>: View {
    let glyph: DSGlyph
    var size: CGFloat = 22
    /// Stroke width as a share of `size`.
    var weight: CGFloat = 0.085
    let style: Style

    var body: some View {
        DSGlyphShape(glyph: glyph)
            .stroke(style, style: StrokeStyle(lineWidth: max(1.4, size * weight), lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension DSGlyphView where Style == Color {
    init(glyph: DSGlyph, size: CGFloat = 22, weight: CGFloat = 0.085, color: Color = DS.Palette.textPrimary) {
        self.init(glyph: glyph, size: size, weight: weight, style: color)
    }
}

/// Glyph in the swatch's `ink` on its `soft` rounded square — the custom-icon twin of `DSIconBadge`.
struct DSGlyphBadge: View {
    let glyph: DSGlyph
    var swatch: DS.Swatch = .ocean
    var size: CGFloat = DS.Size.iconBadge

    var body: some View {
        DSGlyphView(glyph: glyph, size: size * 0.5, color: swatch.ink)
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .fill(swatch.soft)
            }
    }
}

struct DSGlyphShape: Shape {
    let glyph: DSGlyph

    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        func polyline(_ points: [CGPoint], closed: Bool = false) -> Path {
            var path = Path()
            path.addLines(points)
            if closed { path.closeSubpath() }
            return path
        }

        var path = Path()
        switch glyph {
        case .gem:
            path.addPath(polyline([p(0.28, 0.16), p(0.72, 0.16), p(0.92, 0.40), p(0.5, 0.88), p(0.08, 0.40)], closed: true))
            path.addPath(polyline([p(0.08, 0.40), p(0.92, 0.40)]))
            path.addPath(polyline([p(0.42, 0.16), p(0.35, 0.40), p(0.5, 0.88)]))
            path.addPath(polyline([p(0.58, 0.16), p(0.65, 0.40), p(0.5, 0.88)]))

        case .squeeze:
            path.addRoundedRect(
                in: CGRect(origin: p(0.37, 0.22), size: CGSize(width: rect.width * 0.26, height: rect.height * 0.56)),
                cornerSize: CGSize(width: rect.width * 0.07, height: rect.width * 0.07),
                style: .continuous
            )
            path.addPath(polyline([p(0.06, 0.5), p(0.25, 0.5)]))
            path.addPath(polyline([p(0.16, 0.39), p(0.25, 0.5), p(0.16, 0.61)]))
            path.addPath(polyline([p(0.94, 0.5), p(0.75, 0.5)]))
            path.addPath(polyline([p(0.84, 0.39), p(0.75, 0.5), p(0.84, 0.61)]))

        case .frame:
            path.addPath(polyline([p(0.1, 0.34), p(0.1, 0.16), p(0.28, 0.16)]))
            path.addPath(polyline([p(0.72, 0.16), p(0.9, 0.16), p(0.9, 0.34)]))
            path.addPath(polyline([p(0.9, 0.66), p(0.9, 0.84), p(0.72, 0.84)]))
            path.addPath(polyline([p(0.28, 0.84), p(0.1, 0.84), p(0.1, 0.66)]))
            path.addPath(polyline([p(0.42, 0.36), p(0.64, 0.5), p(0.42, 0.64)], closed: true))

        case .chip:
            path.addRoundedRect(
                in: CGRect(origin: p(0.24, 0.24), size: CGSize(width: rect.width * 0.52, height: rect.height * 0.52)),
                cornerSize: CGSize(width: rect.width * 0.1, height: rect.width * 0.1),
                style: .continuous
            )
            path.addRoundedRect(
                in: CGRect(origin: p(0.41, 0.41), size: CGSize(width: rect.width * 0.18, height: rect.height * 0.18)),
                cornerSize: CGSize(width: rect.width * 0.04, height: rect.width * 0.04),
                style: .continuous
            )
            for t in [0.38, 0.62] as [CGFloat] {
                path.addPath(polyline([p(t, 0.08), p(t, 0.24)]))
                path.addPath(polyline([p(t, 0.76), p(t, 0.92)]))
                path.addPath(polyline([p(0.08, t), p(0.24, t)]))
                path.addPath(polyline([p(0.76, t), p(0.92, t)]))
            }

        case .shield:
            path.move(to: p(0.5, 0.08))
            path.addQuadCurve(to: p(0.86, 0.22), control: p(0.68, 0.18))
            path.addLine(to: p(0.86, 0.46))
            path.addCurve(to: p(0.5, 0.92), control1: p(0.86, 0.70), control2: p(0.70, 0.84))
            path.addCurve(to: p(0.14, 0.46), control1: p(0.30, 0.84), control2: p(0.14, 0.70))
            path.addLine(to: p(0.14, 0.22))
            path.addQuadCurve(to: p(0.5, 0.08), control: p(0.32, 0.18))
            path.closeSubpath()
            path.addPath(polyline([p(0.34, 0.50), p(0.46, 0.62), p(0.67, 0.39)]))

        case .sparkle:
            path.addPath(DSSparkle().path(in: rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1)))

        case .feather:
            path.move(to: p(0.16, 0.86))
            path.addLine(to: p(0.62, 0.40))
            path.move(to: p(0.30, 0.72))
            path.addCurve(to: p(0.86, 0.14), control1: p(0.24, 0.40), control2: p(0.52, 0.12))
            path.addCurve(to: p(0.30, 0.72), control1: p(0.88, 0.48), control2: p(0.60, 0.74))

        case .soundOn, .soundOff:
            // Speaker body: small box + flared cone.
            path.addPath(polyline([p(0.10, 0.38), p(0.24, 0.38), p(0.46, 0.18), p(0.46, 0.82), p(0.24, 0.62), p(0.10, 0.62)], closed: true))
            if glyph == .soundOn {
                path.move(to: p(0.62, 0.36))
                path.addQuadCurve(to: p(0.62, 0.64), control: p(0.70, 0.50))
                path.move(to: p(0.74, 0.24))
                path.addQuadCurve(to: p(0.74, 0.76), control: p(0.90, 0.50))
            } else {
                path.addPath(polyline([p(0.62, 0.38), p(0.86, 0.62)]))
                path.addPath(polyline([p(0.86, 0.38), p(0.62, 0.62)]))
            }

        case .live:
            path.addEllipse(in: CGRect(origin: p(0.4, 0.4), size: CGSize(width: rect.width * 0.2, height: rect.height * 0.2)))
            path.addEllipse(in: CGRect(origin: p(0.24, 0.24), size: CGSize(width: rect.width * 0.52, height: rect.height * 0.52)))
            // Dotted halo: short arcs around the ring.
            let center = p(0.5, 0.5)
            let radius = rect.width * 0.42
            let dots = 14
            for i in 0..<dots {
                let start = Double(i) / Double(dots) * 2 * .pi
                path.move(to: CGPoint(x: center.x + radius * cos(start), y: center.y + radius * sin(start)))
                path.addArc(center: center, radius: radius, startAngle: .radians(start), endAngle: .radians(start + 0.12), clockwise: false)
            }

        case .copies:
            path.addRoundedRect(
                in: CGRect(origin: p(0.32, 0.32), size: CGSize(width: rect.width * 0.56, height: rect.height * 0.56)),
                cornerSize: CGSize(width: rect.width * 0.12, height: rect.width * 0.12),
                style: .continuous
            )
            path.move(to: p(0.12, 0.62))
            path.addLine(to: p(0.12, 0.24))
            path.addQuadCurve(to: p(0.24, 0.12), control: p(0.12, 0.12))
            path.addLine(to: p(0.62, 0.12))
            path.addPath(polyline([p(0.47, 0.60), p(0.57, 0.70), p(0.74, 0.51)]))

        case .phone:
            path.addRoundedRect(
                in: CGRect(origin: p(0.24, 0.08), size: CGSize(width: rect.width * 0.52, height: rect.height * 0.84)),
                cornerSize: CGSize(width: rect.width * 0.13, height: rect.width * 0.13),
                style: .continuous
            )
            path.addPath(polyline([p(0.44, 0.18), p(0.56, 0.18)]))
            path.addPath(polyline([p(0.42, 0.82), p(0.58, 0.82)]))

        case .gear:
            let center = p(0.5, 0.5)
            func polar(_ radius: CGFloat, _ degrees: Double) -> CGPoint {
                let angle = degrees * .pi / 180
                return CGPoint(x: center.x + rect.width * radius * cos(angle), y: center.y + rect.height * radius * sin(angle))
            }
            var points: [CGPoint] = []
            for tooth in 0..<8 {
                let mid = Double(tooth) * 45 - 90
                points += [polar(0.33, mid - 15), polar(0.44, mid - 8), polar(0.44, mid + 8), polar(0.33, mid + 15)]
            }
            path.addPath(polyline(points, closed: true))
            path.addEllipse(in: CGRect(origin: p(0.37, 0.37), size: CGSize(width: rect.width * 0.26, height: rect.height * 0.26)))

        case .document:
            path.move(to: p(0.58, 0.08))
            path.addLine(to: p(0.30, 0.08))
            path.addQuadCurve(to: p(0.18, 0.20), control: p(0.18, 0.08))
            path.addLine(to: p(0.18, 0.80))
            path.addQuadCurve(to: p(0.30, 0.92), control: p(0.18, 0.92))
            path.addLine(to: p(0.70, 0.92))
            path.addQuadCurve(to: p(0.82, 0.80), control: p(0.82, 0.92))
            path.addLine(to: p(0.82, 0.32))
            path.closeSubpath()
            path.addPath(polyline([p(0.58, 0.08), p(0.58, 0.32), p(0.82, 0.32)]))
            path.addPath(polyline([p(0.34, 0.54), p(0.66, 0.54)]))
            path.addPath(polyline([p(0.34, 0.72), p(0.56, 0.72)]))

        case .star:
            let center = p(0.5, 0.54)
            var points: [CGPoint] = []
            for i in 0..<10 {
                let radius = i.isMultiple(of: 2) ? 0.42 : 0.19
                let angle = (Double(i) * 36 - 90) * .pi / 180
                points.append(CGPoint(x: center.x + rect.width * radius * cos(angle), y: center.y + rect.height * radius * sin(angle)))
            }
            path.addPath(polyline(points, closed: true))

        case .trash:
            path.addPath(polyline([p(0.12, 0.24), p(0.88, 0.24)]))
            path.move(to: p(0.38, 0.24))
            path.addLine(to: p(0.38, 0.16))
            path.addQuadCurve(to: p(0.44, 0.10), control: p(0.38, 0.10))
            path.addLine(to: p(0.56, 0.10))
            path.addQuadCurve(to: p(0.62, 0.16), control: p(0.62, 0.10))
            path.addLine(to: p(0.62, 0.24))
            path.move(to: p(0.20, 0.24))
            path.addLine(to: p(0.25, 0.80))
            path.addQuadCurve(to: p(0.36, 0.91), control: p(0.26, 0.91))
            path.addLine(to: p(0.64, 0.91))
            path.addQuadCurve(to: p(0.75, 0.80), control: p(0.74, 0.91))
            path.addLine(to: p(0.80, 0.24))
            path.addPath(polyline([p(0.42, 0.42), p(0.42, 0.74)]))
            path.addPath(polyline([p(0.58, 0.42), p(0.58, 0.74)]))

        case .compare:
            // Frame, open where the divider crosses it.
            path.addPath(polyline([p(0.44, 0.18), p(0.24, 0.18)]))
            path.addQuadCurve(to: p(0.10, 0.32), control: p(0.10, 0.18))
            path.addLine(to: p(0.10, 0.68))
            path.addQuadCurve(to: p(0.24, 0.82), control: p(0.10, 0.82))
            path.addLine(to: p(0.44, 0.82))
            path.move(to: p(0.56, 0.18))
            path.addLine(to: p(0.76, 0.18))
            path.addQuadCurve(to: p(0.90, 0.32), control: p(0.90, 0.18))
            path.addLine(to: p(0.90, 0.68))
            path.addQuadCurve(to: p(0.76, 0.82), control: p(0.90, 0.82))
            path.addLine(to: p(0.56, 0.82))
            // Divider with a handle in the middle.
            path.addPath(polyline([p(0.5, 0.06), p(0.5, 0.38)]))
            path.addPath(polyline([p(0.5, 0.62), p(0.5, 0.94)]))
            path.addEllipse(in: CGRect(origin: p(0.38, 0.38), size: CGSize(width: rect.width * 0.24, height: rect.height * 0.24)))

        case .grid:
            let cell = rect.width * 0.34
            let gap = rect.width * 0.1
            let origin = (rect.width - cell * 2 - gap) / 2
            for row in 0..<2 {
                for column in 0..<2 {
                    path.addRoundedRect(
                        in: CGRect(
                            x: rect.minX + origin + CGFloat(column) * (cell + gap),
                            y: rect.minY + origin + CGFloat(row) * (cell + gap),
                            width: cell,
                            height: cell
                        ),
                        cornerSize: CGSize(width: cell * 0.3, height: cell * 0.3),
                        style: .continuous
                    )
                }
            }

        case .cards:
            // The card leans the way it's being thrown.
            let card = CGRect(origin: p(0.30, 0.19), size: CGSize(width: rect.width * 0.40, height: rect.height * 0.62))
            let center = CGPoint(x: card.midX, y: card.midY)
            let lean = CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: 16 * .pi / 180)
                .translatedBy(x: -center.x, y: -center.y)
            path.addPath(
                Path(roundedRect: card, cornerSize: CGSize(width: rect.width * 0.09, height: rect.width * 0.09), style: .continuous)
                    .applying(lean)
            )
            path.addPath(polyline([p(0.17, 0.38), p(0.06, 0.5), p(0.17, 0.62)]))
            path.addPath(polyline([p(0.83, 0.38), p(0.94, 0.5), p(0.83, 0.62)]))

        case .lock, .unlock:
            // Body: a soft rounded block; shackle: a U that's open on the right when unlocked.
            path.addRoundedRect(
                in: CGRect(origin: p(0.18, 0.44), size: CGSize(width: rect.width * 0.64, height: rect.height * 0.48)),
                cornerSize: CGSize(width: rect.width * 0.14, height: rect.width * 0.14),
                style: .continuous
            )
            if glyph == .lock {
                path.move(to: p(0.32, 0.44))
                path.addLine(to: p(0.32, 0.30))
                path.addCurve(to: p(0.68, 0.30), control1: p(0.32, 0.06), control2: p(0.68, 0.06))
                path.addLine(to: p(0.68, 0.44))
            } else {
                // Shackle lifted, its right leg clear of the body.
                path.move(to: p(0.32, 0.44))
                path.addLine(to: p(0.32, 0.24))
                path.addCurve(to: p(0.68, 0.24), control1: p(0.32, 0.0), control2: p(0.68, 0.0))
                path.addLine(to: p(0.68, 0.31))
            }
            // Keyhole.
            path.addEllipse(in: CGRect(origin: p(0.45, 0.57), size: CGSize(width: rect.width * 0.1, height: rect.height * 0.1)))
            path.addPath(polyline([p(0.5, 0.67), p(0.5, 0.76)]))

        case .restore:
            // A U-turn arrow: «put it back where it came from», distinct from share.
            path.move(to: p(0.16, 0.36))
            path.addLine(to: p(0.60, 0.36))
            path.addCurve(to: p(0.60, 0.84), control1: p(0.92, 0.36), control2: p(0.92, 0.84))
            path.addLine(to: p(0.32, 0.84))
            path.addPath(polyline([p(0.34, 0.18), p(0.16, 0.36), p(0.34, 0.54)]))

        case .restart:
            // A ring open at the top-left, drawn clockwise from noon; the arrowhead at noon
            // points back against the drawing direction — «round again».
            let center = p(0.5, 0.54)
            let radius = rect.width * 0.33
            let start = -90.0, end = 205.0
            let steps = 28
            for step in 0...steps {
                let angle = (start + (end - start) * Double(step) / Double(steps)) * .pi / 180
                let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.addPath(polyline([p(0.60, 0.07), p(0.47, 0.21), p(0.60, 0.35)]))

        case .more:
            // Tiny rings: the round stroke fills them into solid dots.
            for x in [0.2, 0.5, 0.8] {
                path.addEllipse(in: CGRect(origin: p(x - 0.04, 0.46), size: CGSize(width: rect.width * 0.08, height: rect.height * 0.08)))
            }

        case .share:
            // An open tray with soft corners, the arrow leaving through its mouth.
            path.move(to: p(0.34, 0.40))
            path.addLine(to: p(0.28, 0.40))
            path.addQuadCurve(to: p(0.18, 0.50), control: p(0.18, 0.40))
            path.addLine(to: p(0.18, 0.78))
            path.addQuadCurve(to: p(0.28, 0.88), control: p(0.18, 0.88))
            path.addLine(to: p(0.72, 0.88))
            path.addQuadCurve(to: p(0.82, 0.78), control: p(0.82, 0.88))
            path.addLine(to: p(0.82, 0.50))
            path.addQuadCurve(to: p(0.72, 0.40), control: p(0.82, 0.40))
            path.addLine(to: p(0.66, 0.40))
            path.addPath(polyline([p(0.5, 0.62), p(0.5, 0.10)]))
            path.addPath(polyline([p(0.35, 0.25), p(0.5, 0.10), p(0.65, 0.25)]))

        case .trophy:
            path.move(to: p(0.27, 0.12))
            path.addLine(to: p(0.73, 0.12))
            path.addLine(to: p(0.73, 0.36))
            path.addCurve(to: p(0.27, 0.36), control1: p(0.73, 0.70), control2: p(0.27, 0.70))
            path.closeSubpath()
            for side in [CGFloat(-1), 1] {
                path.move(to: p(0.5 + side * 0.23, 0.20))
                path.addLine(to: p(0.5 + side * 0.41, 0.20))
                path.addQuadCurve(to: p(0.5 + side * 0.20, 0.47), control: p(0.5 + side * 0.41, 0.46))
            }
            path.addPath(polyline([p(0.5, 0.62), p(0.5, 0.86)]))
            path.addPath(polyline([p(0.31, 0.88), p(0.69, 0.88)]))

        case .gridSpot:
            let cell = rect.width * 0.22
            let gap = rect.width * 0.07
            let origin = (rect.width - cell * 3 - gap * 2) / 2
            for row in 0..<3 {
                for column in 0..<3 {
                    let frame = CGRect(
                        x: rect.minX + origin + CGFloat(column) * (cell + gap),
                        y: rect.minY + origin + CGFloat(row) * (cell + gap),
                        width: cell,
                        height: cell
                    )
                    let isCenter = row == 1 && column == 1
                    path.addRoundedRect(in: isCenter ? frame : frame.insetBy(dx: cell * 0.22, dy: cell * 0.22),
                                        cornerSize: CGSize(width: cell * 0.3, height: cell * 0.3), style: .continuous)
                    if isCenter {
                        path.addRoundedRect(in: frame.insetBy(dx: cell * 0.3, dy: cell * 0.3),
                                            cornerSize: CGSize(width: cell * 0.12, height: cell * 0.12), style: .continuous)
                    }
                }
            }
        }
        return path
    }
}

#Preview {
    HStack(spacing: DS.Spacing.m) {
        ForEach(DSGlyph.allCases, id: \.self) { glyph in
            DSGlyphBadge(glyph: glyph, swatch: .grape)
        }
    }
    .padding()
}
