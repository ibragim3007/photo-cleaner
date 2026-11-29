import SwiftUI

extension DS {
    /// A text style = font + tracking + case. Built on Dynamic Type text styles,
    /// so every style scales with the user's accessibility settings.
    ///
    /// Headings use SF Pro Rounded to echo the soft, glossy brand shapes;
    /// running text stays in SF Pro for legibility.
    struct TextStyle {
        let font: Font
        let tracking: CGFloat
        var uppercase: Bool = false
    }

    enum Typography {
        /// 34pt rounded bold — screen hero titles.
        static let display = TextStyle(font: .system(.largeTitle, design: .rounded, weight: .bold), tracking: -0.6)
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
        static let overline = TextStyle(font: .system(.caption2, weight: .semibold), tracking: 1.1, uppercase: true)
        /// 17pt rounded semibold — button labels.
        static let button = TextStyle(font: .system(.headline, design: .rounded, weight: .semibold), tracking: -0.2)
    }
}

extension View {
    /// Applies a design-system text style.
    func dsFont(_ style: DS.TextStyle) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .textCase(style.uppercase ? .uppercase : nil)
    }
}
