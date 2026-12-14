import SwiftUI

/// A glossy extruded pie seen from above at an angle. Slices sweep in and grow
/// their walls on appear, can be turned with a drag, and the selected slice pops out.
struct DSPie3D: View {
    struct Slice: Identifiable, Equatable {
        let id: String
        let value: Double
        let colors: [Color]
        /// Pushed slightly out from the rest (e.g. everything that belongs to one group).
        var detached = false
        /// Text drawn on the slice's top when it is wide enough.
        var label: String?
    }

    let slices: [Slice]
    @Binding var selection: String?

    @State private var reveal: Double = 0
    @State private var spin: Double = 0
    @State private var dragStart: Double?
    @State private var lift: Double = 0
    @State private var size: CGSize = .zero

    var body: some View {
        Pie3DCanvas(slices: slices, selection: selection, reveal: reveal, spin: spin, lift: lift)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let start = dragStart ?? spin
                        dragStart = start
                        spin = start - value.translation.width / 90
                    }
                    .onEnded { _ in
                        dragStart = nil
                        settle(response: 0.8, damping: 0.62)
                    }
            )
            .simultaneousGesture(
                SpatialTapGesture().onEnded { value in
                    select(Pie3DCanvas.hit(value.location, size: size, slices: slices, spin: spin))
                }
            )
            .onAppear {
                withAnimation(.spring(response: 1.1, dampingFraction: 0.86).delay(0.2)) { reveal = 1 }
            }
            .onChange(of: selection) { _, _ in
                lift = 0
                withAnimation(.spring(response: 0.42, dampingFraction: 0.62).delay(0.12)) { lift = 1 }
                settle(response: 0.6, damping: 0.82)
            }
            .accessibilityHidden(true)
    }

    /// Turns back to rest: the selected slice (or the detached group) facing the viewer.
    private func settle(response: Double, damping: Double) {
        var target = Pie3DCanvas.restSpin(facing: selection, slices: slices)
        while target - spin > .pi { target -= 2 * .pi }
        while spin - target > .pi { target += 2 * .pi }
        withAnimation(.spring(response: response, dampingFraction: damping)) { spin = target }
    }

    private func select(_ id: String?) {
        DSHaptics.shared.play(.tap)
        withAnimation(DS.Motion.standard) {
            selection = selection == id ? nil : id
        }
    }
}

// MARK: - Drawing

