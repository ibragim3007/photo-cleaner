import SwiftUI

extension DS {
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

    /// Corner radii. Always used with `style: .continuous`.
    enum Radius {
        /// Tags, small controls.
        static let s: CGFloat = 8
        /// Icon badges, thumbnails.
        static let m: CGFloat = 14
        /// Cards.
        static let l: CGFloat = 24
        /// Bento tiles, hero media.
        static let xl: CGFloat = 30
    }

    enum Size {
        static let iconBadge: CGFloat = 44
        static let iconBadgeLarge: CGFloat = 72
        static let buttonHeight: CGFloat = 56
        /// Height of a regular bento tile; the hero tile spans two rows.
        static let tile: CGFloat = 168
        static let brandMark: CGFloat = 34
    }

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
