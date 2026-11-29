import SwiftUI
import UIKit

enum SwipeDirection: Equatable {
    /// Queue for deletion.
    case left
    /// Keep.
    case right
    /// Bonus action — its meaning comes from `SwipeDeckStyle` (album, compress…).
    case up

    /// Horizontal sign (0 for up).
    var sign: CGFloat {
        switch self {
        case .left: -1
        case .right: 1
        case .up: 0
        }
    }

    /// Edge of the card the color wash grows from.
    var leadingEdge: UnitPoint {
        switch self {
        case .left: .leading
        case .right: .trailing
        case .up: .top
        }
    }

    var trailingEdge: UnitPoint {
        switch self {
        case .left: .trailing
        case .right: .leading
        case .up: .bottom
        }
    }
}

/// Loaded data for one card.
struct SwipeCardContent {
    let image: UIImage
    /// Tiny copy of the image used for blurred bleeds (cheap to blur).
    let backdrop: UIImage?
    /// 3×3 average colors for the ambient background.
    let palette: AmbientPalette?
    var title: String?
    var subtitle: String?
    var isFavorite: Bool

    init(image: UIImage, title: String? = nil, subtitle: String? = nil, isFavorite: Bool = false) {
        self.image = image
        let aspect = image.size.width > 0 ? image.size.height / image.size.width : 1
        let backdrop = image.preparingThumbnail(of: CGSize(width: 48, height: 48 * aspect))
        self.backdrop = backdrop
        self.palette = AmbientPalette(image: backdrop ?? image)
        self.title = title
        self.subtitle = subtitle
        self.isFavorite = isFavorite
    }
}

/// A single photo card: blurred bleed, feathered full photo, caption,
/// a glare that follows the drag, and the delete / keep treatment.
/// `media` is layered right above the photo (e.g. a playing video) and under everything else.
struct SwipeCardView<Media: View>: View {
    let content: SwipeCardContent?
    var style: SwipeDeckStyle = .photos
    /// Where the card is heading while dragged (nil when idle or not on top).
    var decision: SwipeDirection? = nil
    /// Small line under the stamp, e.g. how much space the action frees.
    var decisionDetail: String? = nil
    /// 0…1 — how close the drag is to committing.
    var progress: CGFloat = 0
    /// Drag is past the threshold — the stamp "clicks" in.
    var isArmed: Bool = false
    /// -1…1 — horizontal tilt, drives the glare.
    var tilt: CGFloat = 0
    @ViewBuilder var media: () -> Media

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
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

