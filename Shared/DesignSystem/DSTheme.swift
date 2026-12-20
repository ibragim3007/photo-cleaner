import SwiftUI
import UIKit

// MARK: - CleanMe Theme
//
// The one file with every visual decision of the app — colors, type, spacing, radii,
// sizes and motion. Feature code never hardcodes any of these: it reads `DS.*`.
//
// The look follows the app icon: one confident brand blue, white, bold rounded type.
// Everything is flat — no gradients, no glows, no shadows, no blur, no glass sheens.
// Depth comes only from the step between `background` → `surface` → `surfaceMuted`
// and, where a card sits on a same-colored ground, a hairline border.
//
// Every color is defined for both the light and the dark theme and was picked for contrast:
// - `textPrimary` / `textSecondary` read on `background`, `surface` and `surfaceMuted`;
// - `onAccent` / `Swatch.onFill` read on `accent` / `Swatch.fill` (white or a deep ink);
// - `Swatch.ink` is the swatch's color for text and icons on neutral grounds;
// - `Swatch.soft` is a quiet tinted ground for an icon or chip drawn in `ink`.

extension DS {

    // MARK: - Palette

    enum Palette {
        // MARK: Grounds

        /// Screen background — pure white in light, like the icon's lettering.
        static let background = Color(light: 0xFFFFFF, dark: 0x0B0C0F)
        /// Cards, rows, chips. White on white in light — always outlined with `hairline`
        /// (`.dsSurface` does it); a raised grey in dark.
        static let surface = Color(light: 0xFFFFFF, dark: 0x17181C)
        /// Secondary fills: tags, secondary buttons, placeholders, tracks, plates inside a card.
        static let surfaceMuted = Color(light: 0xF2F3F6, dark: 0x24262B)
        /// Pressed / selected row fill.
        static let surfacePressed = Color(light: 0xE8EAEE, dark: 0x2E3036)
        /// Sheets and modal panels: white in light, a raised grey in dark.
        static let sheet = Color(light: 0xFFFFFF, dark: 0x17181C)

        // MARK: Text

        static let textPrimary = Color(light: 0x0D1016, dark: 0xF4F5F7)
        static let textSecondary = Color(light: 0x5B6270, dark: 0x9EA3AD)
        static let textTertiary = Color(light: 0x979DA8, dark: 0x656A74)
        /// Text and icons placed on a brand / swatch fill.
        static let textOnColor = Color.white

        // MARK: Lines

        /// Card borders and dividers — the edge of every white card in light (≈ #E4E6EA).
        static let hairline = Color(
            light: UIColor(hex: 0x1A2333, alpha: 0.11),
            dark: UIColor(white: 1, alpha: 0.09)
        )
        /// A stronger line: input borders, unselected rings, dashed outlines.
        static let stroke = Color(
            light: UIColor(white: 0, alpha: 0.16),
            dark: UIColor(white: 1, alpha: 0.18)
        )
        /// Dim behind modal content and on top of photos under text.
        static let scrim = Color(
            light: UIColor(white: 0, alpha: 0.45),
            dark: UIColor(white: 0, alpha: 0.6)
        )

        // MARK: Brand

        /// The app icon's blue. Fills: primary buttons, selection, progress.
        static let accent = Color(light: 0x095FF2, dark: 0x2F78FF)
        /// Accent for text, links and icons on neutral grounds (lighter in dark for contrast).
        static let accentInk = Color(light: 0x095FF2, dark: 0x6EA2FF)
        /// Quiet accent ground behind an accent icon or a selected chip.
        static let accentSoft = Color(
            light: UIColor(hex: 0x095FF2, alpha: 0.10),
            dark: UIColor(hex: 0x2F78FF, alpha: 0.20)
        )
        static let onAccent = Color.white

        // MARK: Status tints (text and icons on neutral grounds)

