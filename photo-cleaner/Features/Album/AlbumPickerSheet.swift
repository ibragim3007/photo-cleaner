import Photos
import SwiftUI

/// «В альбом»: the user's albums in one horizontal row, the most recently used first and
/// already picked — so the usual case is swipe up, tap the button. «+» names a new album
/// right in the sheet, with this photo as its cover.
struct AlbumPickerSheet: View {
    let asset: PHAsset
    let onPick: (AlbumChoice) -> Void

    @State private var shelf = AlbumShelf.shared
    @State private var selection: String?
    /// Albums that already hold this photo.
    @State private var memberOf: Set<String> = []
    @State private var isNaming = false
    @State private var newTitle = ""
    @State private var photo: UIImage?
    @State private var sheetHeight: CGFloat = 330
    @State private var rowHeight: CGFloat = 0
    @FocusState private var isTitleFocused: Bool

    private var haptics: DSHaptics { .shared }
    private static let suggestedID = "suggested.moments"

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            header
                .padding(.horizontal, DS.Spacing.xl)

            ZStack(alignment: .topLeading) {
                if isNaming {
                    namingRow
                        .padding(.horizontal, DS.Spacing.xl)
                        .frame(minHeight: rowHeight, alignment: .center)
                        .transition(.asymmetric(
                            insertion: .offset(x: 40).combined(with: .opacity),
                            removal: .offset(x: 40).combined(with: .opacity)
                        ))
                } else {
                    shelfRow
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { rowHeight = $0 }
                        .transition(.asymmetric(
                            insertion: .offset(x: -40).combined(with: .opacity),
                            removal: .offset(x: -40).combined(with: .opacity)
                        ))
                }
            }

            confirmButton
                .padding(.horizontal, DS.Spacing.xl)
        }
        .padding(.top, DS.Spacing.xl)
        .padding(.bottom, DS.Spacing.xs)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { sheetHeight = $0 }
        .presentationDetents([.height(sheetHeight)])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.sheet)
        .task { await load() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            Text(isNaming ? "New Album" : "Add to Album")
                .dsFont(DS.Typography.title)
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            Button(action: toggleNaming) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .rotationEffect(.degrees(isNaming ? 45 : 0))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(DS.Palette.surfaceMuted))
                    .contentShape(Circle())
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.88))
            .accessibilityLabel(isNaming ? Text("Back to Albums") : Text("New Album"))
        }
    }

    // MARK: Shelf

    private struct Tile: Identifiable {
        let id: String
        let title: String
        let count: Int?
        let cover: PHAsset?
        let choice: AlbumChoice
    }

    /// Real albums; with none yet, «Лучшие моменты» waits to be made on first use.
    private var tiles: [Tile] {
        if shelf.hasLoaded, shelf.entries.isEmpty {
            return [Tile(
                id: Self.suggestedID,
                title: PhotoManager.momentsAlbumTitle,
                count: nil,
                cover: nil,
                choice: .new(title: PhotoManager.momentsAlbumTitle)
            )]
        }
        return shelf.entries.map {
            Tile(id: $0.id, title: $0.album.title, count: $0.count, cover: $0.cover, choice: .album($0.album))
        }
    }

    private var selectedTile: Tile? {
        tiles.first { $0.id == selection }
    }

    private var shelfRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: DS.Spacing.s) {
                    if !shelf.hasLoaded && shelf.entries.isEmpty {
                        ForEach(0..<3, id: \.self) { _ in AlbumTilePlaceholder() }
                    } else {
                        ForEach(tiles) { tile in
                            AlbumTileView(
                                title: tile.title,
                                detail: detail(for: tile),
                                isMember: memberOf.contains(tile.id),
                                cover: tile.cover,
                                isSuggestion: tile.id == Self.suggestedID,
                                isSelected: selection == tile.id
                            ) {
                                select(tile)
                            }
                            .id(tile.id)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, DS.Spacing.xl, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .onChange(of: selection) { _, id in
                guard let id else { return }
                withAnimation(DS.Motion.standard) { proxy.scrollTo(id) }
            }
        }
    }

    private func detail(for tile: Tile) -> String {
        if memberOf.contains(tile.id) { return String(localized: "Already here") }
        guard let count = tile.count else { return String(localized: "New") }
        return count == 0 ? String(localized: "Empty") : "\(count)"
    }

    // MARK: Naming

    private var namingRow: some View {
        HStack(spacing: DS.Spacing.m) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .fill(DS.Palette.surfaceMuted)
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                }
            }
            .frame(width: AlbumTileView.side, height: AlbumTileView.side)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(DS.Palette.accent, lineWidth: 3)
            )
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                TextField("Name", text: $newTitle)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .tint(DS.Palette.accent)
                    .focused($isTitleFocused)
                    .submitLabel(.done)
                    .onSubmit(confirm)
                    .padding(.horizontal, DS.Spacing.m)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                            .fill(DS.Palette.surfaceMuted)
                    )
                Text("This photo will be the first in the album")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .padding(.leading, DS.Spacing.xxs)
            }
        }
    }

    // MARK: Button

    private var trimmedTitle: String {
        newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var buttonTitle: String {
        if isNaming { return String(localized: "Create and Add") }
        guard let tile = selectedTile else { return String(localized: "Add") }
        if memberOf.contains(tile.id) { return String(localized: "Done") }
        return String(localized: "Add to “\(tile.title)”")
    }

    private var canConfirm: Bool {
        isNaming ? !trimmedTitle.isEmpty : selectedTile != nil
    }

    private var confirmButton: some View {
        Button(action: confirm) {
            Text(buttonTitle)
                .lineLimit(1)
                .truncationMode(.middle)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.2), value: buttonTitle)
        }
        .buttonStyle(.dsPrimary)
        .disabled(!canConfirm)
    }

    // MARK: Actions

    private func load() async {
        memberOf = shelf.albumIDs(containing: asset)
        preselect()
        async let photoLoad = PhotoManager.shared.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: 300, height: 300),
            contentMode: .aspectFill
        )
        await shelf.refresh()
        preselect()
        photo = await photoLoad
    }

    /// The most recently used album that doesn't hold the photo yet; else simply the first.
    private func preselect() {
        guard selection == nil || !tiles.contains(where: { $0.id == selection }) else { return }
        selection = (tiles.first { !memberOf.contains($0.id) } ?? tiles.first)?.id
    }

    private func select(_ tile: Tile) {
        guard selection != tile.id else { return }
        haptics.play(.tap)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { selection = tile.id }
    }

    private func toggleNaming() {
        haptics.play(.tap)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { isNaming.toggle() }
        isTitleFocused = isNaming
        if !isNaming { newTitle = "" }
    }

    private func confirm() {
        guard canConfirm else { return }
        if isNaming {
            isTitleFocused = false
            onPick(.new(title: trimmedTitle))
        } else if let tile = selectedTile {
            onPick(tile.choice)
        }
    }
}

