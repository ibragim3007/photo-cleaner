import Photos
import SwiftUI

/// Small previews of the user's own photos and videos for Home, kept for the session
/// so coming back to the screen never blinks.
@Observable
final class HomePhotos {
    typealias Picture = LibraryCleanupEstimate.Picture

    static let shared = HomePhotos()

    private(set) var images: [Picture: UIImage] = [:]
    @ObservationIgnored private var requests: [Picture: Task<Void, Never>] = [:]

    /// Enough for the widest card on Home at 3x.
    private static let side: CGFloat = 360

    /// Loads what's missing and forgets the rest: a photo deleted or moved to the vault
    /// must not stay on Home.
    func show(_ pictures: [Picture]) {
        let wanted = Set(pictures)
        for (picture, request) in requests where !wanted.contains(picture) {
            request.cancel()
            requests[picture] = nil
        }
        images = images.filter { wanted.contains($0.key) }

        let missing = wanted.filter { images[$0] == nil && requests[$0] == nil }
        let ids = missing.compactMap { picture -> String? in
            if case .asset(let id) = picture { id } else { nil }
        }
        let assets = PhotoManager.shared.assets(withIDs: ids)
        for picture in missing {
            switch picture {
            case .bundled(let name):
                images[picture] = UIImage(named: name)
            case .asset(let id):
                guard let asset = assets[id] else { continue }
                requests[picture] = Task {
                    let image = await PhotoManager.shared.requestGridThumbnail(
                        for: asset, targetSize: CGSize(width: Self.side, height: Self.side)
                    )
                    guard !Task.isCancelled else { return }
                    requests[picture] = nil
                    guard let image else { return }
                    withAnimation(.easeOut(duration: 0.25)) { images[picture] = image }
                }
            }
        }
    }
}

/// Up to three photos held like a hand of cards, the first one in front.
/// A photo that is still loading is a plain card, so nothing jumps when it arrives.
struct HomePhotoFan: View {
    let pictures: [HomePhotos.Picture]
    /// Size of one card.
    let card: CGSize
    var isVideo = false
    /// How far the side cards stick out, as a share of the width.
    var spread: CGFloat = 0.5
    var tilt: Double = 9
    /// The edge around each photo: the ground's color cuts the cards apart, white frames them.
    var rim: Color = DS.Palette.surfaceMuted
    var rimWidth: CGFloat = 3

    private let photos = HomePhotos.shared

    /// In front, then left, then right.
    private static let slots: [Double] = [0, -1, 1]

    var body: some View {
        ZStack {
            ForEach(Array(pictures.prefix(3).enumerated()), id: \.offset) { index, picture in
                // Two cards lean apart; three have an upright one in the middle.
                let slot = pictures.count == 2 ? [0.5, -0.5][index] : Self.slots[index]
                photo(picture, isFront: index == 0)
                    .rotationEffect(.degrees(slot * tilt))
                    .offset(x: slot * card.width * spread, y: abs(slot) * card.height * 0.08)
                    .zIndex(-Double(index))
            }
        }
        .accessibilityHidden(true)
    }

    private func photo(_ picture: HomePhotos.Picture, isFront: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
        return DS.Palette.surfacePressed
            .overlay {
                if let image = photos.images[picture] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .overlay {
                if isVideo, isFront {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .offset(x: 1)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(DS.Palette.scrim))
                }
            }
            .frame(width: card.width, height: card.height)
            .clipShape(shape)
            .background(shape.inset(by: -rimWidth).fill(rim))
    }
}