        enum Tint {
            static let delete = Swatch.delete.ink
            static let keep = Swatch.keep.ink
            static let sun = Swatch.gold.ink
            static let grape = Swatch.grape.ink
            static let sunset = Swatch.sunset.ink
            static let sky = Swatch.sky.ink
            static let lagoon = Swatch.lagoon.ink
            static let amber = Swatch.amber.ink
            static let vault = Swatch.vault.ink
        }
    }

    // MARK: - Swatch

    /// A feature color: one flat fill plus the matching ink and soft ground.
    /// Used for mode tiles, badges, icons and category markers. Never a gradient.
    struct Swatch: Hashable {
        let name: String
        /// Solid fill for a tile, badge or button.
        let fill: Color
        /// The color for text and icons on neutral grounds.
        let ink: Color
        /// Quiet tinted ground for an icon / chip drawn in `ink`.
        let soft: Color
        /// Text and icons on `fill`.
        let onFill: Color

        init(_ name: String, fill: (UInt32, UInt32), ink: (UInt32, UInt32), onFill: Color = .white) {
            self.name = name
            self.fill = Color(light: fill.0, dark: fill.1)
            self.ink = Color(light: ink.0, dark: ink.1)
            self.soft = Color(
                light: UIColor(hex: fill.0, alpha: 0.12),
                dark: UIColor(hex: fill.1, alpha: 0.22)
            )
            self.onFill = onFill
        }

        static func == (a: Swatch, b: Swatch) -> Bool { a.name == b.name }
        func hash(into hasher: inout Hasher) { hasher.combine(name) }

        /// Brand — the app icon's blue.
        static let ocean = Swatch("ocean", fill: (0x095FF2, 0x2F78FF), ink: (0x095FF2, 0x6EA2FF))
        /// Home's large recommendation card keeps white captions legible in dark mode.
        static let recommendation = Swatch("recommendation", fill: (0x095FF2, 0x185AD1), ink: (0x095FF2, 0x6EA2FF))
        /// Sky blue — video.
        static let sky = Swatch("sky", fill: (0x0A84D6, 0x1A8FE0), ink: (0x0A72BA, 0x6CC0FF))
        /// Violet.
        static let grape = Swatch("grape", fill: (0x6B4EEA, 0x7A62F2), ink: (0x5B3FDB, 0xB4A2FF))
        /// Coral pink.
        static let sunset = Swatch("sunset", fill: (0xE23E68, 0xE84B73), ink: (0xD02D58, 0xFF8FA8))
        /// Teal.
        static let lagoon = Swatch("lagoon", fill: (0x0B917C, 0x13A08A), ink: (0x08806D, 0x5FE0C6))
        /// Orange — «Мусорные фото».
        static let amber = Swatch("amber", fill: (0xE0700A, 0xE87A12), ink: (0xB85A06, 0xFFB15C))
        /// Red — delete, destructive.
        static let delete = Swatch("delete", fill: (0xE5383B, 0xEE4245), ink: (0xD42E31, 0xFF7275))
        /// Green — keep, success.
        static let keep = Swatch("keep", fill: (0x1D9E5C, 0x22A865), ink: (0x15864C, 0x5FD99A))
        /// Gold — «Лучшие моменты», Premium. Deep ink on the light fill.
        static let gold = Swatch("gold", fill: (0xF2B10F, 0xF2B10F), ink: (0xA66F00, 0xFFC94D), onFill: Color(hex: 0x2E1F00))
        /// Indigo — «Сейф».
        static let vault = Swatch("vault", fill: (0x4C55CF, 0x5E67E0), ink: (0x3F48BF, 0xAAB1FF))
        /// Slate — neutral, «оставить как есть».
        static let neutral = Swatch("neutral", fill: (0x7A8190, 0x5A5F6A), ink: (0x5B6270, 0x9EA3AD))
    }

    // MARK: - Typography

