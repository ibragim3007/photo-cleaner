import CoreImage
import UIKit

/// Bakes a card's photo into one finished bitmap off the main thread:
/// dark base, blurred and saturated bleed, then the aspect-fit photo with feathered edges.
///
/// Doing this once per card replaces live blur / saturation / mask effects that the GPU
/// would otherwise recompute on every frame the card (or anything behind it) moves.
nonisolated enum SwipeCardRenderer {
    struct Output: Sendable {
        let artwork: UIImage
        let palette: AmbientPalette?
        /// The tiny blurred bleed (not darkened), for layers drawn over the card — e.g. a video's soft edges.
        let bleed: UIImage?
    }

    /// Darkening laid over the bleed; layers that recreate the bleed must apply it too.
    static let bleedDarkening: CGFloat = 0.45

    /// Bleed blur in card points: soft enough to read as backdrop, light enough to keep its shapes.
    private static let bleedBlur: CGFloat = 16
    private static let bleedSaturation: CGFloat = 1.3
    /// Width of the tiny copy used for the bleed and the ambient colors.
    private static let thumbWidth: CGFloat = 64
    private static let feather: CGFloat = 28
    private static let base = UIColor(red: 0x10 / 255, green: 0x10 / 255, blue: 0x17 / 255, alpha: 1)

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// `size` is the card's size in points, `scale` the screen scale.
    static func render(photo: UIImage, size: CGSize, scale: CGFloat) -> Output {
        let photoSize = photo.size
        let aspect = photoSize.width > 0 ? photoSize.height / photoSize.width : 1
        let thumbSize = CGSize(width: thumbWidth, height: max(1, (thumbWidth * aspect).rounded()))
        let thumb = draw(size: thumbSize, scale: 1) { _ in
            photo.draw(in: CGRect(origin: .zero, size: thumbSize))
        }
        let palette = AmbientPalette(image: thumb)
        let bleed = blurredBleed(from: thumb, cardSize: size)

        let bounds = CGRect(origin: .zero, size: size)
        let fitted = CardFit.fittedSize(photoSize, in: size)
        let photoRect = CGRect(
            x: (size.width - fitted.width) / 2,
            y: (size.height - fitted.height) / 2,
            width: fitted.width,
            height: fitted.height
        )

        let artwork = draw(size: size, scale: scale) { cg in
            base.setFill()
            cg.fill(bounds)

            if let bleed {
                cg.interpolationQuality = .medium
                UIImage(cgImage: bleed).draw(in: aspectFill(thumbSize, in: bounds))
                UIColor.black.withAlphaComponent(bleedDarkening).setFill()
                cg.fill(bounds)
            }

            cg.interpolationQuality = .high
            drawFeathered(photo, in: photoRect, container: size, context: cg)
        }

        return Output(artwork: artwork, palette: palette, bleed: bleed.map { UIImage(cgImage: $0) })
    }

    // MARK: Steps

    private static func draw(size: CGSize, scale: CGFloat, _ actions: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        // 8-bit sRGB: half the memory of the extended range and nothing to gain for a card.
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { actions($0.cgContext) }
    }

    /// Blurs the tiny copy; the blur radius is mapped from card points into thumbnail pixels.
    private static func blurredBleed(from thumb: UIImage, cardSize: CGSize) -> CGImage? {
        guard let cgImage = thumb.cgImage else { return nil }
        let input = CIImage(cgImage: cgImage)
        let extent = input.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let fill = max(cardSize.width / extent.width, cardSize.height / extent.height)
        let sigma = bleedBlur / max(fill, 0.01)

        let output = input
            .clampedToExtent()
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: bleedSaturation])
            .applyingGaussianBlur(sigma: sigma)
            .cropped(to: extent)
        return ciContext.createCGImage(output, from: extent)
    }

    /// Photo with edges fading out on the sides where it doesn't reach the card edge.
    private static func drawFeathered(_ photo: UIImage, in rect: CGRect, container: CGSize, context cg: CGContext) {
        let vertical = rect.height < container.height - 1
        let horizontal = !vertical && rect.width < container.width - 1
        guard vertical || horizontal else {
            photo.draw(in: rect)
            return
        }

        let length = vertical ? rect.height : rect.width
        let f = min(0.25, feather / max(length, 1))
        guard let gradient = CGGradient(
            colorSpace: CGColorSpaceCreateDeviceGray(),
            colorComponents: [0, 0, 0, 1, 0, 1, 0, 0],
            locations: [0, f, 1 - f, 1],
            count: 4
        ) else {
            photo.draw(in: rect)
            return
        }

        cg.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        photo.draw(in: rect)
        cg.saveGState()
        cg.clip(to: rect)
        cg.setBlendMode(.destinationIn)
        cg.drawLinearGradient(
            gradient,
            start: vertical ? CGPoint(x: rect.midX, y: rect.minY) : CGPoint(x: rect.minX, y: rect.midY),
            end: vertical ? CGPoint(x: rect.midX, y: rect.maxY) : CGPoint(x: rect.maxX, y: rect.midY),
            options: []
        )
        cg.restoreGState()
        cg.endTransparencyLayer()
    }

    private static func aspectFill(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let scale = max(rect.width / size.width, rect.height / size.height)
        let filled = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(
            x: rect.midX - filled.width / 2,
            y: rect.midY - filled.height / 2,
            width: filled.width,
            height: filled.height
        )
    }
}
