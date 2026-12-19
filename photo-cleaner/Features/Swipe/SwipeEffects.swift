import SwiftUI
import UIKit

// MARK: - Ambient palette

/// 3×3 grid of a photo's average colors (row-major, top-left first).
/// Conforms to `VectorArithmetic`, so SwiftUI can interpolate it smoothly.
/// Nonisolated: it's computed off the main thread while a card is baked.
nonisolated struct AmbientPalette: VectorArithmetic, Sendable {
    static let side = 3
    private static let count = side * side * 3

    /// r, g, b for each of the 9 cells.
    private(set) var values: [Double]

    init(values: [Double]) {
        self.values = values.count == Self.count ? values : Array(repeating: 0, count: Self.count)
    }

    /// Soft brand colors used until a photo is loaded.
    static let fallback = AmbientPalette(hexes: [
        0x3FC8FF, 0x4F7BFF, 0x9A63FF,
        0x4F9BFF, 0x6C7BFF, 0xB070FF,
        0x7F8CFF, 0x9A63FF, 0xC07BFF,
    ])

    init(hexes: [UInt32]) {
        self.init(values: hexes.flatMap { hex in
            [Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255]
        })
    }

    /// Samples the image down to 3×3 and makes the colors a bit more vivid.
    init?(image: UIImage) {
        guard let cgImage = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let side = Self.side
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var values: [Double] = []
        values.reserveCapacity(Self.count)
        for cell in 0..<(side * side) {
            values += Self.vivid(
                red: Double(pixels[cell * 4]) / 255,
                green: Double(pixels[cell * 4 + 1]) / 255,
                blue: Double(pixels[cell * 4 + 2]) / 255
            )
        }
        self.init(values: values)
    }

    func color(at index: Int) -> (red: Double, green: Double, blue: Double) {
        (values[index * 3], values[index * 3 + 1], values[index * 3 + 2])
    }

    func mixed(with other: AmbientPalette, by amount: Double) -> AmbientPalette {
        var delta = other - self
        delta.scale(by: max(0, min(1, amount)))
        return self + delta
    }

    private static func vivid(red: Double, green: Double, blue: Double) -> [Double] {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: red, green: green, blue: blue, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Leave near-greys alone so B/W photos don't get a random tint.
        let boosted = saturation < 0.06 ? saturation : min(1, saturation * 1.45 + 0.05)
        let color = UIColor(hue: hue, saturation: boosted, brightness: min(0.95, max(0.3, brightness)), alpha: 1)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &alpha)
        return [Double(r), Double(g), Double(b)]
    }

    // MARK: VectorArithmetic

    static var zero: AmbientPalette { AmbientPalette(values: Array(repeating: 0, count: count)) }

    static func + (lhs: AmbientPalette, rhs: AmbientPalette) -> AmbientPalette {
        AmbientPalette(values: zip(lhs.values, rhs.values).map(+))
    }

    static func - (lhs: AmbientPalette, rhs: AmbientPalette) -> AmbientPalette {
        AmbientPalette(values: zip(lhs.values, rhs.values).map(-))
    }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }
}
