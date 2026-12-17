import SwiftUI
import UIKit

extension DS {
    /// Semantic colors. Neutral base — color lives in `DS.Swatch` gradients.
    enum Palette {
        // MARK: Backgrounds

        /// Screen background (slightly cool to match the brand blue).
        static let background = Color(light: 0xF2F3F8, dark: 0x07070B)
        /// Cards, sheets.
        static let surface = Color(light: 0xFFFFFF, dark: 0x14141B)
        /// Secondary fills: tags, secondary buttons, placeholders.
        static let surfaceMuted = Color(light: 0xE6E8F0, dark: 0x1D1D26)

        // MARK: Text

        static let textPrimary = Color(light: 0x0F1020, dark: 0xF4F4F8)
        static let textSecondary = Color(light: 0x676A7D, dark: 0x9A9CAE)
        static let textTertiary = Color(light: 0xA0A3B5, dark: 0x5D6073)
        /// Text placed on colored gradients.
        static let textOnColor = Color.white

        // MARK: Lines & depth

        static let hairline = Color(
            light: UIColor(white: 0, alpha: 0.06),
            dark: UIColor(white: 1, alpha: 0.08)
        )
        static let shadow = Color(
            light: UIColor(red: 0.12, green: 0.14, blue: 0.35, alpha: 0.10),
            dark: UIColor.clear
        )

        // MARK: Accent

        /// Primary interactive color (brand blue).
        static let accent = Color(light: 0x3B6BFF, dark: 0x6F8DFF)
        static let onAccent = Color.white

        // MARK: Status tints (icons, small badges)

        enum Tint {
            static let delete = Color(hex: 0xFF4D63)
            static let keep = Color(hex: 0x2FCB7A)
            static let sun = Color(hex: 0xFFC43D)
            /// Violet text/icon tint for the grape-themed screens (readable in both themes).
            static let grape = Color(light: 0x6A4BEF, dark: 0xBE9BFF)
            /// Coral-pink text/icon tint for the sunset-themed screens.
            static let sunset = Color(light: 0xE8436F, dark: 0xFF8FA6)
            /// Sky-blue text/icon tint for the sky-themed screens.
            static let sky = Color(light: 0x1F7CF0, dark: 0x7CCBFF)
            /// Teal text/icon tint for the lagoon-themed screens.
            static let lagoon = Color(light: 0x0E8F80, dark: 0x5CE6C2)
            /// «Мусорные фото».
            static let amber = Color(light: 0xC25A0C, dark: 0xFFB257)
            /// «Сейф».
            static let vault = Color(light: 0x3F4683, dark: 0xA9B2FF)
        }
    }

    /// Glossy multi-stop gradient used for tiles, badges and illustrations.
    struct Swatch: Hashable {
        let colors: [Color]

        /// Diagonal fill.
        var gradient: LinearGradient {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }

        /// Colored glow / shadow color.
        var glow: Color { colors.last ?? .black }

        /// Text and icons on a solid fill of this swatch. White by default; the light ones
        /// (mint, gold) take a deep ink of their own hue — white on them barely reads.
        var onFill: Color {
            switch self {
            case .keep: Color(hex: 0x053A1F)
            case .gold: Color(hex: 0x4A2A00)
            default: DS.Palette.onAccent
            }
        }

        /// Brand: sky blue → deep blue, the app icon's background.
        static let ocean = Swatch(colors: [Color(hex: 0x0AA6FF), Color(hex: 0x0A72FF), Color(hex: 0x0A45FF)])
        /// Warm coral → pink.
        static let sunset = Swatch(colors: [Color(hex: 0xFFA25F), Color(hex: 0xFF5F7E), Color(hex: 0xF0479A)])
        /// Mint → teal.
        static let lagoon = Swatch(colors: [Color(hex: 0x52E5B9), Color(hex: 0x1DBFA4), Color(hex: 0x1294A8)])
        /// Light sky → blue.
        static let sky = Swatch(colors: [Color(hex: 0x6EDBFF), Color(hex: 0x37A2FF), Color(hex: 0x2F6BFF)])
        /// Violet → magenta.
        static let grape = Swatch(colors: [Color(hex: 0xC07BFF), Color(hex: 0x8656FF), Color(hex: 0x5B45E8)])
        /// Honey → orange — «Мусорные фото».
        static let amber = Swatch(colors: [Color(hex: 0xFFC54D), Color(hex: 0xFF9533), Color(hex: 0xF2632A)])
        /// Badge red.
        static let delete = Swatch(colors: [Color(hex: 0xFF7A85), Color(hex: 0xFF3B57)])
        /// Badge green.
        static let keep = Swatch(colors: [Color(hex: 0x5BEA9E), Color(hex: 0x1FBF6E)])
        /// Warm gold — «Лучшие моменты», things worth remembering.
        static let gold = Swatch(colors: [Color(hex: 0xFFD86B), Color(hex: 0xFFB53D), Color(hex: 0xFF8F3D)])
        /// Periwinkle → indigo — «Сейф», private things under lock.
        static let vault = Swatch(colors: [Color(hex: 0xA3ACFF), Color(hex: 0x6872E0), Color(hex: 0x4A52C4)])
    }
}

// MARK: - Helpers

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    /// Dynamic color from two hex values.
    init(light: UInt32, dark: UInt32) {
        self.init(light: UIColor(hex: light), dark: UIColor(hex: dark))
    }

    /// Dynamic color that follows the current interface style.
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
