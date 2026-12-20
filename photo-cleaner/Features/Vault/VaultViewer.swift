import AVKit
import PhotosUI
import SwiftUI
import UIKit

/// Full-screen pager over the vault: pinch to zoom, videos play, Live Photos move on a long press.
/// Tap hides the chrome; pull down (the zoom transition) goes back to the grid.
struct VaultViewer: View {
    struct Actions {
        let restore: (VaultItem) -> Void
        let share: (VaultItem) -> Void
        let favorite: (VaultItem) -> Void
        let album: (VaultItem) -> Void
        let compress: (VaultItem) -> Void
        let delete: (VaultItem) -> Void
    }

    private let ids: [UUID]
    let actions: Actions

    @State private var currentID: UUID?
    @State private var showsChrome = true
    @State private var library = VaultLibrary.shared
    @Environment(\.dismiss) private var dismiss

    init(items: [VaultItem], startID: UUID, actions: Actions) {
        ids = items.map(\.id)
        self.actions = actions
        _currentID = State(initialValue: startID)
    }

    /// Still in the vault — restored or deleted ones drop out of the pager.
    private var pages: [VaultItem] {
        let byID = Dictionary(uniqueKeysWithValues: library.items.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }

    private var current: VaultItem? {
        pages.first { $0.id == currentID }
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages) { item in
                    VaultPage(item: item, isCurrent: item.id == currentID, onTap: toggleChrome)
                        .containerRelativeFrame(.horizontal)
                        .id(item.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentID)
        .scrollIndicators(.hidden)
        .background(Color.black.opacity(showsChrome ? 0 : 1).ignoresSafeArea())
        .background(DS.Palette.background.ignoresSafeArea())
        .ignoresSafeArea(edges: .vertical)
        .toolbar {
            ToolbarItem(placement: .principal) { titleView }
        }
        .toolbarVisibility(showsChrome ? .visible : .hidden, for: .navigationBar)
        .statusBarHidden(!showsChrome)
        .overlay(alignment: .bottom) {
            if showsChrome, let current {
                bottomBar(current)
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.bottom, DS.Spacing.xs)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: showsChrome)
        .onChange(of: pages.map(\.id)) { old, new in
            guard let currentID, !new.contains(currentID) else { return }
            // The open one left the vault: step to its neighbour, or back to the grid.
            guard !new.isEmpty, let index = old.firstIndex(of: currentID) else {
                dismiss()
                return
            }
            self.currentID = new[min(index, new.count - 1)]
        }
    }

    private func toggleChrome() {
        showsChrome.toggle()
    }

    private var titleView: some View {
        VStack(spacing: 0) {
            if let current {
                Text(current.capturedAt.map { DS.Format.date($0) } ?? String(localized: "No date"))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail(for: current))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .monospacedDigit()
            }
        }
        .contentTransition(.opacity)
        .animation(.smooth(duration: 0.2), value: currentID)
    }