                media()
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // Overlays never affect layout.
            .overlay(alignment: .bottom) {
                caption.opacity(1 - Double(progress))
            }
            .overlay {
                Color.clear.overlay { glare(size: geo.size) }
            }
            .overlay { tint }
            .overlay { stamp }
        }
        .clipShape(shape)
        .overlay { rim }
        .background { halo }
        .animation(.easeOut(duration: 0.3), value: content?.image)
    }

    // MARK: Photo

    private func photo(_ content: SwipeCardContent, size: CGSize) -> some View {
        let fitted = CardFit.fittedSize(content.image.size, in: size)

        return ZStack {
            if let backdrop = content.backdrop {
                Image(uiImage: backdrop)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 34)
                    .saturation(1.3)
                    .overlay(Color.black.opacity(0.18))
            }

            Image(uiImage: content.image)
                .resizable()
                .frame(width: fitted.width, height: fitted.height)
                .mask { CardFit.featherMask(fitted: fitted, in: size) }
        }
        .frame(width: size.width, height: size.height)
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
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    // MARK: Glare

    /// Soft diagonal light that slides across the card as it tilts.
    private func glare(size: CGSize) -> some View {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0), location: 0.35),
                .init(color: .white.opacity(0.28), location: 0.5),
                .init(color: .white.opacity(0), location: 0.65),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .frame(width: size.width * 2.4, height: size.height * 2.4)
        .offset(x: tilt * size.width * 0.5, y: tilt * size.height * 0.15)
        .blendMode(.softLight)
        .opacity(Double(min(1, abs(tilt) * 1.3)))
        .allowsHitTesting(false)
    }

    // MARK: Decision treatment

    /// Color wash over the WHOLE card, a touch stronger on the side it's heading to.
    @ViewBuilder
    private var tint: some View {
        if let decision {
            ZStack {
                style[decision].swatch.glow.opacity(0.3)
                LinearGradient(
                    colors: [style[decision].swatch.glow.opacity(0.35), style[decision].swatch.glow.opacity(0)],
                    startPoint: decision.leadingEdge,
                    endPoint: decision.trailingEdge
                )
            }
            .opacity(Double(progress))
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var stamp: some View {
        if let decision {
            VStack(spacing: DS.Spacing.s) {
                DSGlossyBadge(icon: style[decision].icon, swatch: style[decision].swatch, size: 96)
                VStack(spacing: 2) {
                    Text(style[decision].label)
                        .dsFont(DS.Typography.title)
                    if let decisionDetail, decisionDetail != style[decision].label {
                        Text(decisionDetail)
                            .dsFont(DS.Typography.headline)
                            .monospacedDigit()
                            .opacity(0.9)
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
            }
            .scaleEffect((0.55 + 0.45 * progress) * (isArmed ? 1.12 : 1))
            .rotationEffect(.degrees(Double(decision.sign) * -14 * Double(1 - progress)))
            .opacity(Double(progress))
            .animation(.spring(response: 0.28, dampingFraction: 0.45), value: isArmed)
            .allowsHitTesting(false)
        }
    }

    /// Hairline glass rim; turns into a colored border while deciding.
    private var rim: some View {
        ZStack {
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
            if let decision {
                shape
                    .strokeBorder(style[decision].swatch.gradient, lineWidth: 3)
                    .opacity(Double(progress))
            }
        }
        .allowsHitTesting(false)
    }

    /// Drop shadow + a colored glow around the card while deciding.
    private var halo: some View {
        ZStack {
            if let decision {
                shape
                    .fill(style[decision].swatch.gradient)
                    .blur(radius: 26)
                    .opacity(0.75 * Double(progress))
            }
            shape
                .fill(.black)
                .shadow(color: .black.opacity(0.28), radius: 26, x: 0, y: 16)
        }
    }
}

extension SwipeCardView where Media == EmptyView {
    init(
        content: SwipeCardContent?,
        style: SwipeDeckStyle = .photos,
        decision: SwipeDirection? = nil,
        decisionDetail: String? = nil,
        progress: CGFloat = 0,
        isArmed: Bool = false,
        tilt: CGFloat = 0
    ) {
        self.init(
            content: content, style: style, decision: decision, decisionDetail: decisionDetail,
            progress: progress, isArmed: isArmed, tilt: tilt
        ) { EmptyView() }
    }
}

// MARK: - Fitting

/// How a photo (or video) sits on the card: aspect-fit with feathered edges over a blurred bleed.
enum CardFit {
    static func fittedSize(_ image: CGSize, in container: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return container }
        let scale = min(container.width / image.width, container.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    /// Softens the edges that sit on the blurred bleed, so there's no hard "cut" line.
    @ViewBuilder
    static func featherMask(fitted: CGSize, in container: CGSize) -> some View {
        let feather: CGFloat = 28
        if fitted.height < container.height - 1 {
            let f = min(0.25, feather / fitted.height)
            LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: f),
                        .init(color: .black, location: 1 - f), .init(color: .clear, location: 1)],
                startPoint: .top, endPoint: .bottom
            )
        } else if fitted.width < container.width - 1 {
            let f = min(0.25, feather / fitted.width)
            LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: f),
                        .init(color: .black, location: 1 - f), .init(color: .clear, location: 1)],
                startPoint: .leading, endPoint: .trailing
            )
        } else {
            Color.black
        }
    }
}
