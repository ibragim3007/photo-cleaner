import SwiftUI

/// Custom glossy illustration for each mode, drawn in a `size × size` square.
struct ModeIllustration: View {
    let mode: AppMode
    var size: CGFloat
    var showsSparkles = false

    var body: some View {
        ZStack {
            switch mode {
            case .swipePhotos: swipe(kind: .photo)
            case .swipeVideos: swipe(kind: .video)
            case .compressPhotos: compress(kind: .photo)
            case .compressVideos: compress(kind: .video)
            case .similarPhotos: similar
            case .junkPhotos: junk
            }

            if showsSparkles {
                DSSparkles(size: size * 0.16)
                    .offset(x: size * 0.3, y: -size * 0.46)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // MARK: Swipe — fanned cards with delete / keep badges

    private func swipe(kind: DSMediaCard.Kind) -> some View {
        ZStack {
            DSMediaCard(kind: kind, width: size * 0.6)
                .rotationEffect(.degrees(-14))
                .offset(x: -size * 0.15, y: size * 0.05)
                .opacity(0.92)

            DSMediaCard(kind: kind, width: size * 0.64)
                .rotationEffect(.degrees(9))
                .offset(x: size * 0.1, y: -size * 0.02)

            DSGlossyBadge(systemName: "xmark", swatch: .delete, size: size * 0.24)
                .offset(x: -size * 0.36, y: size * 0.27)

            DSGlossyBadge(systemName: "heart.fill", swatch: .keep, size: size * 0.24)
                .offset(x: size * 0.37, y: -size * 0.24)
        }
    }

    // MARK: Compress — card inside a dashed "original size" outline

    private func compress(kind: DSMediaCard.Kind) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .strokeBorder(
                    .white.opacity(0.8),
                    style: StrokeStyle(lineWidth: max(1.5, size * 0.022), lineCap: .round, dash: [size * 0.055, size * 0.05])
                )
                .frame(width: size * 0.88, height: size * 0.72)

            ForEach(Corner.allCases, id: \.self) { corner in
                Image(systemName: "arrow.down.right")
                    .font(.system(size: size * 0.09, weight: .heavy))
                    .foregroundStyle(.white)
                    .rotationEffect(corner.rotation)
                    .offset(x: corner.sign.x * size * 0.34, y: corner.sign.y * size * 0.26)
            }

            DSMediaCard(kind: kind, width: size * 0.46)

            DSGlossyBadge(
                systemName: "arrow.down",
                swatch: mode.swatch,
                style: .light,
                size: size * 0.22
            )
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
            DSMediaCard(kind: .photo, width: size * 0.56)
                .rotationEffect(.degrees(-9))
                .offset(x: -size * 0.15, y: -size * 0.08)
                .opacity(0.9)

            DSMediaCard(kind: .photo, width: size * 0.56)
                .rotationEffect(.degrees(6))
                .offset(x: size * 0.13, y: size * 0.08)

            DSGlossyBadge(systemName: "checkmark", swatch: .keep, size: size * 0.22)
                .offset(x: size * 0.36, y: size * 0.27)
        }
    }

    // MARK: Junk — a dark frame behind a smeared photo, trash badge

    private var junk: some View {
        ZStack {
            DSMediaCard(kind: .photo, width: size * 0.54)
                .brightness(-0.45)
                .rotationEffect(.degrees(-12))
                .offset(x: -size * 0.16, y: -size * 0.06)
                .opacity(0.9)

            DSMediaCard(kind: .photo, width: size * 0.58)
                .blur(radius: size * 0.03)
                .rotationEffect(.degrees(7))
                .offset(x: size * 0.1, y: size * 0.06)

            DSGlossyBadge(systemName: "trash.fill", swatch: .delete, size: size * 0.24)
                .offset(x: size * 0.36, y: size * 0.27)
        }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 24) {
            ForEach(AppMode.allCases) { mode in
                ModeIllustration(mode: mode, size: 180, showsSparkles: true)
                    .padding(24)
                    .dsGlossy(mode.swatch)
            }
        }
        .padding()
    }
}
