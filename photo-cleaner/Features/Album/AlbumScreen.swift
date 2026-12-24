import Photos
import SwiftUI

/// An album's photos in a tight grid, opened from the «Открыть» button of the
/// "added to album" banner. Tap to look closer; the top-right button jumps to Фото.
struct AlbumScreen: View {
    @State private var model: AlbumModel
    @State private var opened: String?
    @State private var sharer = SwipeSharer()
    @State private var cellSide: CGFloat = 120
    @Namespace private var zoom
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.displayScale) private var displayScale

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    init(album: PhotoAlbum) {
        _model = State(initialValue: AlbumModel(album: album))
    }

    private var album: PhotoAlbum { model.album }

    var body: some View {
        NavigationStack {
            content
                .dsScreenBackground()
                .navigationTitle(album.title)
                .navigationSubtitle(model.isLoaded ? model.summary : "")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Open in Photos", systemImage: "arrow.up.forward.app") {
                            if let url = URL(string: "photos-redirect://") { openURL(url) }
                        }
                    }
                }
                .navigationDestination(item: $opened) { id in
                    AlbumViewer(model: model, startID: id)
                        .navigationTransition(.zoom(sourceID: id, in: zoom))
                }
        }
        .task { model.load() }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if !model.isLoaded {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.assets.isEmpty {
            DSEmptyState(
                systemName: album.isMoments ? "star" : "rectangle.stack",
                tint: album.isMoments ? DS.Palette.Tint.sun : DS.Palette.Tint.keep,
                title: String(localized: "Nothing here yet"),
                message: album.isMoments
                    ? String(localized: "Swipe a photo or video down and it lands here")
                    : String(localized: "Add photos with the album button on the card")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            grid
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(model.assets, id: \.localIdentifier) { asset in
                    Button {
                        DSHaptics.shared.play(.tap)
                        opened = asset.localIdentifier
                    } label: {
                        AlbumGridCell(asset: asset, pixelSide: cellSide * displayScale)
                    }
                    .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
                    .matchedTransitionSource(id: asset.localIdentifier, in: zoom)
                    .contextMenu { menu(for: asset) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { ($0.size.width - 6) / 3 } action: { cellSide = max(60, $0) }
            .padding(.horizontal, 3)
            .padding(.bottom, DS.Spacing.l)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func menu(for asset: PHAsset) -> some View {
        if asset.mediaType == .image {
            Button {
                Task { await sharer.share(asset) }
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
        Button(role: .destructive) {
            Task { await model.remove(asset) }
        } label: {
            Label("Remove from Album", systemImage: album.isMoments ? "star.slash" : "rectangle.stack.badge.minus")
        }
    }
}

// MARK: - Cell

/// Square thumbnail with a heart for favorites and the length of a video.
private struct AlbumGridCell: View {
    let asset: PHAsset
    let pixelSide: CGFloat
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .background(DS.Palette.surfaceMuted)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) { badges }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .task(id: asset.localIdentifier) {
                let loaded = await PhotoManager.shared.requestGridThumbnail(
                    for: asset,
                    targetSize: CGSize(width: pixelSide, height: pixelSide)
                )
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
            .accessibilityElement()
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var badges: some View {
        if asset.isFavorite || asset.mediaType == .video {
            HStack(spacing: 4) {
                if asset.isFavorite {
                    Image(systemName: "heart.fill")
                }
                Spacer(minLength: 0)
                if asset.mediaType == .video {
                    Text(DS.Format.duration(asset.duration))
                        .monospacedDigit()
                }
            }
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(DS.Palette.textOnColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            // Keeps the label readable over any photo: a flat scrim band.
            .background(DS.Palette.scrim)
        }
    }

    private var accessibilityText: String {
        var parts = [asset.mediaType == .video ? String(localized: "Video") : String(localized: "Photo")]
        if let date = asset.creationDate {
            parts.append(date.formatted(date: .long, time: .omitted))
        }
        if asset.isFavorite { parts.append(String(localized: "favorite")) }
        return parts.joined(separator: ", ")
    }
}
