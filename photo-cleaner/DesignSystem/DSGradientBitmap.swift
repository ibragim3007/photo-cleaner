import SwiftUI
import UIKit

/// Linear gradients baked into tiny bitmaps, for anything that moves, tilts or scales.
///
/// SwiftUI paints a gradient-filled shape (`.fill(gradient)`, `.strokeBorder(gradient)`) on the
/// CPU, on the main thread, and paints it again every time its on-screen scale changes. On a
/// card that is being dragged, tilted in 3D or scaled up in the pile that is every frame, and it
/// ate most of the frame budget at 120 Hz. A bitmap is just a GPU texture: stretching it costs
/// nothing, and a gradient survives being stretched from 128 px without visible steps.
enum DSGradientBitmap {
    private struct Key: Hashable {
        let stops: [Gradient.Stop]
        let start: UnitPoint
        let end: UnitPoint
        let scheme: ColorScheme
    }

    private static var cache: [Key: UIImage] = [:]
    private static let side: CGFloat = 128

    static func image(
        _ stops: [Gradient.Stop],
        startPoint: UnitPoint,
        endPoint: UnitPoint,
        colorScheme: ColorScheme = .light
    ) -> UIImage {
        let key = Key(stops: stops, start: startPoint, end: endPoint, scheme: colorScheme)
        if let cached = cache[key] { return cached }

        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        let colors = stops.map { UIColor($0.color).resolvedColor(with: traits).cgColor }
        let locations = stops.map { CGFloat($0.location) }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let size = CGSize(width: side, height: side)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            guard
                let space = CGColorSpace(name: CGColorSpace.extendedSRGB),
                let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)
            else { return }
            context.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: startPoint.x * side, y: startPoint.y * side),
                end: CGPoint(x: endPoint.x * side, y: endPoint.y * side),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        cache[key] = image
        return image
    }

    static func image(
        colors: [Color],
        startPoint: UnitPoint,
        endPoint: UnitPoint,
        colorScheme: ColorScheme = .light
    ) -> UIImage {
        let stops: [Gradient.Stop] = colors.count > 1
            ? colors.enumerated().map { .init(color: $1, location: CGFloat($0) / CGFloat(colors.count - 1)) }
            : colors.map { .init(color: $0, location: 0) }
        return image(stops, startPoint: startPoint, endPoint: endPoint, colorScheme: colorScheme)
    }
}

/// A baked linear gradient as a view: drop-in for `LinearGradient` in moving or scaling content.
struct DSGradientImage: View {
    let stops: [Gradient.Stop]
    let startPoint: UnitPoint
    let endPoint: UnitPoint

    @Environment(\.colorScheme) private var colorScheme

    init(stops: [Gradient.Stop], startPoint: UnitPoint, endPoint: UnitPoint) {
        self.stops = stops
        self.startPoint = startPoint
        self.endPoint = endPoint
    }

    init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {
        let stops: [Gradient.Stop] = colors.count > 1
            ? colors.enumerated().map { .init(color: $1, location: CGFloat($0) / CGFloat(colors.count - 1)) }
            : colors.map { .init(color: $0, location: 0) }
        self.init(stops: stops, startPoint: startPoint, endPoint: endPoint)
    }

    var body: some View {
        Image(uiImage: DSGradientBitmap.image(stops, startPoint: startPoint, endPoint: endPoint, colorScheme: colorScheme))
            .resizable()
            .accessibilityHidden(true)
    }
}

extension DS.Swatch {
    /// `gradient`, baked: for badges and glows that scale or move every frame.
    var bakedGradient: DSGradientImage {
        DSGradientImage(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
