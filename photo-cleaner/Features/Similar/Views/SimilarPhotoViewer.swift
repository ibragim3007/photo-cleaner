import Photos
import SwiftUI

/// Full-screen look at the photos picked for deletion: swipe between them,
/// pinch to zoom, tap anywhere (or pull down) to go back to the grid.
/// «Не удалять» takes the photo on screen out of the deletion; it stays in the pager
/// (dimmed, marked) so the choice can be turned back until the viewer closes.
struct SimilarPhotoViewer: View {
    /// The list as it was when the viewer opened.
    let photos: [SimilarPhoto]
    /// The photo on screen. The grid follows it, so the zoom lands back on the right cell.
    @Binding var selection: String?
    let isMarked: (SimilarPhoto) -> Bool
    let setMarked: (Bool, SimilarPhoto) -> Void
    @Environment(\.dismiss) private var dismiss

    private var index: Int? {
        photos.firstIndex { $0.id == selection }
    }

    private var current: SimilarPhoto? {
        index.map { photos[$0] }
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(photos) { photo in
                ZoomablePhotoPage(asset: photo.asset)
                    .opacity(isMarked(photo) ? 1 : 0.55)
                    .animation(DS.Motion.standard, value: isMarked(photo))
                    .tag(Optional(photo.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        // Over the pager, not in it: a tap on these doesn't close the viewer.
        .overlay(alignment: .top) { counter }
        .overlay(alignment: .bottom) { markButton }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .accessibilityAction(.escape) { dismiss() }
        .accessibilityAction(named: Text("Close")) { dismiss() }
        .sensoryFeedback(.selection, trigger: current.map(isMarked))
        // The last photo was deleted elsewhere: nothing left to show.
        .onChange(of: photos.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    /// «12 / 74 · 3.4 MB», or a green «Will stay» once the photo is taken out.
    @ViewBuilder
    private var counter: some View {
        if let index, let current {
            HStack(spacing: DS.Spacing.xs) {
                Text("\(index + 1) / \(photos.count)")
                    .contentTransition(.numericText(value: Double(index)))
                if isMarked(current) {
                    Text(DS.Format.bytes(current.bytes))
                        .foregroundStyle(.white.opacity(0.6))
                } else {
                    Label("Will stay", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(DS.Swatch.keep.ink)
                        .transition(.blurReplace)
                }
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.xs)
            .background(Capsule().fill(.black.opacity(0.45)))
            .background(Capsule().fill(.ultraThinMaterial))
            .padding(.top, DS.Spacing.xs)
            .animation(DS.Motion.standard, value: index)
            .animation(DS.Motion.standard, value: isMarked(current))
            .allowsHitTesting(false)
        }
    }

    /// «Не удалять» while the photo is marked; «Удалить» puts it back.
    @ViewBuilder
    private var markButton: some View {
        if let current {
            let marked = isMarked(current)
            Button {
                setMarked(!marked, current)
            } label: {
                Label(
                    marked ? String(localized: "Don't Delete") : String(localized: "Delete"),
                    systemImage: marked ? "arrow.uturn.backward" : "trash"
                )
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(marked ? .white : DS.Swatch.delete.ink)
                .contentTransition(.symbolEffect(.replace))
                .padding(.horizontal, DS.Spacing.l)
                .frame(minHeight: 52)
                .background(Capsule().fill(.black.opacity(0.45)))
                .background(Capsule().fill(.ultraThinMaterial))
                .contentShape(Capsule())
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
            .padding(.bottom, DS.Spacing.l)
            .animation(DS.Motion.standard, value: marked)
        }
    }
}

/// One photo, fit to the screen: the grid's thumbnail at once, the sharp one when it arrives.
struct ZoomablePhotoPage: View {
    let asset: PHAsset
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var zoom: CGFloat = 1
    @State private var anchor: UnitPoint = .center

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoom, anchor: anchor)
                        .accessibilityLabel("Photo")
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        anchor = value.startAnchor
                        zoom = min(4, max(1, value.magnification))
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { zoom = 1 }
                    }
            )
            .task(id: asset.localIdentifier) {
                // The grid already has this size cached, so the page is never blank.
                if image == nil {
                    image = await PhotoManager.shared.requestThumbnail(for: asset, targetSize: CGSize(width: 400, height: 400))
                }
                let side = max(geo.size.width, geo.size.height) * displayScale
                if let sharp = await PhotoManager.shared.requestThumbnail(
                    for: asset,
                    targetSize: CGSize(width: side, height: side),
                    resizeMode: .exact
                ), !Task.isCancelled {
                    image = sharp
                }
            }
        }
    }
}