private struct Pie3DCanvas: View, Animatable {
    let slices: [DSPie3D.Slice]
    let selection: String?
    var reveal: Double
    var spin: Double
    var lift: Double

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { .init(.init(reveal, spin), lift) }
        set {
            reveal = newValue.first.first
            spin = newValue.first.second
            lift = newValue.second
        }
    }

    /// How flat the pie looks: vertical radius / horizontal radius.
    static let tilt = 0.5
    /// Smallest share a non-empty slice is drawn with, so it never disappears.
    static let minShare = 0.035

    private struct Geometry {
        let center: CGPoint
        let rx: Double
        let ry: Double
        let depth: Double

        init(size: CGSize, reveal: Double) {
            let maxDepth = size.height * 0.14
            let margin = 14.0
            // Room below for the selected slice popping forward and the shadow.
            let pop = 30.0
            rx = max(10, min(size.width / 2 - margin, (size.height - maxDepth - margin * 2 - pop) / (2 * Pie3DCanvas.tilt)))
            ry = rx * Pie3DCanvas.tilt
            depth = maxDepth * max(0, min(1, reveal))
            center = CGPoint(x: size.width / 2, y: margin + ry + 4)
        }

        func point(_ angle: Double, z: Double = 0, offset: CGSize = .zero) -> CGPoint {
            CGPoint(
                x: center.x + offset.width + rx * cos(angle),
                y: center.y + offset.height + ry * sin(angle) + z
            )
        }
    }

    private struct Span {
        let slice: DSPie3D.Slice
        let start: Double
        let end: Double
        var mid: Double { (start + end) / 2 }
    }

    /// Angles of every slice. Screen angles: 0 is right, π/2 is the front (bottom).
    private static func spans(_ slices: [DSPie3D.Slice], spin: Double, reveal: Double) -> [Span] {
        let visible = slices.filter { $0.value > 0 }
        let total = visible.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }

        // Lift tiny slices to `minShare`, taking the difference from the big ones.
        var shares = visible.map { $0.value / total }
        let small = shares.indices.filter { shares[$0] < minShare }
        if !small.isEmpty, small.count < shares.count {
            let borrowed = small.reduce(0) { $0 + (minShare - shares[$1]) }
            let bigTotal = shares.indices.filter { !small.contains($0) }.reduce(0) { $0 + shares[$1] }
            for index in shares.indices {
                shares[index] = small.contains(index)
                    ? minShare
                    : shares[index] - borrowed * shares[index] / bigTotal
            }
        }

        // Detached slices face the viewer: their middle sits at the front.
        let frontShare = zip(visible, shares).filter { $0.0.detached }.reduce(0) { $0 + $1.1 }
        let sweep = 2 * Double.pi * max(0, min(1, reveal))
        var angle = Double.pi / 2 - frontShare * sweep / 2 + spin - (1 - reveal) * 1.2
        return zip(visible, shares).map { slice, share in
            defer { angle += share * sweep }
            return Span(slice: slice, start: angle, end: angle + share * sweep)
        }
    }

    /// The spin that brings `id`'s middle to the front; 0 (detached group in front) without one.
    static func restSpin(facing id: String?, slices: [DSPie3D.Slice]) -> Double {
        guard let span = spans(slices, spin: 0, reveal: 1).first(where: { $0.slice.id == id }) else { return 0 }
        return Double.pi / 2 - span.mid
    }

    /// The slice under a tap on a fully revealed pie, if any.
    static func hit(_ location: CGPoint, size: CGSize, slices: [DSPie3D.Slice], spin: Double) -> String? {
        let geo = Geometry(size: size, reveal: 1)
        let dx = location.x - geo.center.x
        let dy = (location.y - geo.center.y) / tilt
        guard (dx * dx + dy * dy).squareRoot() <= geo.rx + 16 else { return nil }
        let spans = spans(slices, spin: spin, reveal: 1)
        guard let first = spans.first else { return nil }
        var angle = atan2(dy, dx)
        while angle < first.start { angle += 2 * .pi }
        while angle >= first.start + 2 * .pi { angle -= 2 * .pi }
        return spans.first { angle >= $0.start && angle < $0.end }?.slice.id
    }

    private func offset(for span: Span) -> (CGSize, Double) {
        var radial = span.slice.detached ? 9.0 : 0
        var raise = 0.0
        if span.slice.id == selection {
            radial += 22 * lift
            raise = 4 * lift
        }
        let offset = CGSize(width: cos(span.mid) * radial, height: sin(span.mid) * radial * Self.tilt - raise)
        return (offset, raise)
    }

    var body: some View {
        Canvas { context, size in
            let geo = Geometry(size: size, reveal: reveal)
            let spans = Self.spans(slices, spin: spin, reveal: reveal)
            guard !spans.isEmpty else { return }

            // Soft contact shadow.
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 12))
                let rect = CGRect(
                    x: geo.center.x - geo.rx * 0.92, y: geo.center.y - geo.ry * 0.8 + geo.depth + 8,
                    width: geo.rx * 1.84, height: geo.ry * 1.84
                )
                layer.fill(Path(ellipseIn: rect), with: .color(.black.opacity(0.22)))
            }

            let selected = spans.first { $0.slice.id == selection }
            let selectedAtBack = selected.map { sin($0.mid) < 0 } ?? false
            let base = spans.filter { $0.slice.id != selection }

            if let selected, selectedAtBack { draw(selected, in: &context, geo: geo) }
            drawWalls(base, in: &context, geo: geo)
            for span in base { drawTop(span, in: &context, geo: geo) }
            if let selected, !selectedAtBack { draw(selected, in: &context, geo: geo) }
            for span in spans { drawLabel(span, in: &context, geo: geo) }
        }
    }

    private func draw(_ span: Span, in context: inout GraphicsContext, geo: Geometry) {
        drawWalls([span], in: &context, geo: geo)
        drawTop(span, in: &context, geo: geo)
    }

    // MARK: Faces

    private struct Face {
        let path: Path
        let depthKey: Double
        let span: Span
        let isCut: Bool
    }

    private func drawWalls(_ spans: [Span], in context: inout GraphicsContext, geo: Geometry) {
        guard geo.depth > 0.5 else { return }
        var faces: [Face] = []

        for span in spans {
            let (offset, _) = offset(for: span)

            // Cut faces at both edges (visible through gaps between detached slices).
            for edge in [span.start, span.end] {
                var path = Path()
                let c0 = CGPoint(x: geo.center.x + offset.width, y: geo.center.y + offset.height)
                path.move(to: c0)
                path.addLine(to: geo.point(edge, offset: offset))
                path.addLine(to: geo.point(edge, z: geo.depth, offset: offset))
                path.addLine(to: CGPoint(x: c0.x, y: c0.y + geo.depth))
                path.closeSubpath()
                let key = (c0.y + geo.point(edge, offset: offset).y) / 2 + geo.depth / 2
                faces.append(Face(path: path, depthKey: key, span: span, isCut: true))
            }

            // Outer wall, only where it faces the viewer (the front half).
            for (start, end) in Self.frontRanges(span.start, span.end) {
                var path = Path()
                let steps = max(2, Int((end - start) / 0.04))
                for step in 0...steps {
                    let angle = start + (end - start) * Double(step) / Double(steps)
                    let point = geo.point(angle, offset: offset)
                    step == 0 ? path.move(to: point) : path.addLine(to: point)
                }
                for step in (0...steps).reversed() {
                    let angle = start + (end - start) * Double(step) / Double(steps)
                    path.addLine(to: geo.point(angle, z: geo.depth, offset: offset))
                }
                path.closeSubpath()
                let key = geo.point((start + end) / 2, offset: offset).y + geo.depth
                faces.append(Face(path: path, depthKey: key, span: span, isCut: false))
            }
        }

        let left = CGPoint(x: geo.center.x - geo.rx, y: geo.center.y)
        let right = CGPoint(x: geo.center.x + geo.rx, y: geo.center.y)
        for face in faces.sorted(by: { $0.depthKey < $1.depthKey }) {
            let colors = face.span.slice.colors
            let base = colors[colors.count / 2]
            context.fill(face.path, with: .color(base))
            if face.isCut {
                context.fill(face.path, with: .color(.black.opacity(0.42)))
            } else {
                // Cylinder shading: darker toward the sides, a soft light band in front.
                context.fill(face.path, with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .black.opacity(0.55), location: 0),
                        .init(color: .black.opacity(0.12), location: 0.42),
                        .init(color: .black.opacity(0.18), location: 0.6),
                        .init(color: .black.opacity(0.55), location: 1),
                    ]),
                    startPoint: left, endPoint: right
                ))
                // Rim highlight along the top edge of the wall.
                context.fill(face.path, with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.18), .white.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: face.path.boundingRect.minY),
                    endPoint: CGPoint(x: 0, y: face.path.boundingRect.minY + geo.depth * 0.5)
                ))
            }
        }
    }

    private func topPath(_ span: Span, geo: Geometry, offset: CGSize) -> Path {
        var path = Path()
        let center = CGPoint(x: geo.center.x + offset.width, y: geo.center.y + offset.height)
        path.move(to: center)
        let steps = max(2, Int((span.end - span.start) / 0.03))
        for step in 0...steps {
            path.addLine(to: geo.point(span.start + (span.end - span.start) * Double(step) / Double(steps), offset: offset))
        }
        path.closeSubpath()
        return path
    }

    private func drawTop(_ span: Span, in context: inout GraphicsContext, geo: Geometry) {
        let (offset, _) = offset(for: span)
        let path = topPath(span, geo: geo, offset: offset)
        let box = CGRect(x: geo.center.x - geo.rx, y: geo.center.y - geo.ry, width: geo.rx * 2, height: geo.ry * 2)
            .offsetBy(dx: offset.width, dy: offset.height)

        context.fill(path, with: .linearGradient(
            Gradient(colors: span.slice.colors),
            startPoint: CGPoint(x: box.minX, y: box.minY),
            endPoint: CGPoint(x: box.maxX, y: box.maxY)
        ))
        // Gloss: a light falling from the back.
        context.fill(path, with: .linearGradient(
            Gradient(colors: [.white.opacity(0.32), .white.opacity(0.04), .white.opacity(0)]),
            startPoint: CGPoint(x: box.midX, y: box.minY),
            endPoint: CGPoint(x: box.midX, y: box.maxY)
        ))
        context.stroke(path, with: .color(.white.opacity(0.28)), lineWidth: 1)
    }

    private func drawLabel(_ span: Span, in context: inout GraphicsContext, geo: Geometry) {
        guard let label = span.slice.label, span.end - span.start > 0.5, reveal > 0.9 else { return }
        let (offset, _) = offset(for: span)
        let point = CGPoint(
            x: geo.center.x + offset.width + geo.rx * 0.6 * cos(span.mid),
            y: geo.center.y + offset.height + geo.ry * 0.6 * sin(span.mid)
        )
        var text = context
        text.opacity = min(1, (reveal - 0.9) * 10)
        text.addFilter(.shadow(color: .black.opacity(0.35), radius: 3, y: 1))
        text.draw(
            Text(label)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.white),
            at: point
        )
    }

    /// Parts of [a, b] that lie in the front half of the circle, (0, π) mod 2π.
    private static func frontRanges(_ a: Double, _ b: Double) -> [(Double, Double)] {
        var result: [(Double, Double)] = []
        var k = floor(a / (2 * .pi)) - 1
        while k * 2 * .pi < b {
            let lo = max(a, k * 2 * .pi)
            let hi = min(b, k * 2 * .pi + .pi)
            if hi > lo { result.append((lo, hi)) }
            k += 1
        }
        return result
    }
}

#Preview("Pie — Dark") {
    @Previewable @State var selection: String?
    DSPie3D(
        slices: [
            .init(id: "videos", value: 12, colors: DS.Swatch.sunset.colors, detached: true, label: "18%"),
            .init(id: "photos", value: 8, colors: DS.Swatch.ocean.colors, detached: true),
            .init(id: "live", value: 1, colors: DS.Swatch.lagoon.colors, detached: true),
            .init(id: "screens", value: 0.2, colors: DS.Swatch.amber.colors, detached: true),
            .init(id: "other", value: 46, colors: [.gray, .gray.opacity(0.7)], label: "70%"),
        ],
        selection: $selection
    )
    .frame(height: 220)
    .padding()
    .preferredColorScheme(.dark)
}
