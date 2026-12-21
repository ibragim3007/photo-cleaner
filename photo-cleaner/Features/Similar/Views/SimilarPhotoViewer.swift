import Photos
import SwiftUI

/// Full-screen look at the photos picked for deletion: swipe between them,
/// pinch to zoom, tap anywhere (or pull down) to go back to the grid.
struct SimilarPhotoViewer: View {
    let photos: [SimilarPhoto]
    /// The photo on screen. The grid follows it, so the zoom lands back on the right cell.
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss

    private var index: Int? {
        photos.firstIndex { $0.id == selection }
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(photos) { photo in
                ViewerPage(photo: photo)
                    .tag(Optional(photo.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .overlay(alignment: .top) { counter }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .accessibilityAction(.escape) { dismiss() }
        .accessibilityAction(named: Text("Close")) { dismiss() }
        // The last photo was deleted elsewhere: nothing left to show.
        .onChange(of: photos.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    /// «12 / 74 · 3.4 MB» on a small dark pill.
    @ViewBuilder
    private var counter: some View {
        if let index {
            HStack(spacing: DS.Spacing.xs) {
                Text("\(index + 1) / \(photos.count)")
                    .contentTransition(.numericText(value: Double(index)))
                Text(DS.Format.bytes(photos[index].bytes))
                    .foregroundStyle(.white.opacity(0.6))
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
            .allowsHitTesting(false)
        }
    }
}

/// One photo, fit to the screen: the grid's thumbnail at once, the sharp one when it arrives.
private struct ViewerPage: View {
    let photo: SimilarPhoto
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
            .task(id: photo.id) {
                // The grid already has this size cached, so the page is never blank.
                if image == nil {
                    image = await PhotoManager.shared.requestThumbnail(for: photo.asset, targetSize: CGSize(width: 400, height: 400))
                }
                let side = max(geo.size.width, geo.size.height) * displayScale
                if let sharp = await PhotoManager.shared.requestThumbnail(
                    for: photo.asset,
                    targetSize: CGSize(width: side, height: side),
                    resizeMode: .exact
                ), !Task.isCancelled {
                    image = sharp
                }
            }
        }
    }
}
