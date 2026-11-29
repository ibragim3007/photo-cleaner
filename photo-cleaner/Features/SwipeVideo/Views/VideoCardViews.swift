import Photos
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Media layer

/// Everything a video card adds over its poster: the playing video, a size chip
/// that makes heavy videos obvious, the resolution tag, a playback line and tap-to-pause.
struct VideoCardMedia: View {
    let video: LibraryVideo
    let isTop: Bool
    let isMuted: Bool

    @State private var playback = VideoCardPlayback()
    @Environment(\.scenePhase) private var scenePhase

    /// Videos from this size up get the bright "heavy" chip.
    static let heavyBytes: Int64 = 300_000_000

    var body: some View {
        GeometryReader { geo in
            let fitted = CardFit.fittedSize(video.pixelSize, in: geo.size)
            ZStack {
                if isTop, let player = playback.player {
                    PlayerLayerView(player: player)
                        .frame(width: fitted.width, height: fitted.height)
                        .mask { CardFit.featherMask(fitted: fitted, in: geo.size) }
                        .opacity(playback.isReady ? 1 : 0)
                }

                if isTop, playback.isPaused {
                    DSGlossyBadge(systemName: "play.fill", swatch: .sunset, size: 76)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture {
                guard isTop, playback.player != nil else { return }
                DSHaptics.shared.play(.tap)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.65)) { playback.togglePause() }
            }
            .accessibilityAction(named: playback.isPaused ? "Воспроизвести" : "Пауза") { playback.togglePause() }
        }
        .overlay(alignment: .topLeading) {
            chips
                .padding(.leading, DS.Spacing.s)
                .padding(.top, DS.Spacing.m)
        }
        .overlay(alignment: .top) {
            if isTop {
                progressLine
                    .transition(.opacity)
            }
        }
        .task(id: isTop) {
            guard isTop else {
                playback.stop()
                return
            }
            playback.isMuted = isMuted
            await playback.load(video)
        }
        .onChange(of: isMuted) { _, muted in playback.isMuted = muted }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { playback.pause() }
        }
        .onDisappear { playback.stop() }
    }

    // MARK: Chips

    private var chips: some View {
        HStack(spacing: DS.Spacing.xxs) {
            sizeChip
            Text(video.resolutionTitle)
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(0.4)
                .foregroundStyle(.white)
                .padding(.horizontal, DS.Spacing.xs)
                .frame(height: 26)
                .background(Capsule().fill(.black.opacity(0.28)))
                .background(.ultraThinMaterial, in: Capsule())
                .environment(\.colorScheme, .dark)
        }
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DS.Format.bytes(video.bytes)), \(video.resolutionTitle)")
    }

    @ViewBuilder
    private var sizeChip: some View {
        let isHeavy = video.bytes >= Self.heavyBytes
        HStack(spacing: 5) {
            Image(systemName: "scalemass.fill")
                .font(.system(size: 12, weight: .bold))
            Text(DS.Format.bytes(video.bytes))
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.s)
        .frame(height: 36)
        .background {
            if isHeavy {
                Capsule()
                    .fill(DS.Swatch.sunset.gradient)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: DS.Swatch.sunset.glow.opacity(0.45), radius: 10, y: 4)
            } else {
                Capsule()
                    .fill(.black.opacity(0.28))
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.colorScheme, .dark)
            }
        }
    }

    // MARK: Playback line

    /// Stories-style line across the top edge.
    private var progressLine: some View {
        GeometryReader { geo in
            Capsule()
                .fill(.white.opacity(0.28))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.white)
                        .frame(width: max(3, geo.size.width * playback.progress))
                        .shadow(color: .white.opacity(0.6), radius: 3)
                }
        }
        .frame(height: 3)
        .padding(.horizontal, DS.Spacing.l)
        .padding(.top, 7)
        .opacity(playback.isReady ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: playback.isReady)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Corner actions

/// Glass buttons in the top card's corner: sound on/off and share.
struct VideoCardActions: View {
    let video: LibraryVideo
    let preview: UIImage?
    @Bindable var viewModel: VideoSwipeViewModel

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Button {
                DSHaptics.shared.play(.tap)
                viewModel.isMuted.toggle()
                VideoCardPlayback.configureAudio(muted: viewModel.isMuted)
            } label: {
                DSGlyphView(glyph: viewModel.isMuted ? .soundOff : .soundOn, size: 20, weight: 0.11, color: .white)
                    .id(viewModel.isMuted)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: viewModel.isMuted)
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.88))
            .accessibilityLabel(viewModel.isMuted ? "Включить звук" : "Выключить звук")

            ShareLink(
                item: ShareableVideo(asset: video.asset),
                preview: SharePreview("Видео", image: Image(uiImage: preview ?? UIImage()))
            ) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .accessibilityLabel("Поделиться")
        }
        // Dark glass keeps the white icons readable on any frame.
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Sharing

/// The original video file, exported lazily when a share target asks for it.
nonisolated struct ShareableVideo: Transferable, @unchecked Sendable {
    let asset: PHAsset

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .movie) { video in
            SentTransferredFile(try await video.exportFile())
        }
    }

    private func exportFile() async throws -> URL {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = resources.first(where: { $0.type == .fullSizeVideo })
            ?? resources.first(where: { $0.type == .video })
        else { throw CocoaError(.fileNoSuchFile) }

        let folder = FileManager.default.temporaryDirectory.appending(path: "share-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: resource.originalFilename)

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
        return url
    }
}
