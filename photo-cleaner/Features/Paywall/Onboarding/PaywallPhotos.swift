import Photos
import SwiftUI

/// The user's own pictures on the onboarding paywall, loaded once and shared by its pages,
/// so nothing blinks from one page to the next.
@MainActor
@Observable
final class PaywallPhotos {
    typealias Sample = LibraryCleanupEstimate.Sample
    typealias Picture = LibraryCleanupEstimate.Picture

    private(set) var images: [Picture: UIImage] = [:]
    /// The user's good photos for the page with the price; `nil` while they're being picked.
    private(set) var best: [Sample]?
    /// Deleted since the library was measured, in the try-out swipes just before the paywall.
    private var missing: Set<Picture> = []
    @ObservationIgnored private var requested: Set<Picture> = []

    /// Longest side asked for, in pixels: enough for the widest card.
    private static let side: CGFloat = 1200

    /// The samples that are still there to show.
    func available(_ samples: [Sample]) -> [Sample] {
        samples.filter { !missing.contains($0.picture) }
    }

    func load(_ samples: LibraryCleanupEstimate.Samples) {
        load(samples.videos + samples.series + samples.oldScreenshots + samples.livePhotos)
        guard best == nil else { return }
        guard samples.best.isEmpty else { return showBest(samples.best) }
        let remembered = BestPhotos.shared.remembered(besides: samples)
        load(remembered)
        if available(remembered).count >= BestPhotoPicker.enough { showBest(remembered) }
        // Goes on even with photos to show: it's the pick for the next launch.
        let pick = BestPhotos.shared.start(besides: samples)
        guard best == nil else { return }
        Task { showBest(await pick.value, or: samples.recent) }
    }

    /// The page with the price is up and shouldn't stand without photos: past a moment's wait
    /// the latest ones do.
    func settleBest(_ samples: LibraryCleanupEstimate.Samples, after wait: Double = 1.5) async {
        guard best == nil else { return }
        try? await Task.sleep(for: .seconds(wait))
        guard !Task.isCancelled else { return }
        showBest(samples.recent)
    }

    /// The first answer stays, so the photos never change before the user's eyes.
    private func showBest(_ picked: [Sample], or spare: [Sample] = []) {
        guard best == nil else { return }
        load(picked + spare)
        let left = available(picked)
        withAnimation(.easeOut(duration: 0.3)) { best = left.isEmpty ? available(spare) : left }
    }

    func load(_ samples: [Sample]) {
        let pictures = Set(samples.map(\.picture)).subtracting(requested)
        requested.formUnion(pictures)

        var ids: [String] = []
        for picture in pictures {
            switch picture {
            case .asset(let id): ids.append(id)
            case .bundled(let name): images[picture] = UIImage(named: name)
            }
        }
        let assets = PhotoManager.shared.assets(withIDs: ids)
        missing.formUnion(ids.filter { assets[$0] == nil }.map(Picture.asset))
        for (id, asset) in assets { request(asset, as: .asset(id)) }
    }

    /// The local preview at once, the sharp one when it's ready: photos kept in iCloud
    /// show up without waiting for the network.
    private func request(_ asset: PHAsset, as picture: Picture) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: Self.side, height: Self.side),
            contentMode: .aspectFit,
            options: options
        ) { [weak self] image, info in
            guard let image else { return }
            let isPreview = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            Task { @MainActor in
                guard let self, !isPreview || self.images[picture] == nil else { return }
                withAnimation(.easeOut(duration: 0.25)) { self.images[picture] = image }
            }
        }
    }
}

// MARK: - One photo

/// A photo filling the frame it's given, with a mark on its corner: what Premium will do with it.
struct PaywallPhotoTile: View {
    enum Mark {
        case delete, keep, compress, still

        var icon: DSGlossyBadge.Icon {
            switch self {
            case .delete: .glyph(.trash)
            case .keep: .symbol("checkmark")
            case .compress: .glyph(.squeeze)
            case .still: .symbol("livephoto.slash")
            }
        }

