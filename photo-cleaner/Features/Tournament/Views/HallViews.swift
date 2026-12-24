import Photos
import SwiftUI

/// The winners of the cups, newest first.
struct HallGrid: View {
    let hall: [(entry: HallEntry, asset: PHAsset)]
    let zoom: Namespace.ID
    let onOpen: (String) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs), count: 3)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
        LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
            ForEach(hall, id: \.entry.id) { item in
                Button { onOpen(item.entry.id) } label: {
                    VideoThumbnail(asset: item.asset)
                        .aspectRatio(0.8, contentMode: .fit)
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
                        .overlay(alignment: .bottomLeading) { CupBadge(size: item.entry.cup).padding(6) }
                        .contentShape(shape)
                }
                .buttonStyle(DSPressableButtonStyle())
                .matchedTransitionSource(id: item.entry.id, in: zoom) { $0.clipShape(shape) }
                .accessibilityLabel("Best of \(item.entry.cup)")
                .accessibilityHint("Opens full screen")
            }
        }
    }
}

/// How big a cup the photo won.
private struct CupBadge: View {
    let size: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "crown.fill")
                .font(.system(size: 9, weight: .bold))
            Text(verbatim: "\(size)")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(DS.Swatch.gold.onFill)
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(Capsule().fill(DS.Swatch.gold.fill))
    }
}

/// Full-screen pager over the hall: share a photo or take it out.
struct HallViewer: View {
    @State private var tournament = Tournament.shared
    @Binding var selection: String?
    @State private var sharer = SwipeSharer()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let hall = tournament.hall
        let current = hall.first { $0.entry.id == selection }
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(hall, id: \.entry.id) { item in
                    ZoomablePhotoPage(asset: item.asset)
                        .tag(Optional(item.entry.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(current.map { String(localized: "Best of \($0.entry.cup)") } ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let current {
                        Button("Share", systemImage: "square.and.arrow.up") {
                            Task { await sharer.share(current.asset) }
                        }
                        Button("Remove from Hall", systemImage: "star.slash") { remove(current.entry.id) }
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// Moves to the neighbor first, so the pager doesn't jump to the start.
    private func remove(_ id: String) {
        let ids = tournament.hall.map(\.entry.id)
        guard let index = ids.firstIndex(of: id) else { return }
        DSHaptics.shared.play(.tap)
        guard ids.count > 1 else {
            tournament.removeFromHall(id)
            return dismiss()
        }
        withAnimation(DS.Motion.standard) {
            selection = index + 1 < ids.count ? ids[index + 1] : ids[index - 1]
            tournament.removeFromHall(id)
        }
    }
}
