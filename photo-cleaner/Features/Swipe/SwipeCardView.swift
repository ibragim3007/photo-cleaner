import SwiftUI
import UIKit

enum SwipeDirection: Equatable {
    case left, right

    var sign: CGFloat { self == .left ? -1 : 1 }
    var swatch: DS.Swatch { self == .left ? .delete : .keep }
    var symbol: String { self == .left ? "xmark" : "heart.fill" }
    var label: String { self == .left ? "Удалить" : "Оставить" }
}

/// Loaded data for one card.
struct SwipeCardContent {
    let image: UIImage
    /// Tiny copy of the image used for blurred backdrops (cheap to blur).
    let backdrop: UIImage?
    var title: String?
    var subtitle: String?
    var isFavorite: Bool

    init(image: UIImage, title: String? = nil, subtitle: String? = nil, isFavorite: Bool = false) {
        self.image = image
        let aspect = image.size.width > 0 ? image.size.height / image.size.width : 1
        self.backdrop = image.preparingThumbnail(of: CGSize(width: 48, height: 48 * aspect))
        self.title = title
        self.subtitle = subtitle
        self.isFavorite = isFavorite
    }
}

/// A single photo card: blurred bleed backdrop, full photo, caption,
/// a holographic glare that follows the drag and the delete / keep stamp.
struct SwipeCardView: View {
    let content: SwipeCardContent?
    /// Where the card is heading while dragged (nil when idle or not on top).
    var decision: SwipeDirection? = nil
    /// 0…1 — how close the drag is to committing.
    var progress: CGFloat = 0
    /// -1…1 — horizontal tilt, drives the glare.
    var tilt: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

        GeometryReader { geo in
            ZStack {
                Color(hex: 0x101017)

                if let content {
                    photo(content, size: geo.size)
                        .transition(.opacity)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // Overlays never affect layout, so the oversized glare can't push the caption off-card.
            .overlay(alignment: .bottom) {
                caption
                    .opacity(1 - Double(progress))
            }
            .overlay {
                Color.clear.overlay { glare(size: geo.size) }
            }
            .overlay { stamp }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.5), .white.opacity(0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        }
        .background {
            shape
                .fill(.black)
                .shadow(color: .black.opacity(0.3), radius: 28, x: 0, y: 18)
        }
        .animation(.easeOut(duration: 0.25), value: content?.image)
    }

    // MARK: Photo

    private func photo(_ content: SwipeCardContent, size: CGSize) -> some View {
        ZStack {
            if let backdrop = content.backdrop {
                Image(uiImage: backdrop)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 30)
                    .saturation(1.4)
                    .overlay(Color.black.opacity(0.2))
            }

            Image(uiImage: content.image)
                .resizable()
                .scaledToFit()
                .frame(width: size.width, height: size.height)
        }
    }

    // MARK: Caption

    @ViewBuilder
    private var caption: some View {
        if let content, content.title != nil || content.subtitle != nil {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    if let title = content.title {
                        Text(title)
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(.white)
                    }
                    if let subtitle = content.subtitle {
                        Text(subtitle)
                            .dsFont(DS.Typography.caption)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                Spacer()
                if content.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(DS.Spacing.xs)
                        .background(Circle().fill(.white.opacity(0.18)))
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 6, y: 1)
            .padding(DS.Spacing.l)
            .padding(.top, DS.Spacing.xxxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.6)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    // MARK: Glare

    /// Diagonal light band that slides across the card as it tilts.
    private func glare(size: CGSize) -> some View {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0), location: 0.3),
                .init(color: .white.opacity(0.35), location: 0.5),
                .init(color: .white.opacity(0), location: 0.7),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .frame(width: size.width * 2, height: size.height * 2)
        .offset(x: tilt * size.width * 0.6, y: tilt * size.height * 0.2)
        .blendMode(.plusLighter)
        .opacity(Double(min(1, abs(tilt) * 1.4)) * 0.6)
        .allowsHitTesting(false)
    }

    // MARK: Stamp

    @ViewBuilder
    private var stamp: some View {
        if let decision {
            ZStack {
                LinearGradient(
                    colors: [decision.swatch.glow.opacity(0.6), decision.swatch.glow.opacity(0)],
                    startPoint: decision == .left ? .leading : .trailing,
                    endPoint: decision == .left ? .trailing : .leading
                )

                VStack(spacing: DS.Spacing.s) {
                    DSGlossyBadge(systemName: decision.symbol, swatch: decision.swatch, size: 96)
                    Text(decision.label)
                        .dsFont(DS.Typography.title)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                }
                .scaleEffect(0.55 + 0.45 * progress)
                .rotationEffect(.degrees(Double(decision.sign) * -14 * Double(1 - progress)))
            }
            .opacity(Double(progress))
            .allowsHitTesting(false)
        }
    }
}
