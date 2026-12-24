import SwiftUI

/// Flat illustration for each mode, drawn in a `size × size` square — solid shapes in the
/// mode's color and white, like the app icon. No gradients, shadows or blur.
///
/// `ground` says what it sits on:
/// - `.fill` (default) — the mode's solid swatch tile: white cards with the picture in the swatch color;
/// - `.surface` — a neutral card or screen: cards in the swatch color with a white picture.
/// - `.muted` and `.accent` — single-color artwork for Home's grid and featured card.
struct ModeIllustration: View {
    enum Ground { case fill, surface, muted, accent }

    let mode: AppMode
    var size: CGFloat
    /// Kept for call-site compatibility; the flat style draws no sparkles.
    var showsSparkles = false
    var ground: Ground = .fill

    var body: some View {
        ZStack {
            switch mode {
            case .swipePhotos: swipe(kind: .photo)
            case .swipeVideos: swipe(kind: .video)
            case .compressPhotos: compress(kind: .photo)
            case .compressVideos: compress(kind: .video)
            case .similarPhotos: similar
            case .junkPhotos: junk
            case .livePhotos: live
            case .tournament: tournament
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // MARK: Colors

    private var swatch: DS.Swatch { ground == .accent ? .recommendation : mode.swatch }
    private var onColor: Bool { ground == .fill || ground == .accent }

    /// What the illustration sits on — used for the separating rings.
    private var groundColor: Color {
        switch ground {
        case .fill, .accent: swatch.fill
        case .surface: DS.Palette.surface
        case .muted: DS.Palette.surfaceMuted
        }
    }

    private var cardColor: Color {
        onColor ? swatch.onFill : swatch.fill
    }

    private var markColor: Color {
        onColor ? swatch.fill : swatch.onFill
    }

    /// Lines drawn straight on the ground (compress outline and arrows).
    private var lineColor: Color {
        onColor ? swatch.onFill : swatch.ink
    }

    // MARK: Swipe — two fanned cards with delete / keep badges

    private func swipe(kind: FlatCard.Kind) -> some View {
        ZStack {
            card(kind, width: size * 0.6)
                .rotationEffect(.degrees(-14))
                .offset(x: -size * 0.15, y: size * 0.05)

            card(kind, width: size * 0.64)
                .rotationEffect(.degrees(9))
                .offset(x: size * 0.1, y: -size * 0.02)

            badge("xmark", .delete, size: size * 0.24)
                .offset(x: -size * 0.36, y: size * 0.27)

            badge("heart.fill", .keep, size: size * 0.24)
                .offset(x: size * 0.37, y: -size * 0.24)
        }
    }

    // MARK: Compress — card inside a dashed "original size" outline

    private func compress(kind: FlatCard.Kind) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .strokeBorder(
                    lineColor,
                    style: StrokeStyle(lineWidth: max(1.5, size * 0.022), lineCap: .round, dash: [size * 0.055, size * 0.05])
                )
                .frame(width: size * 0.88, height: size * 0.72)

            ForEach(Corner.allCases, id: \.self) { corner in
                Image(systemName: "arrow.down.right")
                    .font(.system(size: size * 0.09, weight: .heavy))
                    .foregroundStyle(lineColor)
                    .rotationEffect(corner.rotation)
                    .offset(x: corner.sign.x * size * 0.34, y: corner.sign.y * size * 0.26)
            }

            card(kind, width: size * 0.46)

            badge("arrow.down", swatch, size: size * 0.22)
                .offset(x: size * 0.3, y: size * 0.27)
        }
    }

    private enum Corner: CaseIterable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var sign: CGPoint {
            switch self {
            case .topLeading: CGPoint(x: -1, y: -1)
            case .topTrailing: CGPoint(x: 1, y: -1)
            case .bottomLeading: CGPoint(x: -1, y: 1)
            case .bottomTrailing: CGPoint(x: 1, y: 1)
            }
        }

        /// Arrow points inward, toward the center.
        var rotation: Angle {
            switch self {
            case .topLeading: .degrees(0)
            case .topTrailing: .degrees(90)
            case .bottomTrailing: .degrees(180)
            case .bottomLeading: .degrees(270)
            }
        }
    }

    // MARK: Similar — two near-identical photos, best one marked

    private var similar: some View {
        ZStack {
            card(.photo, width: size * 0.56)
                .rotationEffect(.degrees(-9))
                .offset(x: -size * 0.15, y: -size * 0.08)

            card(.photo, width: size * 0.56)
                .rotationEffect(.degrees(6))
                .offset(x: size * 0.13, y: size * 0.08)

            badge("checkmark", .keep, size: size * 0.22)
                .offset(x: size * 0.36, y: size * 0.27)
        }
    }

    // MARK: Junk — a failed shot (tilted horizon) with a trash badge