    /// A text style = font + tracking + case. Built on Dynamic Type text styles.
    /// Headings are SF Pro Rounded, heavy like the icon's wordmark; running text is SF Pro.
    struct TextStyle {
        let font: Font
        let tracking: CGFloat
        var uppercase: Bool = false
    }

    enum Typography {
        /// 34pt rounded heavy — screen hero titles.
        static let display = TextStyle(font: .system(.largeTitle, design: .rounded, weight: .heavy), tracking: -0.6)
        /// 22pt rounded bold — big tile / empty state titles.
        static let title = TextStyle(font: .system(.title2, design: .rounded, weight: .bold), tracking: -0.4)
        /// 20pt rounded bold — tile titles.
        static let cardTitle = TextStyle(font: .system(.title3, design: .rounded, weight: .bold), tracking: -0.3)
        /// 17pt rounded semibold — section headers, list titles.
        static let headline = TextStyle(font: .system(.headline, design: .rounded, weight: .semibold), tracking: -0.2)
        /// 17pt regular — running text.
        static let body = TextStyle(font: .system(.body), tracking: -0.2)
        /// 15pt regular — supporting text.
        static let callout = TextStyle(font: .system(.subheadline), tracking: -0.1)
        /// 13pt medium — captions, chips.
        static let caption = TextStyle(font: .system(.footnote, weight: .medium), tracking: 0)
        /// 11pt semibold uppercase — eyebrows, tags.
        static let overline = TextStyle(font: .system(.caption2, weight: .semibold), tracking: 0.8, uppercase: true)
        /// 17pt rounded bold — button labels.
        static let button = TextStyle(font: .system(.headline, design: .rounded, weight: .bold), tracking: -0.2)
        /// Big numbers: stats, sizes, counters. Rounded heavy, monospaced digits.
        static let number = TextStyle(font: .system(.title, design: .rounded, weight: .heavy).monospacedDigit(), tracking: -0.5)
    }

    // MARK: - Spacing

    /// 4pt grid. Pick the closest token — never use raw numbers.
    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48

        /// Horizontal screen inset.
        static let screen: CGFloat = m
        /// Gap between bento tiles.
        static let grid: CGFloat = s
    }

    // MARK: - Radius

    /// Corner radii. Always used with `style: .continuous`.
    enum Radius {
        /// Tags, small controls.
        static let s: CGFloat = 8
        /// Icon badges, thumbnails.
        static let m: CGFloat = 14
        /// Cards.
        static let l: CGFloat = 22
        /// Bento tiles, hero media.
        static let xl: CGFloat = 28
    }

    // MARK: - Line

    enum Line {
        /// Hairline borders — use `1 / displayScale` where the scale is known.
        static let hairline: CGFloat = 1
        /// Selection rings, focused borders.
        static let emphasis: CGFloat = 2
    }

    // MARK: - Size

    enum Size {
        static let iconBadge: CGFloat = 44
        static let iconBadgeLarge: CGFloat = 72
        static let buttonHeight: CGFloat = 56
        static let brandMark: CGFloat = 34
    }

    // MARK: - Opacity

    enum Opacity {
        /// Disabled controls.
        static let disabled: Double = 0.35
        /// Pressed controls.
        static let pressed: Double = 0.85
    }

    // MARK: - Motion

    enum Motion {
        /// Press feedback on buttons and cards.
        static let press = Animation.spring(response: 0.26, dampingFraction: 0.72)
        /// Default UI transitions.
        static let standard = Animation.spring(response: 0.4, dampingFraction: 0.86)
        /// Screen content entrance.
        static let entrance = Animation.spring(response: 0.6, dampingFraction: 0.82)
        /// Delay between staggered items.
        static let stagger: Double = 0.06
    }
}

// MARK: - Text style application

extension View {
    /// Applies a design-system text style.
    func dsFont(_ style: DS.TextStyle) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .textCase(style.uppercase ? .uppercase : nil)
    }
}

// MARK: - Color helpers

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
