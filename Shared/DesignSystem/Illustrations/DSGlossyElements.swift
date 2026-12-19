import SwiftUI

/// Flat white "photo frame" — the core brand glyph, like the app icon: a solid white frame
/// around a simple flat picture. Scales from a single `width`; height is 0.8 × width.
///
/// It is white in both themes because it sits on colored tiles. Where two cards overlap
/// on the same color, pass `outline` (usually the tile's color) to keep their edges apart.
struct DSMediaCard: View {
    enum Kind { case photo, video }

    let kind: Kind
    var width: CGFloat
    /// Optional edge, drawn outside the frame, that separates overlapping cards.
    var outline: Color? = nil

    var body: some View {
        let height = width * 0.8
        let radius = width * 0.2
        let inset = width * 0.085
        let frame = RoundedRectangle(cornerRadius: radius, style: .continuous)

        ZStack {
            frame.fill(DS.Palette.textOnColor)

            content
                .clipShape(RoundedRectangle(cornerRadius: radius - inset * 0.7, style: .continuous))
                .padding(inset)
        }
        .frame(width: width, height: height)
        .background {
            if let outline {
                let edge = max(1.5, width * 0.03)
                RoundedRectangle(cornerRadius: radius + edge, style: .continuous)
                    .fill(outline)
                    .padding(-edge)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .photo: photo
        case .video: video
        }
    }

    /// Sky, sun and two mountains — three flat colors.
    private var photo: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Self.sky

                Circle()
                    .fill(DS.Swatch.gold.fill)
                    .frame(width: w * 0.24, height: w * 0.24)
                    .position(x: w * 0.75, y: h * 0.3)

                DSMountain(peak: CGPoint(x: 0.7, y: 0.5), spread: 0.42)
                    .fill(DS.Swatch.sky.fill)

                DSMountain(peak: CGPoint(x: 0.34, y: 0.38), spread: 0.52)
                    .fill(DS.Swatch.ocean.fill)
            }
        }
    }

    /// A white play disc on a solid violet frame.
    private var video: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                DS.Swatch.grape.fill

                Circle()
                    .fill(DS.Palette.textOnColor)
                    .frame(width: w * 0.34, height: w * 0.34)

                Image(systemName: "play.fill")
                    .font(.system(size: w * 0.15, weight: .black))
                    .foregroundStyle(DS.Swatch.grape.fill)
                    .offset(x: w * 0.012)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    /// Pale sky: the brand blue's quiet ground, laid over the white frame.
    private static var sky: some View {
        ZStack {
            DS.Palette.textOnColor
            DS.Swatch.sky.soft
        }
    }
}

/// Round flat badge with an SF Symbol or a custom `DSGlyph`.
/// `.filled` is a solid swatch disc with a white ring and a white icon (a sticker that
/// reads on colored tiles and photos); `.light` is a quiet tinted disc with an `ink` icon.
struct DSGlossyBadge: View {
    enum Style { case filled, light }
    enum Icon: Hashable {
        case symbol(String)
        case glyph(DSGlyph)
    }

    let icon: Icon
    let swatch: DS.Swatch
    var style: Style = .filled
    var size: CGFloat

    init(icon: Icon, swatch: DS.Swatch, style: Style = .filled, size: CGFloat) {
        self.icon = icon
        self.swatch = swatch
        self.style = style
        self.size = size
    }

    init(systemName: String, swatch: DS.Swatch, style: Style = .filled, size: CGFloat) {
        self.init(icon: .symbol(systemName), swatch: swatch, style: style, size: size)
    }

    init(glyph: DSGlyph, swatch: DS.Swatch, style: Style = .filled, size: CGFloat) {
        self.init(icon: .glyph(glyph), swatch: swatch, style: style, size: size)
    }

    private var iconColor: Color {
        style == .filled ? swatch.onFill : swatch.ink
    }

    var body: some View {
        iconView
            .frame(width: size, height: size)
            .background {
                if style == .filled {
                    Circle()
                        .fill(swatch.fill)
                        .overlay(Circle().strokeBorder(DS.Palette.textOnColor, lineWidth: size * 0.07))
                } else {
                    Circle().fill(swatch.soft)
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
                .foregroundStyle(iconColor)
        case .glyph(let glyph):
            // Heavier stroke so glyphs sit next to heavy SF Symbols.
            DSGlyphView(glyph: glyph, size: size * 0.5, weight: 0.13, color: iconColor)
        }
    }
}

/// Two flat white sparkles, as on the app icon. No glow.
struct DSSparkles: View {
    var size: CGFloat

    var body: some View {
        ZStack {
            DSSparkle()
                .fill(DS.Palette.textOnColor)
                .frame(width: size, height: size)
            DSSparkle()
                .fill(DS.Palette.textOnColor)
                .frame(width: size * 0.5, height: size * 0.5)
                .offset(x: size * 0.62, y: size * 0.5)
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: DS.Spacing.m) {
        DSMediaCard(kind: .photo, width: 96)
        DSMediaCard(kind: .video, width: 96)
        DSGlossyBadge(systemName: "xmark", swatch: .delete, size: 40)
        DSGlossyBadge(systemName: "heart.fill", swatch: .keep, style: .light, size: 40)
        DSSparkles(size: 20)
    }
    .padding(DS.Spacing.l)
    .dsTile(.ocean)
    .padding()
}
