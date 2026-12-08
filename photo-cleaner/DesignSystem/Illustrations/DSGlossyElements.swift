import SwiftUI

/// Glossy white "photo frame" — the core brand glyph (see app icon).
/// Scales from a single `width`; height is 0.8 × width.
struct DSMediaCard: View {
    enum Kind { case photo, video }

    let kind: Kind
    var width: CGFloat

    var body: some View {
        let height = width * 0.8
        let radius = width * 0.2
        let inset = width * 0.085
        let frame = RoundedRectangle(cornerRadius: radius, style: .continuous)

        ZStack {
            frame.fill(
                LinearGradient(
                    colors: [.white, Color(hex: 0xE2E8FF)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            content
                .clipShape(RoundedRectangle(cornerRadius: radius - inset * 0.7, style: .continuous))
                .padding(inset)

            frame.strokeBorder(.white, lineWidth: max(1, width * 0.012))
        }
        .frame(width: width, height: height)
        .shadow(color: Color(hex: 0x14184A).opacity(0.28), radius: width * 0.09, x: 0, y: width * 0.06)
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .photo: photo
        case .video: video
        }
    }

    private var photo: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0xE3F1FF), Color(hex: 0xA6D0FF)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0xFFE680), Color(hex: 0xFFAE2B)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: w * 0.24, height: w * 0.24)
                    .position(x: w * 0.75, y: h * 0.3)

                DSMountain(peak: CGPoint(x: 0.7, y: 0.5), spread: 0.42)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x8CCBFF), Color(hex: 0x4E9BFF)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                DSMountain(peak: CGPoint(x: 0.34, y: 0.38), spread: 0.52)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x5AA8FF), Color(hex: 0x2563F5)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
        }
    }

    private var video: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x6A58F0), Color(hex: 0x2C2470)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                // Film perforation.
                VStack {
                    perforation(width: w)
                    Spacer()
                    perforation(width: w)
                }
                .padding(.vertical, h * 0.07)

                Circle()
                    .fill(.white)
                    .frame(width: w * 0.34, height: w * 0.34)
                    .shadow(color: .black.opacity(0.25), radius: w * 0.04, y: w * 0.02)

                Image(systemName: "play.fill")
                    .font(.system(size: w * 0.15, weight: .black))
                    .foregroundStyle(Color(hex: 0x5B4BD6))
                    .offset(x: w * 0.012)
            }
        }
    }

    private func perforation(width w: CGFloat) -> some View {
        HStack(spacing: w * 0.07) {
            ForEach(0..<6, id: \.self) { _ in
                RoundedRectangle(cornerRadius: w * 0.015, style: .continuous)
                    .fill(.white.opacity(0.35))
                    .frame(width: w * 0.08, height: w * 0.045)
            }
        }
    }
}

/// Round glossy badge with an SF Symbol or a custom `DSGlyph`.
/// `.filled` uses the swatch gradient, `.light` is white with a tinted icon.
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

    private var iconStyle: AnyShapeStyle {
        style == .filled ? AnyShapeStyle(.white) : AnyShapeStyle(swatch.gradient)
    }

    var body: some View {
        iconView
            .frame(width: size, height: size)
            .background {
                // Baked: badges grow and shrink with the swipe, and a gradient-filled shape
                // would be repainted on the CPU at every new scale.
                if style == .filled {
                    swatch.bakedGradient.clipShape(Circle())
                } else {
                    Circle().fill(.white)
                }
            }
            .overlay {
                Circle().strokeBorder(.white, lineWidth: size * 0.08)
            }
            .shadow(color: (style == .filled ? swatch.glow : .black).opacity(0.3), radius: size * 0.22, x: 0, y: size * 0.1)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size * 0.44, weight: .heavy, design: .rounded))
                .foregroundStyle(iconStyle)
        case .glyph(let glyph):
            // Heavier stroke so glyphs sit next to heavy SF Symbols.
            DSGlyphView(glyph: glyph, size: size * 0.5, weight: 0.13, style: iconStyle)
        }
    }
}

/// Cluster of white sparkles for decoration.
struct DSSparkles: View {
    var size: CGFloat

    var body: some View {
        ZStack {
            DSSparkle()
                .fill(.white)
                .frame(width: size, height: size)
            DSSparkle()
                .fill(.white.opacity(0.85))
                .frame(width: size * 0.5, height: size * 0.5)
                .offset(x: size * 0.62, y: size * 0.5)
        }
        .shadow(color: .white.opacity(0.6), radius: size * 0.15)
        .accessibilityHidden(true)
    }
}