    private var junk: some View {
        ZStack {
            card(.photo, width: size * 0.54)
                .rotationEffect(.degrees(-12))
                .offset(x: -size * 0.16, y: -size * 0.06)

            card(.blank, width: size * 0.58)
                .rotationEffect(.degrees(7))
                .offset(x: size * 0.1, y: size * 0.06)

            badge("trash.fill", .delete, size: size * 0.24)
                .offset(x: size * 0.36, y: size * 0.27)
        }
    }

    // MARK: Live — the frames around a shot fall away, the shot stays

    private var live: some View {
        ZStack {
            ForEach([-1.0, 1.0], id: \.self) { side in
                RoundedRectangle(cornerRadius: size * 0.1, style: .continuous)
                    .strokeBorder(
                        lineColor,
                        style: StrokeStyle(lineWidth: max(1.5, size * 0.022), lineCap: .round, dash: [size * 0.055, size * 0.05])
                    )
                    .frame(width: size * 0.42, height: size * 0.4)
                    .offset(x: side * size * 0.27)
            }

            card(.photo, width: size * 0.62)

            badge("checkmark", .keep, size: size * 0.22)
                .offset(x: size * 0.29, y: size * 0.25)
        }
    }

    // MARK: Tournament — two photos face to face, the winner crowned

    private var tournament: some View {
        ZStack {
            card(.photo, width: size * 0.5)
                .rotationEffect(.degrees(-6))
                .offset(x: -size * 0.22, y: size * 0.12)

            card(.photo, width: size * 0.56)
                .rotationEffect(.degrees(5))
                .offset(x: size * 0.17, y: size * 0.02)

            badge("crown.fill", .gold, size: size * 0.26)
                .offset(x: size * 0.19, y: -size * 0.26)
        }
    }

    // MARK: Parts

    private func card(_ kind: FlatCard.Kind, width: CGFloat) -> some View {
        FlatCard(kind: kind, width: width, card: cardColor, mark: markColor, ring: groundColor)
    }

    /// Round solid badge. On the mode's tile it is white with a colored symbol;
    /// on a neutral ground it is the badge color with a white symbol.
    private func badge(_ systemName: String, _ badgeSwatch: DS.Swatch, size side: CGFloat) -> some View {
        let badgeColor = ground == .muted || ground == .accent ? swatch : badgeSwatch
        let fill = onColor ? swatch.onFill : badgeColor.fill
        let symbol = onColor ? badgeColor.fill : badgeColor.onFill
        return Image(systemName: systemName)
            .font(.system(size: side * 0.44, weight: .heavy, design: .rounded))
            .foregroundStyle(symbol)
            .frame(width: side, height: side)
            .background(Circle().fill(fill))
            .overlay(Circle().strokeBorder(groundColor, lineWidth: max(1.5, side * 0.08)))
    }
}

/// A flat photo / video card: solid rounded rectangle with a simple picture mark.
/// A ring in the ground color separates overlapping cards without any shadow.
private struct FlatCard: View {
    enum Kind { case photo, video, blank }

    let kind: Kind
    let width: CGFloat
    let card: Color
    let mark: Color
    let ring: Color

    var body: some View {
        let height = width * 0.8
        let shape = RoundedRectangle(cornerRadius: width * 0.2, style: .continuous)

        ZStack {
            shape.fill(card)
            picture(width: width, height: height)
            shape.strokeBorder(ring, lineWidth: max(1.5, width * 0.04))
        }
        .frame(width: width, height: height)
    }

    @ViewBuilder
    private func picture(width w: CGFloat, height h: CGFloat) -> some View {
        switch kind {
        case .photo:
            // Sun and two hills in a window inset from the card's edge, like a framed photo.
            let inset = w * 0.1
            ZStack {
                Circle()
                    .fill(mark)
                    .frame(width: w * 0.15, height: w * 0.15)
                    .position(x: (w - inset * 2) * 0.76, y: (h - inset * 2) * 0.26)
                DSMountain(peak: CGPoint(x: 0.72, y: 0.55), spread: 0.4)
                    .fill(mark)
                DSMountain(peak: CGPoint(x: 0.32, y: 0.38), spread: 0.5)
                    .fill(mark)
            }
            .frame(width: w - inset * 2, height: h - inset * 2)
            .clipShape(RoundedRectangle(cornerRadius: w * 0.12, style: .continuous))
        case .video:
            Image(systemName: "play.fill")
                .font(.system(size: w * 0.26, weight: .black))
                .foregroundStyle(mark)
                .offset(x: w * 0.02)
        case .blank:
            // A tilted horizon — the accidental shot.
            Capsule()
                .fill(mark)
                .frame(width: w * 0.56, height: max(2, w * 0.07))
                .rotationEffect(.degrees(-18))
        }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 24) {
            ForEach(AppMode.allCases) { mode in
                HStack(spacing: 24) {
                    ModeIllustration(mode: mode, size: 140)
                        .padding(20)
                        .dsTile(mode.swatch)
                    ModeIllustration(mode: mode, size: 140, ground: .surface)
                        .padding(20)
                        .dsSurface()
                }
            }
        }
        .padding()
    }
    .dsScreenBackground()
}