    private func detail(for item: VaultItem) -> String {
        var parts: [String] = []
        switch item.kind {
        case .video: parts.append(item.duration.map { String(localized: "Video · \(DS.Format.duration($0))") } ?? String(localized: "Video"))
        case .live: parts.append("Live Photo")
        case .photo: break
        }
        parts.append(DS.Format.bytes(item.bytes))
        if let index = pages.firstIndex(where: { $0.id == item.id }), pages.count > 1 {
            parts.append(String(localized: "\(index + 1) of \(pages.count)"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Bottom bar

    private func bottomBar(_ item: VaultItem) -> some View {
        HStack(spacing: 0) {
            barButton("Share", systemImage: "square.and.arrow.up") { actions.share(item) }
            barButton(item.isFavorite ? "Favorited" : "Favorite", systemImage: item.isFavorite ? "heart.fill" : "heart",
                      tint: item.isFavorite ? DS.Palette.Tint.delete : DS.Palette.textPrimary) {
                actions.favorite(item)
            }
            .symbolEffect(.bounce, value: item.isFavorite)
            barButton("Restore", glyph: .restore) { actions.restore(item) }
            Menu {
                Button("Add to Album", systemImage: "rectangle.stack.badge.plus") { actions.album(item) }
                Button("Compress", systemImage: "arrow.down.right.and.arrow.up.left") { actions.compress(item) }
            } label: {
                barLabel("More", icon: AnyView(Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold))), tint: DS.Palette.textPrimary)
            }
            barButton("Delete", glyph: .trash, tint: DS.Palette.Tint.delete) { actions.delete(item) }
        }
        .padding(.vertical, DS.Spacing.xs)
        .padding(.horizontal, DS.Spacing.xxs)
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
    }

    private func barButton(_ title: LocalizedStringKey, systemImage: String, tint: Color = DS.Palette.textPrimary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            barLabel(title, icon: AnyView(Image(systemName: systemImage).font(.system(size: 19, weight: .medium))), tint: tint)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
    }

    private func barButton(_ title: LocalizedStringKey, glyph: DSGlyph, tint: Color = DS.Palette.textPrimary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            barLabel(title, icon: AnyView(DSGlyphView(glyph: glyph, size: 22, weight: 0.1, color: tint)), tint: tint)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
    }

    private func barLabel(_ title: LocalizedStringKey, icon: AnyView, tint: Color) -> some View {
        VStack(spacing: 4) {
            icon.foregroundStyle(tint).frame(height: 24)
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(.rect)
    }
}

// MARK: - Page

/// One item: zoomable photo, Live Photo or video. Decrypts only once it's on (or next to) the screen.
private struct VaultPage: View {
    let item: VaultItem
    let isCurrent: Bool
    let onTap: () -> Void

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var livePhoto: PHLivePhoto?
    @Environment(\.displayScale) private var displayScale
    private let library = VaultLibrary.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let player {
                    VideoPlayer(player: player)
                        .onDisappear { player.pause() }
                } else if let livePhoto {
                    LivePhotoView(livePhoto: livePhoto)
                        .overlay(alignment: .topLeading) { liveBadge.padding(.top, 110).padding(.leading, DS.Spacing.screen) }
                        .onTapGesture(perform: onTap)
                } else if let image {
                    ZoomableImage(image: image, onTap: onTap)
                } else if let thumb = library.cachedThumbnail(for: item.id) {
                    // Soft while the full image decrypts: hides the small thumbnail's pixels.
                    Image(uiImage: thumb).resizable().scaledToFit().blur(radius: 6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onTapGesture(perform: onTap)
                } else {
                    ProgressView()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .task(id: item.files.map(\.bytes)) { await load(size: geo.size) }
        }
        .onChange(of: isCurrent) { _, current in
            if !current { player?.pause() }
        }
    }

    private var liveBadge: some View {
        Label("LIVE", systemImage: "livephoto")
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(DS.Palette.textPrimary)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, 4)
            .background(Capsule().fill(DS.Palette.surface))
            .accessibilityLabel("Live Photo: touch and hold")
    }

    private func load(size: CGSize) async {
        switch item.kind {
        case .video:
            guard player == nil, let url = await library.plainFiles(for: item)?[.video] else { return }
            player = AVPlayer(url: url)
        case .live:
            guard livePhoto == nil, let files = await library.plainFiles(for: item),
                  let photo = files[.photo], let video = files[.pairedVideo] else {
                await loadImage(size: size)
                return
            }
            livePhoto = await withCheckedContinuation { continuation in
                var resumed = false
                PHLivePhoto.request(withResourceFileURLs: [photo, video], placeholderImage: nil, targetSize: .zero, contentMode: .aspectFit) { live, info in
                    let degraded = (info[PHLivePhotoInfoIsDegradedKey] as? Bool) ?? false
                    guard !resumed, !degraded || live == nil else { return }
                    resumed = true
                    continuation.resume(returning: live)
                }
            }
            if livePhoto == nil { await loadImage(size: size) }
        case .photo:
            await loadImage(size: size)
        }
    }

    private func loadImage(size: CGSize) async {
        // Twice the screen: room to zoom without decoding the full 48 MP.
        let pixels = Int(max(size.width, size.height) * displayScale * 2)
        let loaded = await library.image(for: item, maxPixelSize: pixels)
        withAnimation(.easeOut(duration: 0.2)) { image = loaded }
    }
}

// MARK: - Zoom

/// UIScrollView zoom: pinch, double-tap to 2.5×, pans when zoomed.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let onTap: () -> Void

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 4
        scroll.minimumZoomScale = 1
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            imageView.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
        ])
        context.coordinator.imageView = imageView

        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.singleTap))
        single.require(toFail: double)
        scroll.addGestureRecognizer(single)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.onTap = onTap
        if context.coordinator.imageView?.image !== image {
            context.coordinator.imageView?.image = image
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var onTap: () -> Void
        weak var imageView: UIImageView?

        init(onTap: @escaping () -> Void) { self.onTap = onTap }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc func singleTap() { onTap() }

        @objc func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll = gesture.view as? UIScrollView else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
                scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}

// MARK: - Live Photo

private struct LivePhotoView: UIViewRepresentable {
    let livePhoto: PHLivePhoto

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.livePhoto = livePhoto
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        if view.livePhoto !== livePhoto { view.livePhoto = livePhoto }
    }
}
