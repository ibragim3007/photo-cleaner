import Photos
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Media layer

/// Everything a video card adds over its poster: the playing video, a size chip
/// that makes heavy videos obvious, the resolution tag, a timeline to scrub and tap-to-pause.
struct VideoCardMedia: View {
    let video: any VideoCardSource
    /// The card's baked content — its bleed gives the video soft edges.
    let content: SwipeCardContent?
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
                    // No mask on the video: masking a moving layer costs an offscreen pass
                    // per frame. The veil on top gives the same soft edges as a still texture.
                    PlayerLayerView(player: player) { playback.markReady() }
                        .frame(width: fitted.width, height: fitted.height)
                        .opacity(playback.isReady ? 1 : 0)

                    if let bleed = content?.bleed {
                        VideoFeatherVeil(bleed: bleed, fitted: fitted, container: geo.size)
                            .opacity(playback.isReady ? 1 : 0)
                    }
                }

                if isTop, playback.isPaused, !playback.isScrubbing {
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
            .accessibilityAction(named: "Вперёд на 10 секунд") { playback.skip(by: 10) }
            .accessibilityAction(named: "Назад на 10 секунд") { playback.skip(by: -10) }
        }
        .overlay(alignment: .topLeading) {
            chips
                .padding(.leading, DS.Spacing.s)
                .padding(.top, DS.Spacing.m)
        }
        // Above the card's caption and its shade, so the line stays white.
        .preference(key: SwipeCardChromeKey.self, value: isTop ? AnyView(VideoScrubber(playback: playback)) : nil)
        // The date and length step aside while the timeline is in the finger.
        .preference(key: SwipeCardCaptionHiddenKey.self, value: isTop && playback.isScrubbing)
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
            phase == .active ? playback.resume() : playback.suspend()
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
                .background(Capsule().fill(Self.chipFill))
        }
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
                    .fill(Self.chipFill)
            }
        }
    }

    /// Solid dark glass look without a material: a live blur over a playing video
    /// would be recomputed for every frame.
    private static let chipFill = Color.black.opacity(0.42)
}

// MARK: - Soft video edges

/// Lays the card's own bleed over the video's edges, fading inward — the same picture as
/// feathering the video with a mask, but drawn once into a still texture (`drawingGroup`),
/// so nothing extra is rendered for each video frame.
struct VideoFeatherVeil: View {
    let bleed: UIImage
    let fitted: CGSize
    let container: CGSize

    private let feather: CGFloat = 28

