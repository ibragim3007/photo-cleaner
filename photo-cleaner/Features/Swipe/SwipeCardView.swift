import Photos
import SwiftUI
import UIKit

enum SwipeDirection: Hashable, CaseIterable {
    /// Queue for deletion.
    case left
    /// Keep.
    case right
    /// Bonus actions — their meaning comes from `SwipeDeckStyle` (album, compress…).
    case up
    case down

    /// Horizontal sign (0 for vertical swipes).
    var sign: CGFloat {
        switch self {
        case .left: -1
        case .right: 1
        case .up, .down: 0
        }
    }

    /// Vertical sign (0 for horizontal swipes).
    var verticalSign: CGFloat {
        switch self {
        case .up: -1
        case .down: 1
        case .left, .right: 0
        }
    }

    var isVertical: Bool { verticalSign != 0 }

    /// Edge of the card the color wash grows from.
    var leadingEdge: UnitPoint {
        switch self {
        case .left: .leading
        case .right: .trailing
        case .up: .top
        case .down: .bottom
        }
    }

    var trailingEdge: UnitPoint {
        switch self {
        case .left: .trailing
        case .right: .leading
        case .up: .bottom
        case .down: .top
        }
    }
}

/// Loaded data for one card.
///
/// Screens hand over the raw photo; the deck then bakes it (off the main thread) into the
/// finished card artwork — bleed + feathered photo in one bitmap — and replaces `image` with it.
struct SwipeCardContent {
    /// The photo, or the finished card artwork once `renderedSize` is set.
    var image: UIImage
    /// 3×3 average colors for the ambient background (set when the card is baked).
    var palette: AmbientPalette?
    /// Tiny blurred bleed behind the photo (set when the card is baked).
    var bleed: UIImage?
    /// Card size (points) `image` was baked for; nil while it's still the raw photo.
    var renderedSize: CGSize?
    /// Keep the source handle, never a second decoded photo in the pile or undo cache.
    let zoomAsset: PHAsset?
    var title: String?
    var subtitle: String?
    var isFavorite: Bool

    /// Cheap on purpose: all heavy image work happens later, in `SwipeCardRenderer`.
    init(image: UIImage, zoomAsset: PHAsset? = nil, title: String? = nil, subtitle: String? = nil, isFavorite: Bool = false) {
        self.image = image
        self.zoomAsset = zoomAsset
        self.title = title
        self.subtitle = subtitle
        self.isFavorite = isFavorite
    }
}

/// A single photo card: the baked photo, a caption, and the flat delete / keep treatment.
/// `media` is layered right above the photo (e.g. a playing video) and under everything else.
/// Media layered on a card can ask it to tuck the caption away, e.g. while a video is scrubbed.
struct SwipeCardCaptionHiddenKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// Controls the media puts on the card above its caption and shade, e.g. a video timeline,
/// so they stay crisp. Still a child of the card: its gestures win over the swipe.
struct SwipeCardChromeKey: PreferenceKey {
    static let defaultValue: AnyView? = nil

    static func reduce(value: inout AnyView?, nextValue: () -> AnyView?) {
        value = nextValue() ?? value
    }
}

struct SwipeCardView<Media: View>: View {
    let content: SwipeCardContent?
    var style: SwipeDeckStyle = .photos
    var compactCaption = false
    /// Where the card is heading while dragged (nil when idle or not on top).
    var decision: SwipeDirection? = nil
    /// Small line under the stamp, e.g. how much space the action frees.
    var decisionDetail: String? = nil
    /// 0…1 — how close the drag is to committing.
    var progress: CGFloat = 0
    /// Drag is past the threshold — the stamp "clicks" in.
    var isArmed: Bool = false
    /// 0…1 — dimming for cards lower in the pile (a plain overlay, not a color filter).
    var dimming: CGFloat = 0
    /// Loading failed: show a still placeholder instead of a spinner that never stops.
    var isUnavailable: Bool = false
    @ViewBuilder var media: () -> Media

    /// Media asked to keep the bottom clear (e.g. a video is being scrubbed).
    @State private var isCaptionHidden = false
    @Environment(\.displayScale) private var displayScale

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                DS.Palette.surfaceMuted

                if let content {
                    photo(content, size: geo.size)
                        .transition(.opacity)
                } else if isUnavailable {
                    Image(systemName: "photo")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(DS.Palette.textTertiary)
                } else {
                    ProgressView()
                        .tint(DS.Palette.textSecondary)
                }

