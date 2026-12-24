import Photos
import SwiftUI

/// Sharp pictures of the photos on the board and the ones up next, so a duel never
/// waits for the picture. Everything else is let go.
@MainActor
@Observable
final class DuelImages {
    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var requests: [String: Task<Void, Never>] = [:]

    /// Enough to look closer with a pinch.
    private static let side: CGFloat = 1600

    func show(_ ids: [String], asset: (String) -> PHAsset?) {
        let wanted = Set(ids)
        for (id, request) in requests where !wanted.contains(id) {
            request.cancel()
            requests[id] = nil
        }
        images = images.filter { wanted.contains($0.key) }
        for id in ids where images[id] == nil && requests[id] == nil {
            guard let asset = asset(id) else { continue }
            requests[id] = Task {
                // The local preview first: the full one may have to come from iCloud.
                for side in [500, Self.side] {
                    let image = await PhotoManager.shared.requestThumbnail(
                        for: asset, targetSize: CGSize(width: side, height: side)
                    )
                    guard !Task.isCancelled else { return }
                    if let image { images[id] = image }
                }
                requests[id] = nil
            }
        }
    }
}

/// The two photos of a duel. A tap picks the better one; a pinch looks closer —
/// at both at once in a series, so the same spot can be compared.
struct DuelBoard: View {
    let pair: [String]
    /// The one that won the last duel, with its wins in a row — series only.
    var champion: String?
    var wins = 0
    /// Just answered: these are lit up, the other one steps back.
    let picked: Set<String>
    let zoomsTogether: Bool
    let images: DuelImages
    let asset: (String) -> PHAsset?
    let onPick: (String) -> Void

    @State private var zoomed: String?
    @State private var zoom: CGFloat = 1
    @State private var anchor: UnitPoint = .center

    var body: some View {
        GeometryReader { geo in
            let layout = DuelLayout(area: geo.size, first: ratio(0), second: ratio(1), spacing: DS.Spacing.s)
            let stack = layout.isStacked
                ? AnyLayout(VStackLayout(spacing: DS.Spacing.s))
                : AnyLayout(HStackLayout(spacing: DS.Spacing.s))
            stack {
                contender(0, size: layout.first)
                contender(1, size: layout.second)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func ratio(_ index: Int) -> CGFloat {
        guard pair.indices.contains(index), let asset = asset(pair[index]), asset.pixelHeight > 0 else { return 0.75 }
        return CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
    }

    @ViewBuilder
    private func contender(_ index: Int, size: CGSize) -> some View {
        if pair.indices.contains(index) {
            let id = pair[index]
            // The slot stays, the photo in it changes.
            ZStack {
                photo(id, index: index)
                    .id(id)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.88).combined(with: .opacity),
                        removal: .scale(scale: 0.92).combined(with: .opacity)
                    ))
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func photo(_ id: String, index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        let isPicked = picked.contains(id)
        let isOut = !picked.isEmpty && !isPicked
        let isZoomed = zoom > 1 && (zoomsTogether || zoomed == id)
        return DS.Palette.surfaceMuted
            .overlay {
                if let image = images.images[id] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(isZoomed ? zoom : 1, anchor: anchor)
                        .transition(.opacity)
                } else {
                    ProgressView()
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(isPicked ? DS.Swatch.gold.fill : DS.Palette.hairline,
                                   lineWidth: isPicked ? 4 : DS.Line.hairline)
            }
            .overlay(alignment: .topLeading) {
                if champion == id, wins > 0 {
                    WinsBadge(wins: wins)
                        .padding(DS.Spacing.s)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .scaleEffect(isOut ? 0.94 : 1)
            .opacity(isOut ? 0.3 : 1)
            .contentShape(shape)
            .onTapGesture { onPick(id) }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        zoomed = id
                        anchor = value.startAnchor
                        zoom = min(5, max(1, value.magnification))
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { zoom = 1 }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(index == 0 ? Text("First photo") : Text("Second photo"))
            .accessibilityValue(champion == id && wins > 0 ? Text("\(wins) wins in a row") : Text(verbatim: ""))
            .accessibilityHint("Picks this photo as the better one")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onPick(id) }
    }
}

/// A gold crown with the number of duels won in a row.
private struct WinsBadge: View {
    let wins: Int

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            Image(systemName: "crown.fill")
                .font(.system(size: 13, weight: .bold))
            Text("\(wins)")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(wins)))
        }
        .foregroundStyle(DS.Swatch.gold.onFill)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Capsule().fill(DS.Swatch.gold.fill))
    }
}
