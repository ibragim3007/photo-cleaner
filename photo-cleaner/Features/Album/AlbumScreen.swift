import Photos
import SwiftUI

/// An album's photos in a tight grid, opened from the «Открыть» button of the
/// "added to album" banner. Tap to look closer; the top-right button jumps to Фото.
struct AlbumScreen: View {
    @State private var model: AlbumModel
    @State private var opened: String?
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
                .background { AlbumGlow(swatch: album.swatch) }
                .navigationTitle(album.title)
                .navigationSubtitle(model.isLoaded ? model.summary : "")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Закрыть", systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Открыть в Фото", systemImage: "arrow.up.forward.app") {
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
                title: "Здесь пока пусто",
                message: album.isMoments
                    ? "Свайпните фото или видео вверх — оно окажется здесь"
                    : "Добавляйте фото кнопкой альбома на карточке"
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
            ShareLink(item: ShareablePhoto(asset: asset), preview: SharePreview("Фото")) {
                Label("Поделиться", systemImage: "square.and.arrow.up")
            }
        }
        Button(role: .destructive) {
            Task { await model.remove(asset) }
        } label: {
            Label("Убрать из альбома", systemImage: album.isMoments ? "star.slash" : "rectangle.stack.badge.minus")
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
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background {
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private var accessibilityText: String {
        var parts = [asset.mediaType == .video ? "Видео" : "Фото"]
        if let date = asset.creationDate {
            parts.append(date.formatted(date: .long, time: .omitted))
        }
        if asset.isFavorite { parts.append("избранное") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Background

/// A soft glow in the album's color at the top, like the app's aurora.
private struct AlbumGlow: View {
    let swatch: DS.Swatch
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .top) {
                DS.Palette.background
                ZStack {
                    Circle()
                        .fill(swatch.colors.first ?? .clear)
                        .frame(width: w * 0.8)
                        .offset(x: -w * 0.35, y: -w * 0.5)
                    Circle()
                        .fill(swatch.glow)
                        .frame(width: w * 0.7)
                        .offset(x: w * 0.4, y: -w * 0.45)
                }
                .blur(radius: 80)
                .opacity(colorScheme == .dark ? 0.35 : 0.28)
                .frame(width: w)
            }
        }
        .ignoresSafeArea()
    }
}