                media()
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onPreferenceChange(SwipeCardCaptionHiddenKey.self) { hidden in
                withAnimation(.easeOut(duration: 0.2)) { isCaptionHidden = hidden }
            }
            // Overlays never affect layout. The caption is only a picture: touches pass
            // through it to the media underneath (e.g. a video timeline).
            .overlay(alignment: .bottom) {
                caption
                    .opacity(isCaptionHidden ? 0 : 1 - Double(progress))
                    .allowsHitTesting(false)
            }
            .overlayPreferenceValue(SwipeCardChromeKey.self, alignment: .bottom) { chrome in
                chrome.opacity(1 - Double(progress))
            }
            .overlay { tint }
            .overlay {
                if dimming > 0.001 {
                    DS.Palette.scrim.opacity(Double(min(1, dimming))).allowsHitTesting(false)
                }
            }
            .overlay { stamp }
        }
        .clipShape(shape)
        .overlay { rim }
        .animation(.easeOut(duration: 0.3), value: content?.image)
    }

    // MARK: Photo

    /// Baked artwork is a single bitmap: no live blur, saturation or mask on the GPU.
    @ViewBuilder
    private func photo(_ content: SwipeCardContent, size: CGSize) -> some View {
        if content.renderedSize != nil {
            Image(uiImage: content.image)
                .resizable()
                .frame(width: size.width, height: size.height)
        } else {
            Image(uiImage: content.image)
                .resizable()
                .scaledToFit()
                .frame(width: size.width, height: size.height)
        }
    }

    // MARK: Caption

    /// A single quiet line for photos. Other decks keep their two-line plate above media controls.
    @ViewBuilder
    private var caption: some View {
        if let content, content.title != nil || content.subtitle != nil || content.isFavorite {
            if compactCaption {
                HStack(spacing: DS.Spacing.xs) {
                    Text([content.title, content.subtitle].compactMap { $0 }.joined(separator: " · "))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    if content.isFavorite {
                        Image(systemName: "heart.fill").accessibilityLabel("Избранное")
                    }
                }
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(DS.Palette.textOnColor)
                .padding(.horizontal, DS.Spacing.l)
                // Lifted over whatever the media draws along the bottom edge (a video timeline).
                .padding(.bottom, DS.Spacing.m + style.captionLift)
                .padding(.top, DS.Spacing.xxxl)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.68)], startPoint: .top, endPoint: .bottom))
            } else {
                captionPlate(content)
            }
        }
    }

    private func captionPlate(_ content: SwipeCardContent) -> some View {
        HStack(alignment: .bottom, spacing: DS.Spacing.xs) {
            if content.title != nil || content.subtitle != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if let title = content.title {
                        Text(title)
                            .dsFont(DS.Typography.headline)
                    }
                    if let subtitle = content.subtitle {
                        Text(subtitle)
                            .dsFont(DS.Typography.caption)
                    }
                }
                .foregroundStyle(DS.Palette.textOnColor)
                .lineLimit(1)
                .padding(.horizontal, DS.Spacing.s)
                .padding(.vertical, DS.Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                        .fill(DS.Palette.scrim)
                )
            }
            Spacer(minLength: 0)
            if content.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(DS.Palette.textOnColor)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(DS.Palette.scrim))
            }
        }
        .padding(DS.Spacing.m)
        .padding(.bottom, style.captionLift)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Decision treatment

    /// Flat color wash over the whole card.
    @ViewBuilder
    private var tint: some View {
        if let decision {
            style[decision].swatch.fill
                .opacity(0.32 * Double(progress))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var stamp: some View {
        if let decision {
            let action = style[decision]
            VStack(spacing: DS.Spacing.s) {
                SwipeActionBadge(icon: action.icon, swatch: action.swatch, size: 88)
                VStack(spacing: 2) {
                    Text(action.label)
                        .dsFont(DS.Typography.title)
                    if let decisionDetail, decisionDetail != action.label {
                        Text(decisionDetail)
                            .dsFont(DS.Typography.headline)
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(action.swatch.onFill)
                .padding(.horizontal, DS.Spacing.l)
                .padding(.vertical, DS.Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .fill(action.swatch.fill)
                )
            }
            .scaleEffect((0.55 + 0.45 * progress) * (isArmed ? 1.1 : 1))
            .rotationEffect(.degrees(Double(decision.sign) * -14 * Double(1 - progress)))
            .opacity(Double(progress))
            .animation(.spring(response: 0.28, dampingFraction: 0.5), value: isArmed)
            .allowsHitTesting(false)
        }
    }

    /// Hairline edge; turns into a solid colored border while deciding.
    /// Plain colors only: a gradient-stroked shape is repainted on the CPU at every scale.
    private var rim: some View {
        ZStack {
            shape.strokeBorder(DS.Palette.hairline, lineWidth: 1 / displayScale)
            if let decision {
                shape.strokeBorder(style[decision].swatch.fill, lineWidth: 3)
                    .opacity(Double(progress))
            }
        }
        .allowsHitTesting(false)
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
        dimming: CGFloat = 0,
        isUnavailable: Bool = false
    ) {
        self.init(
            content: content, style: style, decision: decision, decisionDetail: decisionDetail,
            progress: progress, isArmed: isArmed, dimming: dimming, isUnavailable: isUnavailable
        ) { EmptyView() }
    }
}

// MARK: - Fitting

/// How a photo (or video) sits on the card: aspect-fit over its own blurred bleed.
enum CardFit {
    nonisolated static func fittedSize(_ image: CGSize, in container: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return container }
        let scale = min(container.width / image.width, container.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }
}