    var body: some View {
        let origin = CGPoint(x: (container.width - fitted.width) / 2, y: (container.height - fitted.height) / 2)
        let vertical = fitted.height < container.height - 1
        let horizontal = !vertical && fitted.width < container.width - 1

        ZStack(alignment: .topLeading) {
            if vertical {
                let band = min(fitted.height * 0.25, feather)
                strip(CGRect(x: origin.x, y: origin.y, width: fitted.width, height: band), from: .top, to: .bottom)
                strip(CGRect(x: origin.x, y: origin.y + fitted.height - band, width: fitted.width, height: band), from: .bottom, to: .top)
            } else if horizontal {
                let band = min(fitted.width * 0.25, feather)
                strip(CGRect(x: origin.x, y: origin.y, width: band, height: fitted.height), from: .leading, to: .trailing)
                strip(CGRect(x: origin.x + fitted.width - band, y: origin.y, width: band, height: fitted.height), from: .trailing, to: .leading)
            }
        }
        .frame(width: container.width, height: container.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// One edge band: the bleed exactly where the card has it, opaque at the edge, clear inward.
    private func strip(_ rect: CGRect, from edge: UnitPoint, to inward: UnitPoint) -> some View {
        Image(uiImage: bleed)
            .resizable()
            .scaledToFill()
            .frame(width: container.width, height: container.height)
            .overlay(Color.black.opacity(Double(SwipeCardRenderer.bleedDarkening)))
            .offset(x: -rect.minX, y: -rect.minY)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .clipped()
            .mask(LinearGradient(colors: [.black, .clear], startPoint: edge, endPoint: inward))
            .drawingGroup()
            .offset(x: rect.minX, y: rect.minY)
    }
}

// MARK: - Timeline

/// Timeline along the card's bottom edge. While the video plays it's a thin line run by
/// Core Animation (nothing on the main thread between ticks). Touch it anywhere along the
/// strip and it swells into a scrubber: a knob under the finger, the time above it, and
/// the video frame following live. Let go and the video plays on from there.
///
/// Its own view, so scrubbing redraws only the timeline, not the card. The strip is a
/// child of the card, so its drag wins over the card's swipe — the card stays put.
private struct VideoScrubber: View {
    let playback: VideoCardPlayback

    @GestureState private var isTouching = false
    /// Which end the finger last bumped into (0 or 1), for the edge tick.
    @State private var edge: Double?
    @State private var pillWidth: CGFloat = 96

    /// The whole strip takes touches, not just the thin line.
    private let touchHeight: CGFloat = 46
    /// Line's center, from the strip's top.
    private var lineY: CGFloat { touchHeight - 17 }
    private let inset = DS.Spacing.l

    var body: some View {
        let scrubbing = playback.isScrubbing
        let thickness: CGFloat = scrubbing ? 8 : 3

        GeometryReader { geo in
            let track = max(1, geo.size.width - inset * 2)
            let headX = inset + track * playback.progress
            let half = pillWidth / 2
            let pillX = min(max(headX, inset + half), geo.size.width - inset - half)

            ZStack(alignment: .topLeading) {
                Color.clear

                // Idle: the cheap Core Animation line.
                PlaybackLineView(progress: playback.progress, isPlaying: playback.isPlaying, duration: playback.duration)
                    .frame(width: track, height: 3)
                    .position(x: geo.size.width / 2, y: lineY)
                    .opacity(scrubbing ? 0 : 1)

                // In the finger: a thicker bar that tracks every touch sample.
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.3))
                    Capsule().fill(.white)
                        .frame(width: max(thickness, track * playback.progress))
                }
                .frame(width: track, height: thickness)
                .position(x: geo.size.width / 2, y: lineY)
                .opacity(scrubbing ? 1 : 0)

                knob
                    .scaleEffect(scrubbing ? 1 : 0.2)
                    .opacity(scrubbing ? 1 : 0)
                    .position(x: headX, y: lineY)

                timePill
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pillWidth = $0 }
                    .scaleEffect(scrubbing ? 1 : 0.6, anchor: .bottom)
                    .opacity(scrubbing ? 1 : 0)
                    .position(x: pillX, y: lineY - 36)
            }
            .contentShape(Rectangle())
            .gesture(scrubGesture(track: track))
        }
        .frame(height: touchHeight)
        .background(alignment: .bottom) { shade(visible: scrubbing) }
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: scrubbing)
        .onChange(of: isTouching) { _, touching in
            // Also catches a cancelled touch, which never reaches `onEnded`.
            if !touching { finish() }
        }
        .opacity(playback.isReady ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: playback.isReady)
        .allowsHitTesting(playback.canScrub)
        .accessibilityHidden(true)
    }

    // MARK: Parts

    private var knob: some View {
        Circle()
            .fill(.white)
            .frame(width: 18, height: 18)
            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
            // A gradient, not a blur: no filter pass while the knob moves.
            .background {
                Circle()
                    .fill(RadialGradient(
                        colors: [DS.Swatch.sunset.glow.opacity(0.6), DS.Swatch.sunset.glow.opacity(0)],
                        center: .center,
                        startRadius: 7,
                        endRadius: 19
                    ))
                    .frame(width: 38, height: 38)
            }
    }

    /// "0:12 / 0:45" — elapsed counts whole seconds down, like every player does.
    private var timePill: some View {
        HStack(spacing: 4) {
            Text(DS.Format.duration(playback.elapsed.rounded(.down)))
                .foregroundStyle(.white)
            Text("/ \(DS.Format.duration(playback.duration))")
                .foregroundStyle(.white.opacity(0.6))
        }
        .font(.system(size: 15, weight: .heavy, design: .rounded))
        .monospacedDigit()
        .padding(.horizontal, DS.Spacing.s)
        .frame(height: 30)
        // Solid dark glass: a live blur over a moving video would be redone every frame.
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .fixedSize()
    }

    /// Keeps the white bar readable on bright frames once the caption's shade has gone.
    private func shade(visible: Bool) -> some View {
        DSGradientImage(colors: [.clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
            .frame(height: 130)
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(false)
    }

    // MARK: Gesture

    /// Starts on touch-down, so a tap jumps right there; the frame follows the finger.
    private func scrubGesture(track: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                if !playback.isScrubbing {
                    playback.beginScrub()
                    guard playback.isScrubbing else { return }
                    DSHaptics.shared.play(.scrub)
                    edge = nil
                }
                let fraction = (value.location.x - inset) / track
                playback.scrub(to: fraction)

                // A faint tick when the finger runs into either end.
                let bumped: Double? = fraction <= 0 ? 0 : fraction >= 1 ? 1 : nil
                if bumped != edge {
                    if bumped != nil { DSHaptics.shared.play(.scrub) }
                    edge = bumped
                }
            }
            .onEnded { _ in finish() }
    }

    private func finish() {
        guard playback.isScrubbing else { return }
        playback.endScrub()
        edge = nil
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
                    // The whole circle takes the tap, not just the icon's strokes.
                    .contentShape(.circle)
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
                    // The whole circle takes the tap, not just the icon's strokes.
                    .contentShape(.circle)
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
