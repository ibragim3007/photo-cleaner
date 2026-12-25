import SwiftUI
import Photos
import UIKit

struct SwipeView: View {
    @ObservedObject var viewModel: PhotoViewModel

    @State private var dragOffset: CGSize = .zero
    @State private var isFlyingOut = false
    @State private var loadedImage: LoadedImage?
    @State private var loadAttempt = 0

    /// Result of loading a card image, tied to its photo so it can never show up on another card.
    private struct LoadedImage {
        let assetID: String
        let image: UIImage? // nil => failed to load
    }

    private struct LoadKey: Equatable {
        let assetID: String
        let attempt: Int
    }

    var body: some View {
        GeometryReader { geo in
            let cardWidth = geo.size.width
            let cardHeight = min(geo.size.height, cardWidth * 1.35) // responsive height

            ZStack {
                if let asset = viewModel.currentAsset {
                    // Next card preview
                    if viewModel.hasNextAsset {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(.secondary.opacity(0.12))
                            .overlay {
                                Text("Next")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: cardWidth, height: cardHeight) // <-- constrain
                            .scaleEffect(0.97)
                            .offset(y: 10)
                    }

                    // Top card
                    let loaded = loadedResult(for: asset)
                    CardView(
                        asset: asset,
                        image: loaded?.image,
                        didFail: loaded != nil && loaded?.image == nil,
                        dragOffset: dragOffset,
                        onRetry: { loadAttempt += 1 }
                    )
                    .frame(width: cardWidth, height: cardHeight) // <-- constrain
                    .offset(dragOffset)
                    .rotationEffect(.degrees(Double(dragOffset.width / 18)))
                    .gesture(dragGesture(for: asset, in: geo.size))
                    .task(id: LoadKey(assetID: asset.localIdentifier, attempt: loadAttempt)) {
                        await loadImage(for: asset, cardWidth: cardWidth)
                    }
                    .animation(.spring(response: 0.28, dampingFraction: 0.82), value: dragOffset)
                    // Each photo gets its own card, so a gesture can't carry over to the next one.
                    .id(asset.localIdentifier)
                } else if viewModel.isFeedLoaded {
                    VStack(spacing: 10) {
                        Text("No more photos.")
                            .font(.title3.weight(.semibold))
                        Text("You have gone through every available photo.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Start over") {
                            viewModel.restartFeed()
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // .frame(height: 520)  <-- remove fixed height
    }

    private func loadedResult(for asset: PHAsset) -> LoadedImage? {
        guard let loadedImage, loadedImage.assetID == asset.localIdentifier else { return nil }
        return loadedImage
    }

    private func loadImage(for asset: PHAsset, cardWidth: CGFloat) async {
        // Already on screen (e.g. coming back from Review).
        guard loadedResult(for: asset)?.image == nil else { return }

        loadedImage = nil
        let px = min(1400, max(800, cardWidth * UIScreen.main.scale))
        let image = await viewModel.thumbnail(for: asset, targetSize: CGSize(width: px, height: px))
        guard !Task.isCancelled else { return }
        loadedImage = LoadedImage(assetID: asset.localIdentifier, image: image)
    }

    private func dragGesture(for asset: PHAsset, in size: CGSize) -> some Gesture {
        let threshold = size.width * 0.25

        return DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                guard !isFlyingOut else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
                guard !isFlyingOut else { return }
                let x = value.translation.width
                // Never queue a photo the user has not seen yet.
                let canDelete = loadedResult(for: asset)?.image != nil

                if x <= -threshold, canDelete {
                    // swipe left => queue for deletion
                    isFlyingOut = true
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                        dragOffset = CGSize(width: -size.width * 1.2, height: value.translation.height)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        viewModel.swipeLeftDelete(asset)
                        dragOffset = .zero
                        isFlyingOut = false
                    }
                } else if x >= threshold {
                    // swipe right => keep
                    isFlyingOut = true
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                        dragOffset = CGSize(width: size.width * 1.2, height: value.translation.height)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        viewModel.swipeRightKeep(asset)
                        dragOffset = .zero
                        isFlyingOut = false
                    }
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        dragOffset = .zero
                    }
                }
            }
    }
}
