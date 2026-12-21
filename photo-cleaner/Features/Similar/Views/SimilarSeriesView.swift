import SwiftUI

/// Completed IDs survive reordering. Kept groups leave the list immediately,
/// but still count towards the total until the pass ends.
struct SimilarSeriesPass {
    var completed = Set<String>()
    private(set) var keptCount = 0
    var focusedID: String?
    private(set) var undo: SimilarViewModel.ReviewUndo?

    var position: Int { completed.count + keptCount + 1 }

    mutating func advance(_ undo: SimilarViewModel.ReviewUndo) {
        if undo.keptAll { keptCount += 1 }
        else { completed.insert(undo.group.id) }
        self.undo = undo
        focusedID = nil
    }

    mutating func goBack() {
        guard let undo else { return }
        completed.remove(undo.group.id)
        if undo.keptAll { keptCount -= 1 }
        focusedID = nil
        self.undo = nil
    }
}

/// Paging only changes the preview. Decisions are made by the two buttons.
struct SimilarSeriesView: View {
    let group: SimilarGroup
    @Binding var focusedID: String?
    let decide: (SimilarPhoto?) -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var current: SimilarPhoto {
        group.photos.first { $0.id == focusedID } ?? group.photos[0]
    }

    var body: some View {
        let compact = verticalSizeClass == .compact
        let layout = compact ? AnyLayout(HStackLayout(spacing: DS.Spacing.m)) : AnyLayout(VStackLayout(spacing: DS.Spacing.m))
        layout {
            TabView(selection: Binding(get: { current.id }, set: { focusedID = $0 })) {
                ForEach(group.photos) { photo in
                    SeriesPhoto(photo: photo).tag(photo.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: DS.Spacing.m) {
                filmstrip
                VStack(spacing: DS.Spacing.xxs) {
                    Button("Keep This Shot") { decide(current) }
                        .buttonStyle(DSPrimaryButtonStyle())
                        .accessibilityHint("Mark the other shots for review before deletion")
                    Button { decide(nil) } label: {
                        Text("Keep All")
                            .dsFont(DS.Typography.button)
                            .foregroundStyle(DS.Palette.accentInk)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
            .frame(maxWidth: compact ? 300 : .infinity)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.vertical, DS.Spacing.s)
        .sensoryFeedback(.selection, trigger: current.id)
    }

    private var filmstrip: some View {
        let selectedID = current.id
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: DS.Spacing.s) {
                    ForEach(Array(group.photos.enumerated()), id: \.element.id) { index, photo in
                        let selected = selectedID == photo.id
                        Button {
                            withAnimation(DS.Motion.standard) { focusedID = photo.id }
                        } label: {
                            VideoThumbnail(asset: photo.asset, pixelSide: 200)
                                .frame(width: 52, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.s))
                                .padding(3)
                                .overlay {
                                    if selected {
                                        RoundedRectangle(cornerRadius: DS.Radius.s + 3)
                                            .strokeBorder(DS.Palette.accent, lineWidth: DS.Line.emphasis)
                                    }
                                }
                        }
                        .buttonStyle(DSPressableButtonStyle())
                        .accessibilityLabel("Shot \(index + 1) of \(group.photos.count)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .id(photo.id)
                    }
                }
            }
            .frame(height: 72)
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollIndicators(.hidden)
            .onChange(of: current.id) { _, id in
                withAnimation(DS.Motion.standard) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

private struct SeriesPhoto: View {
    let photo: SimilarPhoto
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0
    @GestureState private var zoom: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                        .scaleEffect(zoom)
                        .simultaneousGesture(MagnifyGesture().updating($zoom) { value, scale, _ in
                            scale = min(4, max(1, value.magnification))
                        })
                        .accessibilityLabel("Photo")
                } else if failed {
                    Button("Try Again") { attempt += 1 }
                } else {
                    ProgressView()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .task(id: attempt) {
                failed = false
                let size = CGSize(width: geo.size.width * displayScale, height: geo.size.height * displayScale)
                let result = await PhotoManager.shared.requestThumbnail(for: photo.asset, targetSize: size)
                guard !Task.isCancelled else { return }
                image = result
                failed = result == nil
            }
        }
    }
}
