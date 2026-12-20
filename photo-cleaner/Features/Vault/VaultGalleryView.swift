import Photos
import SwiftUI

/// What's inside the vault: filter chips (type, favorites, albums), a month-by-month grid,
/// and the same few actions everywhere — return to the library, share, album, compress, delete.
struct VaultGalleryView: View {
    let onClose: () -> Void

    @State private var library = VaultLibrary.shared
    @State private var lock = VaultLock.shared
    @State private var filter: VaultFilter = .all
    @State private var isSelecting = false
    @State private var selection: Set<UUID> = []
    @State private var opened: VaultItem?
    @State private var sheet: VaultSheet?
    @State private var pendingDelete: [VaultItem] = []
    @State private var namingAlbum: NamingAlbum?
    @State private var albumTitle = ""
    @State private var isSharing = false
    @AppStorage("vault.sortByAdded") private var sortByAdded = false
    @Namespace private var zoom

    private var visible: [VaultItem] {
        let items = library.items.filter(filter.matches)
        return sortByAdded ? items.sorted { $0.addedAt > $1.addedAt } : items
    }

    private var selectedItems: [VaultItem] {
        library.items.filter { selection.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.m) {
                    header
                    if !library.pendingRemovals.isEmpty { pendingBanner }
                    if !library.items.isEmpty { chips }
                    content
                }
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, isSelecting ? 120 : DS.Spacing.xxl)
                .animation(DS.Motion.standard, value: filter)
                .animation(DS.Motion.standard, value: library.pendingRemovals.isEmpty)
            }
            .scrollIndicators(.hidden)
            .dsScreenBackground()
            .toolbar { toolbar }
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .bottom) {
                if isSelecting {
                    VaultActionBar(
                        isEnabled: !selection.isEmpty,
                        onRestore: { restore(selectedItems) },
                        onShare: { share(selectedItems) },
                        onAlbum: { sheet = .albums(selectedItems) },
                        onCompress: { sheet = .compress(selectedItems) },
                        onDelete: { pendingDelete = selectedItems }
                    )
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.bottom, DS.Spacing.xs)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(DS.Motion.standard, value: isSelecting)
            .navigationDestination(item: $opened) { item in
                VaultViewer(items: visible, startID: item.id, actions: viewerActions)
                    .navigationTransition(.zoom(sourceID: item.id, in: zoom))
            }
        }
        .task(id: lock.isUnlocked) { await library.load() }
        .sheet(item: $sheet) { presented in
            switch presented {
            case .albums(let items):
                VaultAlbumSheet(items: items, onNewAlbum: { startNamingAlbum(.new(for: items)) })
                    .presentationDetents([.medium, .large])
            case .compress(let items):
                VaultCompressSheet(items: items) { exitSelection() }
                    .presentationDetents([.height(440)])
            case .importer:
                VaultPhotoPicker { identifiers in
                    sheet = nil
                    Task { await importFromLibrary(identifiers) }
                }
                .ignoresSafeArea()
            case .share(let urls):
                VaultShareSheet(urls: urls)
                    .presentationDetents([.medium, .large])
            case .changeCode:
                VaultChangeCodeSheet()
            }
        }
        .confirmationDialog(
            deleteTitle,
            isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } }),
            titleVisibility: .visible
        ) {
            Button("Delete Forever", role: .destructive) {
                let targets = pendingDelete
                pendingDelete = []
                if opened != nil, targets.contains(where: { $0.id == opened?.id }) { opened = nil }
                library.delete(targets)
                exitSelection()
            }
        } message: {
            Text(pendingDelete.count != 1
                 ? "The files will be erased from the vault, and there are no copies in your library. This can't be undone"
                 : pendingDelete[0].isVideo
                 ? "The video will be erased from the vault, and there's no copy in your library. This can't be undone"
                 : "The photo will be erased from the vault, and there's no copy in your library. This can't be undone")
        }
        .alert(namingAlbum?.title ?? "", isPresented: Binding(get: { namingAlbum != nil }, set: { if !$0 { namingAlbum = nil } })) {
            TextField("Name", text: $albumTitle)
            Button(namingAlbum?.confirm ?? String(localized: "Done")) { finishNamingAlbum() }
            Button("Cancel", role: .cancel) { namingAlbum = nil }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(isSelecting ? (selection.isEmpty ? "Select Items" : "\(selection.count) Selected") : "Vault")
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .contentTransition(.numericText())
                .animation(.snappy, value: selection.count)
            Text(summary)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, DS.Spacing.screen)
        .accessibilityAddTraits(.isHeader)
    }

    private var summary: String {
        guard library.isLoaded else { return String(localized: "Opening…") }
        let items = library.items
        guard !items.isEmpty else {
            return lock.canUseBiometrics
                ? String(localized: "Passcode and \(lock.biometry.title) · only on this iPhone")
                : String(localized: "Passcode-protected · only on this iPhone")
        }
        let videos = items.filter(\.isVideo).count
        let photos = items.count - videos
        var parts: [String] = []
        if photos > 0 { parts.append(String(localized: "\(photos) photos")) }
        if videos > 0 { parts.append(String(localized: "\(videos) videos")) }
        parts.append(DS.Format.bytes(items.reduce(0) { $0 + $1.bytes }))
        return parts.joined(separator: " · ")
    }

    // MARK: Originals still in the library

    private var pendingBanner: some View {
        let count = library.pendingRemovals.count
        return HStack(spacing: DS.Spacing.s) {
            VaultGlyphBadge(glyph: .trash, swatch: .sunset)
            VStack(alignment: .leading, spacing: 2) {
                Text("Originals are still in your library")
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("\(count) hidden via Share")
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            Spacer(minLength: 0)
            Button("Remove") { Task { await library.removePendingOriginals() } }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Swatch.sunset.onFill)
                .padding(.horizontal, DS.Spacing.m)
                .padding(.vertical, DS.Spacing.xs)
                .background(Capsule().fill(DS.Swatch.sunset.fill))
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        }
        .padding(DS.Spacing.m)
        .dsSurface()
        .contextMenu {
            Button("Keep in Library", systemImage: "xmark") { library.dismissPendingOriginals() }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
    }

    // MARK: Filters

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DS.Spacing.xs) {
                ForEach(VaultFilter.fixed(for: library.items), id: \.self) { chip($0) }
                ForEach(library.albums) { album in
                    chip(.album(album.id))
                        .contextMenu {
                            Button("Rename", systemImage: "pencil") { startNamingAlbum(.rename(album)) }
                            Button("Delete Album", systemImage: "trash", role: .destructive) {
                                if filter == .album(album.id) { filter = .all }
                                library.deleteAlbum(album)
                            }
                        }
                }
                Button {
                    startNamingAlbum(.new(for: []))
                } label: {
                    Label("Album", systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .padding(.horizontal, DS.Spacing.s)
                        .frame(height: 36)
                        .overlay(Capsule().strokeBorder(DS.Palette.stroke, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                        .contentShape(.capsule)
                }
                .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
                .accessibilityLabel("New Album")
            }
            .padding(.horizontal, DS.Spacing.screen)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: filter)
    }

    private func chip(_ value: VaultFilter) -> some View {
        let isOn = filter == value
        let count = library.items.filter(value.matches).count
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { filter = value }
        } label: {
            HStack(spacing: 6) {
                if let symbol = value.symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .bold))
                }
                Text(value.title(albums: library.albums))
                if count > 0 && value != .all {
                    Text("\(count)")
                        .monospacedDigit()
                        .foregroundStyle(isOn ? DS.Swatch.vault.onFill : DS.Palette.textSecondary)
                }
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(isOn ? DS.Swatch.vault.onFill : DS.Palette.textPrimary)
            .padding(.horizontal, DS.Spacing.s)
            .frame(height: 36)
            .background {
                if isOn {
                    Capsule().fill(DS.Swatch.vault.fill)
                } else {
                    Capsule().fill(DS.Palette.surface).overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.94))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Grid

    @ViewBuilder
    private var content: some View {
        if !library.isLoaded {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 120)
        } else if library.items.isEmpty {
            emptyVault
        } else if visible.isEmpty {
            DSEmptyState(
                systemName: filter.symbol ?? "rectangle.stack",
                tint: DS.Palette.Tint.vault,
                title: String(localized: "Nothing yet"),
                message: filter.emptyMessage
            )
            .padding(.top, DS.Spacing.xxxl)
        } else {
            grid
        }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)
        return LazyVStack(alignment: .leading, spacing: DS.Spacing.m) {
            ForEach(sections, id: \.title) { section in
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(section.title)
                        .dsFont(DS.Typography.headline)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .padding(.horizontal, DS.Spacing.screen)
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(section.items) { item in
                            cell(item)
                        }
                    }
                }
            }
        }
    }

    private struct MonthSection {
        let title: String
        let items: [VaultItem]
    }

    /// Month by month — "Декабрь 2026".
    private var sections: [MonthSection] {
        let calendar = Calendar.current
        var result: [MonthSection] = []
        for item in visible {
            let date = sortByAdded ? item.addedAt : item.sortDate
            let parts = calendar.dateComponents([.year, .month], from: date)
            let title = "\(DS.Format.monthName(parts.month ?? 1)) \(parts.year ?? 0)"
            if result.last?.title == title {
                result[result.count - 1] = MonthSection(title: title, items: result[result.count - 1].items + [item])
            } else {
                result.append(MonthSection(title: title, items: [item]))
            }
        }
        return result
    }

    private func cell(_ item: VaultItem) -> some View {
        let isSelected = selection.contains(item.id)
        return Button {
            if isSelecting {
                toggle(item)
            } else {
                opened = item
            }
        } label: {
            VaultThumbnail(item: item)
                .overlay {
                    if isSelecting {
                        Rectangle()
                            .strokeBorder(isSelected ? DS.Swatch.vault.fill : Color.clear, lineWidth: 3)
                            .overlay(alignment: .bottomTrailing) {
                                DSSelectionCheck(isOn: isSelected, swatch: .vault, size: 24).padding(6)
                            }
                    }
                }
                .matchedTransitionSource(id: item.id, in: zoom)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .contextMenu {
            itemMenu([item])
        } preview: {
            // A context-menu preview gets no proposed size, so it needs a real frame.
            let ratio = CGFloat(max(1, item.pixelWidth)) / CGFloat(max(1, item.pixelHeight))
            let width: CGFloat = ratio >= 1 ? 340 : max(200, 440 * ratio)
            VaultThumbnail(item: item, isPreview: true)
                .frame(width: width, height: width / ratio)
        }
        .accessibilityLabel(item.isVideo ? Text("Video") : Text("Photo"))
        .accessibilityValue(item.capturedAt.map { DS.Format.date($0) } ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func itemMenu(_ items: [VaultItem]) -> some View {
        Section {
            Button("Restore to Library", systemImage: "arrow.uturn.backward") { restore(items) }
            Button("Share", systemImage: "square.and.arrow.up") { share(items) }
            let favorite = items.allSatisfy(\.isFavorite)
            Button(favorite ? "Remove from Favorites" : "Add to Favorites", systemImage: favorite ? "heart.slash" : "heart") {
                library.toggleFavorite(items)
            }
            Button("Add to Album", systemImage: "rectangle.stack.badge.plus") { sheet = .albums(items) }
            Button("Compress", systemImage: "arrow.down.right.and.arrow.up.left") { sheet = .compress(items) }
        }
        Button("Delete Forever", systemImage: "trash", role: .destructive) { pendingDelete = items }
    }

    // MARK: Empty

    private var emptyVault: some View {
        VStack(spacing: DS.Spacing.l) {
            VaultEmblem(size: 96, isOpen: true)
                .padding(.top, DS.Spacing.xxl)
            VStack(spacing: DS.Spacing.xs) {
                Text("Nothing here yet")
                    .dsFont(DS.Typography.title)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("Hide photos with the Hide button on any swipe card, or add them right from your library")
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            VaultHideHint()
                .padding(.vertical, DS.Spacing.xs)
            Button {
                sheet = .importer
            } label: {
                Label("Add from Library", systemImage: "plus")
            }
            .buttonStyle(DSPrimaryButtonStyle())
        }
        .padding(.horizontal, DS.Spacing.xl)
        .frame(maxWidth: .infinity)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if isSelecting {
                Button(visible.allSatisfy { selection.contains($0.id) } ? "Deselect All" : "Select All") {
                    if visible.allSatisfy({ selection.contains($0.id) }) {
                        selection.removeAll()
                    } else {
                        selection = Set(visible.map(\.id))
                    }
                }
            } else {
                Button(action: onClose) {
                    Label("Close and Lock", systemImage: "lock.fill")
                }
                .accessibilityHint("The vault will lock with your passcode again")
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isSelecting {
                Button("Done") { exitSelection() }
                    .fontWeight(.semibold)
            } else {
                Button {
                    sheet = .importer
                } label: {
                    Label("Add from Library", systemImage: "plus")
                }
                if !library.items.isEmpty {
                    Button("Select") {
                        withAnimation(DS.Motion.standard) { isSelecting = true }
                    }
                }
                settingsMenu
            }
        }
    }

    private var settingsMenu: some View {
        Menu {
            Section("Sort") {
                Picker("Sort", selection: $sortByAdded) {
                    Label("By Date Taken", systemImage: "camera").tag(false)
                    Label("By Date Added", systemImage: "lock").tag(true)
                }
            }
            Section("Security") {
                if lock.biometry != .none {
                    Toggle(isOn: Binding(
                        get: { lock.biometricsEnabled },
                        set: { newValue in
                            if newValue {
                                Task {
                                    if await VaultPasscode.authenticateWithBiometrics(reason: String(localized: "Unlock the vault with \(lock.biometry.title)")) {
                                        lock.biometricsEnabled = true
                                    }
                                }
                            } else {
                                lock.biometricsEnabled = false
                            }
                        }
                    )) {
                        Label(lock.biometry.title, systemImage: lock.biometry.symbol)
                    }
                }
                Button("Change Passcode", systemImage: "key") { sheet = .changeCode }
            }
        } label: {
            Label("Vault Settings", systemImage: "ellipsis")
        }
    }

    // MARK: Actions

    private func toggle(_ item: VaultItem) {
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    private func exitSelection() {
        withAnimation(DS.Motion.standard) {
            isSelecting = false
            selection.removeAll()
        }
    }

    private func restore(_ items: [VaultItem]) {
        Task {
            if await library.restore(items) {
                if items.contains(where: { $0.id == opened?.id }) { opened = nil }
                exitSelection()
            }
        }
    }

    private func share(_ items: [VaultItem]) {
        guard !items.isEmpty, !isSharing else { return }
        isSharing = true
        Task {
            var urls: [URL] = []
            for item in items {
                // The motion of a Live Photo isn't something other apps understand on its own.
                if let files = await library.plainFiles(for: item), let main = files[.photo] ?? files[.video] {
                    urls.append(main)
                }
            }
            isSharing = false
            if !urls.isEmpty { sheet = .share(urls) }
        }
    }

    private func importFromLibrary(_ identifiers: [String]) async {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        await library.hide(assets, announce: false)
    }

    private var viewerActions: VaultViewer.Actions {
        VaultViewer.Actions(
            restore: { restore([$0]) },
            share: { share([$0]) },
            favorite: { library.toggleFavorite([$0]) },
            album: { sheet = .albums([$0]) },
            compress: { sheet = .compress([$0]) },
            delete: { pendingDelete = [$0] }
        )
    }

    private var deleteTitle: String {
        let count = pendingDelete.count
        return count == 1 ? String(localized: "Delete forever?") : String(localized: "Delete \(count) files forever?")
    }

    // MARK: Album naming

    private enum NamingAlbum {
        case new(for: [VaultItem])
        case rename(VaultAlbum)

        var title: String {
            switch self {
            case .new: String(localized: "New Album")
            case .rename: String(localized: "Rename")
            }
        }

        var confirm: String {
            switch self {
            case .new: String(localized: "Create")
            case .rename: String(localized: "Save")
            }
        }
    }

    private func startNamingAlbum(_ naming: NamingAlbum) {
        let hadSheet = sheet != nil
        sheet = nil
        if case .rename(let album) = naming { albumTitle = album.title } else { albumTitle = "" }
        // Let a sheet fold away first, or the alert won't show.
        Task {
            if hadSheet { try? await Task.sleep(for: .milliseconds(450)) }
            namingAlbum = naming
        }
    }

    private func finishNamingAlbum() {
        guard let naming = namingAlbum else { return }
        namingAlbum = nil
        switch naming {
        case .new(let items):
            guard let album = library.createAlbum(albumTitle) else { return }
            if items.isEmpty {
                filter = .album(album.id)
            } else {
                library.toggle(items, in: album)
                exitSelection()
            }
        case .rename(let album):
            library.rename(album, to: albumTitle)
        }
    }
}

// MARK: - Filter

enum VaultFilter: Hashable {
    case all, photos, videos, live, favorites
    case album(UUID)

    /// Type chips worth showing for what's inside: no «Видео» chip in a vault of photos.
    static func fixed(for items: [VaultItem]) -> [VaultFilter] {
        var result: [VaultFilter] = [.all]
        let hasVideos = items.contains(where: \.isVideo)
        if hasVideos && items.contains(where: { !$0.isVideo }) { result += [.photos, .videos] }
        if items.contains(where: { $0.kind == .live }) { result.append(.live) }
        if items.contains(where: \.isFavorite) { result.append(.favorites) }
        return result
    }

    func matches(_ item: VaultItem) -> Bool {
        switch self {
        case .all: true
        case .photos: !item.isVideo
        case .videos: item.isVideo
        case .live: item.kind == .live
        case .favorites: item.isFavorite
        case .album(let id): item.albumIDs.contains(id)
        }
    }

    func title(albums: [VaultAlbum]) -> String {
        switch self {
        case .all: String(localized: "All")
        case .photos: String(localized: "Photos")
        case .videos: String(localized: "Videos")
        case .live: "Live"
        case .favorites: String(localized: "Favorites")
        case .album(let id): albums.first { $0.id == id }?.title ?? String(localized: "Album")
        }
    }

    var symbol: String? {
        switch self {
        case .all: nil
        case .photos: "photo"
        case .videos: "video.fill"
        case .live: "livephoto"
        case .favorites: "heart.fill"
        case .album: "rectangle.stack.fill"
        }
    }

    var emptyMessage: String {
        switch self {
        case .favorites: String(localized: "Tap the heart on anything you want to come back to")
        case .album: String(localized: "Select photos and tap Add to Album")
        default: String(localized: "Hidden files of this type will show up here")
        }
    }
}

enum VaultSheet: Identifiable {
    case albums([VaultItem])
    case compress([VaultItem])
    case importer
    case share([URL])
    case changeCode

    var id: String {
        switch self {
        case .albums: "albums"
        case .compress: "compress"
        case .importer: "importer"
        case .share: "share"
        case .changeCode: "changeCode"
        }
    }
}

// MARK: - Thumbnail

/// A square cell: decrypted thumbnail, video length, Live and favorite marks.
struct VaultThumbnail: View {
    let item: VaultItem
    var isPreview = false

    @State private var image: UIImage?
    private let library = VaultLibrary.shared

    var body: some View {
        Color(DS.Palette.surfaceMuted)
            .aspectRatio(isPreview ? CGFloat(max(1, item.pixelWidth)) / CGFloat(max(1, item.pixelHeight)) : 1, contentMode: .fit)
            .overlay {
                if let image = image ?? library.cachedThumbnail(for: item.id) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) { badges }
            .task(id: item.id) {
                guard image == nil else { return }
                let loaded = await library.thumbnail(for: item.id)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }

    @ViewBuilder
    private var badges: some View {
        if !isPreview {
            let hasBadges = item.isFavorite || item.kind == .live || (item.isVideo && item.duration != nil)
            HStack(spacing: 4) {
                if item.isFavorite {
                    Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold))
                }
                if item.kind == .live {
                    Image(systemName: "livephoto").font(.system(size: 11, weight: .bold))
                }
                if let duration = item.duration, item.isVideo {
                    Text(DS.Format.duration(duration))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(DS.Palette.textOnColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            // A flat scrim pill keeps the marks readable on any photo.
            .background(Capsule().fill(hasBadges ? DS.Palette.scrim : Color.clear))
            .padding(DS.Spacing.xxs)
        }
    }
}

// MARK: - Action bar

/// Selection actions in one flat capsule. Labels under icons — nothing to guess.
struct VaultActionBar: View {
    let isEnabled: Bool
    let onRestore: () -> Void
    let onShare: () -> Void
    let onAlbum: () -> Void
    let onCompress: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            action("Restore", icon: .glyph(.restore), action: onRestore)
            action("Share", icon: .symbol("square.and.arrow.up"), action: onShare)
            action("Add to Album", icon: .symbol("rectangle.stack.badge.plus"), action: onAlbum)
            action("Compress", icon: .glyph(.squeeze), action: onCompress)
            action("Delete", icon: .glyph(.trash), tint: DS.Palette.Tint.delete, action: onDelete)
        }
        .padding(.vertical, DS.Spacing.xs)
        .padding(.horizontal, DS.Spacing.xxs)
        .background(Capsule().fill(DS.Palette.surface))
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : DS.Opacity.disabled)
        .animation(DS.Motion.standard, value: isEnabled)
    }

    private func action(_ title: LocalizedStringKey, icon: DSGlossyBadge.Icon, tint: Color = DS.Palette.textPrimary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Group {
                    switch icon {
                    case .glyph(let glyph): DSGlyphView(glyph: glyph, size: 22, weight: 0.1, color: tint)
                    case .symbol(let name): Image(systemName: name).font(.system(size: 19, weight: .medium)).foregroundStyle(tint)
                    }
                }
                .frame(height: 24)
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
    }
}

// MARK: - Hint

/// Miniature swipe card with the «Спрятать» capsule — shows where the button lives.
struct VaultHideHint: View {
    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
            .fill(DS.Swatch.sky.fill)
            .frame(width: 120, height: 150)
            .overlay(alignment: .topLeading) {
                SwipeHideLabel(isBusy: false, compact: true)
                    .padding(DS.Spacing.xs)
                    .environment(\.colorScheme, .dark)
            }
            .overlay {
                Image(systemName: "photo")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(DS.Swatch.sky.onFill)
            }
            .accessibilityHidden(true)
    }
}
