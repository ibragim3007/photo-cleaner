import SwiftUI

/// A flat donut chart. Solid slices separated by thin see-through gaps (the ground behind
/// shows through), sweeping in on appear. Tap a slice to select it: it grows outward.
///
/// The name is historic — there is no depth, lighting or gradient.
struct DSPie3D: View {
    struct Slice: Identifiable, Equatable {
        let id: String
        let value: Double
        /// Only the first color is used: slices are flat.
        let colors: [Color]
        /// Kept for API compatibility; flat slices are all drawn the same way.
        var detached = false
        /// Text drawn on the slice when it is wide enough.
        var label: String?

        init(id: String, value: Double, colors: [Color], detached: Bool = false, label: String? = nil) {
            self.id = id
            self.value = value
            self.colors = colors
            self.detached = detached
            self.label = label
        }

        init(id: String, value: Double, color: Color, detached: Bool = false, label: String? = nil) {
            self.init(id: id, value: value, colors: [color], detached: detached, label: label)
        }

        var color: Color { colors.first ?? DS.Palette.surfaceMuted }
    }

    let slices: [Slice]
    @Binding var selection: String?
    /// Color of the labels drawn on slices.
    var labelColor: Color = DS.Palette.textOnColor

    @State private var reveal: Double = 0
    @State private var lift: Double = 0
    @State private var size: CGSize = .zero

    var body: some View {
        DonutCanvas(slices: slices, selection: selection, labelColor: labelColor, reveal: reveal, lift: lift)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture().onEnded { value in
                    select(DonutCanvas.hit(value.location, size: size, slices: slices))
                }
            )
            .onAppear {
                withAnimation(.spring(response: 0.9, dampingFraction: 0.9).delay(0.15)) { reveal = 1 }
            }
            .onChange(of: selection) { _, _ in
                lift = 0
                withAnimation(DS.Motion.standard) { lift = 1 }
            }
            .accessibilityHidden(true)
    }

    private func select(_ id: String?) {
        DSHaptics.shared.play(.tap)
        withAnimation(DS.Motion.standard) {
            selection = selection == id ? nil : id
        }
    }
}

// MARK: - Drawing

private struct DonutCanvas: View, Animatable {
    let slices: [DSPie3D.Slice]
    let selection: String?
    let labelColor: Color
    var reveal: Double
    var lift: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(reveal, lift) }
        set {
            reveal = newValue.first
            lift = newValue.second
        }
    }

    /// Smallest share a non-empty slice is drawn with, so it never disappears.
    static let minShare = 0.035
    /// Width of the see-through gap between slices, in points.
    static let gap: Double = 3

    private struct Geometry {
        let center: CGPoint
        let outer: Double
        let inner: Double
        /// How far the selected slice grows outward.
        let pop: Double

        init(size: CGSize) {
            pop = 6
            let side = Double(min(size.width, size.height))
            outer = max(12, side / 2 - pop)
            inner = outer - max(10, outer * 0.34)
            center = CGPoint(x: size.width / 2, y: size.height / 2)
        }
    }

    private struct Span {
        let slice: DSPie3D.Slice
        let start: Double
        let end: Double
        var mid: Double { (start + end) / 2 }
    }

    /// Angles of every slice, clockwise from the top.
    private static func spans(_ slices: [DSPie3D.Slice], reveal: Double) -> [Span] {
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

        let sweep = 2 * Double.pi * max(0, min(1, reveal))
        var angle = -Double.pi / 2
        return zip(visible, shares).map { slice, share in
            defer { angle += share * sweep }
            return Span(slice: slice, start: angle, end: angle + share * sweep)
        }
    }

    /// The slice under a tap, if any.
    static func hit(_ location: CGPoint, size: CGSize, slices: [DSPie3D.Slice]) -> String? {
        let geo = Geometry(size: size)
        let dx = Double(location.x - geo.center.x)
        let dy = Double(location.y - geo.center.y)
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance >= geo.inner - 12, distance <= geo.outer + geo.pop + 12 else { return nil }
        let spans = spans(slices, reveal: 1)
        guard let first = spans.first else { return nil }
        var angle = atan2(dy, dx)
        while angle < first.start { angle += 2 * .pi }
        while angle >= first.start + 2 * .pi { angle -= 2 * .pi }
        return spans.first { angle >= $0.start && angle < $0.end }?.slice.id
    }

    var body: some View {
        Canvas { context, size in
            let geo = Geometry(size: size)
            let spans = Self.spans(slices, reveal: reveal)
            guard !spans.isEmpty else { return }

            for span in spans {
                let grow = span.slice.id == selection ? lift : 0
                let outer = geo.outer + geo.pop * grow
                // One full slice: a plain ring, no gap.
                if spans.count == 1, reveal >= 0.999 {
                    var ring = Path()
                    ring.addEllipse(in: CGRect(x: geo.center.x - outer, y: geo.center.y - outer, width: outer * 2, height: outer * 2))
                    ring.addEllipse(in: CGRect(x: geo.center.x - geo.inner, y: geo.center.y - geo.inner, width: geo.inner * 2, height: geo.inner * 2))
                    context.fill(ring, with: .color(span.slice.color), style: FillStyle(eoFill: true))
                } else if let path = Self.sector(span, center: geo.center, outer: outer, inner: geo.inner) {
                    context.fill(path, with: .color(span.slice.color))
                }
            }

            guard reveal > 0.9 else { return }
            var text = context
            text.opacity = min(1, (reveal - 0.9) * 10)
            for span in spans {
                guard let label = span.slice.label, span.end - span.start > 0.5, geo.outer - geo.inner >= 20 else { continue }
                let grow = span.slice.id == selection ? lift : 0
                let radius = (geo.outer + geo.pop * grow + geo.inner) / 2
                let point = CGPoint(x: geo.center.x + radius * cos(span.mid), y: geo.center.y + radius * sin(span.mid))
                text.draw(
                    Text(label)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(labelColor),
                    at: point
                )
            }
        }
    }

    /// An annular sector with half the gap trimmed off each side.
    private static func sector(_ span: Span, center: CGPoint, outer: Double, inner: Double) -> Path? {
        let outerTrim = gap / 2 / outer
        let innerTrim = gap / 2 / max(1, inner)
        let o0 = span.start + outerTrim, o1 = span.end - outerTrim
        let i0 = span.start + innerTrim, i1 = span.end - innerTrim
        guard o1 > o0, i1 > i0 else { return nil }

        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .radians(o0), endAngle: .radians(o1), clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: .radians(i1), endAngle: .radians(i0), clockwise: true)
        path.closeSubpath()
        return path
    }
}

#Preview("Donut") {
    @Previewable @State var selection: String?
    DSPie3D(
        slices: [
            .init(id: "videos", value: 12, color: DS.Swatch.sunset.fill, label: "18%"),
            .init(id: "photos", value: 8, color: DS.Swatch.ocean.fill),
            .init(id: "live", value: 1, color: DS.Swatch.lagoon.fill),
            .init(id: "screens", value: 0.2, color: DS.Swatch.amber.fill),
            .init(id: "other", value: 46, color: DS.Swatch.neutral.fill, label: "70%"),
        ],
        selection: $selection
    )
    .frame(height: 220)
    .padding()
    .dsSurface()
    .padding()
    .dsScreenBackground()
}
