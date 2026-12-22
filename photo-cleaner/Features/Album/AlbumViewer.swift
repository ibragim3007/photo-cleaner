import AVKit
import Photos
import SwiftUI

/// Full-screen pager over the album: swipe between items, play videos,
/// share a photo or take it out of the album.
struct AlbumViewer: View {
    let model: AlbumModel
    @State private var selection: String?
    @State private var sharer = SwipeSharer()
    @Environment(\.dismiss) private var dismiss

    init(model: AlbumModel, startID: String) {
        self.model = model
        _selection = State(initialValue: startID)
    }

    private var current: PHAsset? {
        model.assets.first { $0.localIdentifier == selection }
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(model.assets, id: \.localIdentifier) { asset in
                AlbumViewerPage(asset: asset, isCurrent: asset.localIdentifier == selection)
                    .tag(Optional(asset.localIdentifier))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea(edges: .bottom)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .environment(\.colorScheme, .dark)
        .toolbar {
            ToolbarItem(placement: .principal) { header }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let current {
                    if current.mediaType == .image {
                        Button {
                            Task { await sharer.share(current) }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share")
                    }
                    Button(
                        "Remove from Album",
                        systemImage: model.album.isMoments ? "star.slash" : "rectangle.stack.badge.minus"
                    ) {
                        remove(current)
                    }
                }
            }
        }
        // The last item left the album (here or in Фото) — nothing more to show.
        .onChange(of: model.assets.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            if let date = current?.creationDate {
                Text(DS.Format.date(date))
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                Text(date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(DS.Format.locale)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(DS.Palette.textOnColor)
    }

    /// Moves to the neighbor first, so the pager doesn't jump to the start.
    private func remove(_ asset: PHAsset) {
        let assets = model.assets
        if let index = assets.firstIndex(of: asset) {
            let neighbor = index + 1 < assets.count ? assets[index + 1] : (index > 0 ? assets[index - 1] : nil)
            withAnimation(DS.Motion.standard) { selection = neighbor?.localIdentifier }
        }
        Task { await model.remove(asset) }
    }
}

// MARK: - Page

private struct AlbumViewerPage: View {
    let asset: PHAsset
    let isCurrent: Bool
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var isLoadingVideo = false
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let player {
                    VideoPlayer(player: player)
                        .onAppear { player.play() }
                } else {
                    poster
                    if asset.mediaType == .video { playButton }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .task(id: asset.localIdentifier) {
                let pixels = CGSize(width: geo.size.width * displayScale, height: geo.size.height * displayScale)
                image = await PhotoManager.shared.requestThumbnail(for: asset, targetSize: pixels, contentMode: .aspectFit)
            }
        }
        // Swiped away from a playing video — stop it.
        .onChange(of: isCurrent) { _, isCurrent in
            if !isCurrent { stop() }
        }
        .onDisappear { stop() }
    }

    @ViewBuilder
    private var poster: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .transition(.opacity)
        } else {
            ProgressView().tint(DS.Palette.textOnColor)
        }
    }

    private var playButton: some View {
        Button {
            Task { await play() }
        } label: {
            ZStack {
                if isLoadingVideo {
                    ProgressView().tint(DS.Palette.textOnColor)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(DS.Palette.textOnColor)
                        .offset(x: 2)
                }
            }
            .frame(width: 72, height: 72)
            // Over the photo: a flat scrim disc keeps the play mark readable.
            .background(Circle().fill(DS.Palette.scrim))
            // The whole circle takes the tap, not just the icon's strokes.
            .contentShape(.circle)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.92))
        .disabled(isLoadingVideo)
        .accessibilityLabel("Play")
    }

    private func stop() {
        guard let player else { return }
        player.pause()
        self.player = nil
        VideoCardPlayback.configureAudio(muted: true)
    }

    private func play() async {
        isLoadingVideo = true
        defer { isLoadingVideo = false }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let item: AVPlayerItem? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                nonisolated(unsafe) let item = item
                continuation.resume(returning: item)
            }
        }
        guard let item, isCurrent else { return }
        VideoCardPlayback.configureAudio(muted: false)
        player = AVPlayer(playerItem: item)
    }
}
