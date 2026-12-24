import CoreGraphics

/// How two photos share the screen: one above the other or side by side, whichever
/// shows the smaller of them bigger. Photos are never cropped — the whole shot is judged.
nonisolated struct DuelLayout: Equatable {
    var isStacked: Bool
    var first: CGSize
    var second: CGSize

    /// `first` and `second` are width-to-height ratios.
    init(area: CGSize, first: CGFloat, second: CGFloat, spacing: CGFloat) {
        let (a, b) = (max(first, 0.05), max(second, 0.05))
        let (width, height) = (max(area.width, 1), max(area.height, 1))

        let heights = Self.share(max(height - spacing, 1), between: width / a, and: width / b)
        let stacked = (CGSize(width: heights.0 * a, height: heights.0), CGSize(width: heights.1 * b, height: heights.1))
        let widths = Self.share(max(width - spacing, 1), between: height * a, and: height * b)
        let sideBySide = (CGSize(width: widths.0, height: widths.0 / a), CGSize(width: widths.1, height: widths.1 / b))

        func smaller(_ pair: (CGSize, CGSize)) -> CGFloat {
            min(pair.0.width * pair.0.height, pair.1.width * pair.1.height)
        }
        isStacked = smaller(stacked) >= smaller(sideBySide)
        (self.first, self.second) = isStacked ? stacked : sideBySide
    }

    /// Halves, unless one needs less: then the other gets what's left.
    private static func share(_ total: CGFloat, between a: CGFloat, and b: CGFloat) -> (CGFloat, CGFloat) {
        if a + b <= total { return (a, b) }
        let half = total / 2
        if a < half { return (a, total - a) }
        if b < half { return (total - b, b) }
        return (half, half)
    }
}