// MARK: - Tile

/// One album: its cover, title and how many items it holds. Picked — a blue ring and a check.
struct AlbumTileView: View {
    static let side: CGFloat = 100

    let title: String
    let detail: String
    let isMember: Bool
    let cover: PHAsset?
    var isSuggestion = false
    let isSelected: Bool
    let action: () -> Void

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    init(
        title: String,
        detail: String,
        isMember: Bool,
        cover: PHAsset?,
        isSuggestion: Bool = false,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.isMember = isMember
        self.cover = cover
        self.isSuggestion = isSuggestion
        self.isSelected = isSelected
        self.action = action
        // A cover seen before shows up with the tile, without a blank frame first.
        _image = State(initialValue: cover.flatMap { AlbumShelf.shared.cachedCover(for: $0) })
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: DS.Spacing.xs) {
                artwork
                VStack(spacing: 1) {
                    Text(title)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(detail)
                        .font(.system(.caption, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(isMember ? AnyShapeStyle(DS.Palette.Tint.keep) : AnyShapeStyle(DS.Palette.textSecondary))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: Self.side)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .task(id: cover?.localIdentifier) { await loadCover() }
    }

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(isSuggestion ? DS.Swatch.gold.fill : DS.Palette.surfaceMuted)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else if isSuggestion {
                Image(systemName: "star.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(DS.Swatch.gold.onFill)
            } else if cover == nil {
                Image(systemName: "rectangle.stack")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .strokeBorder(isSelected ? DS.Palette.accent : DS.Palette.hairline, lineWidth: isSelected ? 3 : 1)
        }
        .overlay(alignment: .topTrailing) {
            if isSelected {
                DSSelectionCheck(isOn: true, swatch: .ocean, size: 24)
                    .padding(6)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .scaleEffect(isSelected ? 1 : 0.96)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }

    private func loadCover() async {
        guard let cover else {
            image = nil
            return
        }
        if let cached = AlbumShelf.shared.cachedCover(for: cover) {
            image = cached
            return
        }
        let loaded = await AlbumShelf.shared.cover(for: cover, side: Self.side * displayScale)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { image = loaded }
    }
}

/// A tile's outline while the albums load for the very first time.
private struct AlbumTilePlaceholder: View {
    @State private var isBright = false

    var body: some View {
        VStack(spacing: DS.Spacing.xs) {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(DS.Palette.surfaceMuted)
                .frame(width: AlbumTileView.side, height: AlbumTileView.side)
            Capsule()
                .fill(DS.Palette.surfaceMuted)
                .frame(width: 60, height: 12)
                .padding(.top, 3)
            Capsule()
                .fill(DS.Palette.surfaceMuted)
                .frame(width: 28, height: 9)
        }
        .opacity(isBright ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.8).repeatForever(), value: isBright)
        .onAppear { isBright = true }
        .accessibilityHidden(true)
    }
}