        var swatch: DS.Swatch {
            switch self {
            case .delete: .delete
            case .keep: .keep
            case .compress: .grape
            case .still: .gold
            }
        }
    }

    let image: UIImage?
    var mark: Mark?
    var isMarked = true
    var markSize: CGFloat = 28
    /// The corner the mark sits on: the one that isn't covered by a neighbour.
    var markEdge: HorizontalAlignment = .trailing
    /// «1,2 ГБ» in the corner; a video says there that it's a video.
    var caption: String?
    var isVideo = false
    var radius: CGFloat = DS.Radius.m

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        DS.Palette.surfaceMuted
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .overlay {
                if isVideo, caption == nil {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .offset(x: 1)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(DS.Palette.scrim))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let caption {
                    HStack(spacing: DS.Spacing.xxs) {
                        if isVideo {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9, weight: .bold))
                        }
                        Text(caption)
                    }
                    .dsFont(DS.Typography.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textOnColor)
                    .lineLimit(1)
                    .padding(.horizontal, DS.Spacing.xs)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(DS.Palette.scrim))
                    .padding(DS.Spacing.xs)
                }
            }
            .clipShape(shape)
            // A rim in the ground's color keeps overlapping photos apart.
            .background(shape.inset(by: -2.5).fill(DS.Palette.surface))
            .overlay(alignment: Alignment(horizontal: markEdge, vertical: .top)) {
                if let mark {
                    SwipeActionBadge(icon: mark.icon, swatch: mark.swatch, size: markSize)
                        .scaleEffect(isMarked ? 1 : 0.01)
                        .opacity(isMarked ? 1 : 0)
                        .offset(x: markEdge == .leading ? -7 : 7, y: -7)
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - A fan of photos

/// Photos spread like a hand of cards, the first one in the middle and on top.
struct PaywallPhotoFan: View {
    struct Card: Identifiable {
        let id: Int
        let image: UIImage?
        var mark: PaywallPhotoTile.Mark?
        var isVideo = false
    }

    let cards: [Card]
    /// Width of one photo; the height follows `aspect`.
    let width: CGFloat
    var aspect: CGFloat = 4 / 3
    /// How far a neighbour sticks out, as a share of the width.
    var spread: CGFloat = 0.55
    var tilt: Double = 8
    var isMarked = true
    var markSize: CGFloat = 28
    /// Swept away: the photos marked to go fall off one by one.
    var isLeaving = false

    var body: some View {
        ZStack {
            ForEach(cards) { card in
                let slot = Self.slot(card.id)
                let leaves = isLeaving && card.mark != .keep
                PaywallPhotoTile(
                    image: card.image, mark: card.mark, isMarked: isMarked,
                    markSize: markSize, markEdge: slot < 0 ? .leading : .trailing, isVideo: card.isVideo
                )
                .frame(width: width, height: width * aspect)
                .scaleEffect(1 - 0.1 * abs(slot))
                .rotationEffect(.degrees(slot * tilt))
                .offset(x: slot * width * spread, y: abs(slot) * width * 0.07)
                .modifier(PaywallSweep(isGone: leaves, index: card.id))
                .zIndex(-Double(abs(slot)))
            }
        }
    }

    /// 0, −1, 1, −2, 2: out from the middle.
    static func slot(_ index: Int) -> Double {
        let step = Double((index + 1) / 2)
        return index.isMultiple(of: 2) ? step : -step
    }
}

/// How a photo leaves the screen when it's cleaned: it tips, shrinks and drops.
struct PaywallSweep: ViewModifier {
    let isGone: Bool
    let index: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isGone && !reduceMotion ? 0.35 : 1)
            .rotationEffect(.degrees(isGone && !reduceMotion ? (index.isMultiple(of: 2) ? 24 : -24) : 0))
            .offset(y: isGone && !reduceMotion ? 170 : 0)
            .opacity(isGone ? 0 : 1)
            .animation(.easeIn(duration: 0.38).delay(Double(index) * 0.05), value: isGone)
    }
}
