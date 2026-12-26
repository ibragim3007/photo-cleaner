import CoreLocation
import Observation
import Photos
import SwiftUI
import UIKit

/// The vault as the app sees it: what's inside, moving photos in and out, albums, compression.
/// One for the app — the swipe screens hide into it, the vault screen shows it.
@MainActor
@Observable
final class VaultLibrary {
    static let shared = VaultLibrary()

    private let store = VaultStore.shared
    let lock = VaultLock.shared

    /// Decrypted only while the vault is open; emptied the moment it locks.
    private(set) var items: [VaultItem] = []
    private(set) var albums: [VaultAlbum] = []
    private(set) var isLoaded = false
    /// How many things are inside — counted from folders, so it's known while locked.
    private(set) var storedCount = 0
    /// Share-extension hides whose originals are still in the library.
    private(set) var pendingRemovals: [VaultPendingRemoval] = []

    /// The vault screen is up (full-screen cover over the whole app).
    var isPresented = false
    /// First «Спрятать» before the vault exists: the setup sheet, and who waits for it.
    var setupRequest: SetupRequest?
    /// App-wide banner (hiding happens on many screens).
    var toast: DSToastMessage?
    /// A hide in flight — its asset IDs, so the card shows it's busy.
    private(set) var hiding: Set<String> = []

    struct SetupRequest: Identifiable {
        let id = UUID()
        let context: String?
        let resume: (Bool) -> Void
    }

    @ObservationIgnored private let thumbnails = NSCache<NSUUID, UIImage>()
    @ObservationIgnored private var observedLockCount = 0

    private init() {
        thumbnails.countLimit = 600
        refreshCount()
    }

    // MARK: Loading

    func refreshCount() {
        let folder = store.root.appending(path: "items")
        storedCount = (try? FileManager.default.contentsOfDirectory(atPath: folder.path).count) ?? 0
    }

    /// Reads (decrypts) everything; only once the vault is open.
    func load() async {
        guard lock.isUnlocked else { return }
        let store = store
        let (items, albums, pending) = await Task.detached(priority: .userInitiated) {
            (store.loadItems(), store.loadAlbums(), store.loadPendingRemovals())
        }.value
        guard lock.isUnlocked else { return }
        self.items = items
        self.albums = albums
        self.pendingRemovals = pending
        storedCount = items.count
        isLoaded = true
    }

    /// Forgets everything decrypted. Called when the vault locks.
    func didLock() {
        items = []
        albums = []
        isLoaded = false
        thumbnails.removeAllObjects()
    }

    // MARK: Images

    func cachedThumbnail(for id: UUID) -> UIImage? {
        thumbnails.object(forKey: id as NSUUID)
    }

    func thumbnail(for id: UUID) async -> UIImage? {
        if let cached = cachedThumbnail(for: id) { return cached }
        let store = store
        let image = await Task.detached(priority: .userInitiated) { store.thumbnail(for: id) }.value
        if let image, lock.isUnlocked { thumbnails.setObject(image, forKey: id as NSUUID) }
        return image
    }

    /// Screen-sized photo for the viewer.
    func image(for item: VaultItem, maxPixelSize: Int) async -> UIImage? {
        let store = store
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? store.data(of: item, .photo) else { return nil }
            return VaultMedia.downsample(data: data, maxPixelSize: maxPixelSize)
        }.value
    }

    /// Plain copies of the item's files in a scratch folder (play, share, Live Photo).
    func plainFiles(for item: VaultItem) async -> [VaultItem.File.Role: URL]? {
        let store = store
        let directory = VaultStore.scratchDirectory()
        return await Task.detached(priority: .userInitiated) {
            try? store.export(item, to: directory)
        }.value
    }

    // MARK: Hide (library → vault)

    enum HideOutcome { case hidden, declined, failed }

    /// Moves library photos and videos into the vault:
    /// sets the vault up if needed → copies and encrypts → removes the originals (one system prompt).
    /// Declined at the prompt, the copies are dropped again: nothing ends up in two places.
    @discardableResult
    func hide(_ assets: [PHAsset], context: String? = nil, announce: Bool = true) async -> HideOutcome {
        guard !assets.isEmpty else { return .declined }
        if !lock.isSetUp {
            guard await requestSetup(context: context) else { return .declined }
        }

        let ids = Set(assets.map(\.localIdentifier))
        hiding.formUnion(ids)
        defer { hiding.subtract(ids) }

        let store = store
        let scratch = VaultStore.scratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        var added: [VaultItem] = []
        for asset in assets {
            guard let draft = await Self.draft(for: asset, in: scratch),
                  let item = await Task.detached(priority: .userInitiated, operation: { try? store.add(draft) }).value
            else {
                rollback(added)
                toast = DSToastMessage(symbol: "exclamationmark", text: String(localized: "Couldn't hide it. The photo is still in your library"), swatch: .delete)
                return .failed
            }
            added.append(item)
        }

        do {
            try await PhotoManager.shared.delete(assets: assets, countsAsCleanup: false)
        } catch {
            // «Не разрешать»: the original stays, so the copy goes.
            rollback(added)
            return .declined
        }

        if isLoaded {
            withAnimation(DS.Motion.standard) {
                items = (items + added).sorted { $0.sortDate > $1.sortDate }
            }
        }
        refreshCount()
        SharedActivity.recordHidden(added.count)
        Achievement.dateShared(.read())
        DSHaptics.shared.play(.save)
        if announce {
            toast = DSToastMessage(
                symbol: "lock.fill",
                text: added.count == 1 ? (added[0].isVideo ? String(localized: "Video is in your vault") : String(localized: "Photo is in your vault")) : String(localized: "\(added.count) items in your vault"),
                swatch: .vault,
                action: .init(title: String(localized: "Open")) { [weak self] in self?.isPresented = true },
                key: "vault.hide"
            )
        }
        return .hidden
    }

    private func rollback(_ added: [VaultItem]) {
        for item in added { store.delete(item.id) }
    }

    private func requestSetup(context: String?) async -> Bool {
        await withCheckedContinuation { continuation in
            setupRequest = SetupRequest(context: context) { continuation.resume(returning: $0) }
        }
    }

    /// Exports what the library holds for the asset — the current version, at full size.
    nonisolated private static func draft(for asset: PHAsset, in directory: URL) async -> VaultDraft? {
        let resources = PHAssetResource.assetResources(for: asset)
        func pick(_ types: [PHAssetResourceType]) -> PHAssetResource? {
            for type in types { if let match = resources.first(where: { $0.type == type }) { return match } }
            return nil
        }
        let originalName = pick([.photo, .video])?.originalFilename

        var files: [VaultDraftFile] = []
        let kind: VaultItem.Kind
        if asset.mediaType == .video {
            guard let video = pick([.fullSizeVideo, .video]),
                  let url = await write(video, named: "video", in: directory) else { return nil }
            files.append(VaultDraftFile(role: .video, url: url, uti: video.uniformTypeIdentifier, originalFilename: renamed(originalName, uti: video.uniformTypeIdentifier)))
            kind = .video
        } else {
            guard let still = pick([.fullSizePhoto, .photo]),
                  let url = await write(still, named: "photo", in: directory) else { return nil }
            files.append(VaultDraftFile(role: .photo, url: url, uti: still.uniformTypeIdentifier, originalFilename: renamed(originalName, uti: still.uniformTypeIdentifier)))
            if asset.mediaSubtypes.contains(.photoLive),
               let motion = pick([.fullSizePairedVideo, .pairedVideo]),
               let motionURL = await write(motion, named: "motion", in: directory) {
                files.append(VaultDraftFile(role: .pairedVideo, url: motionURL, uti: motion.uniformTypeIdentifier, originalFilename: nil))
                kind = .live
            } else {
                kind = .photo
            }
        }

        let thumbnail: Data? = if let video = files.first(where: { $0.role == .video }) {
            await VaultMedia.videoThumbnail(of: video.url)
        } else {
            files.first.flatMap { VaultMedia.thumbnail(ofPhoto: $0.url) }
        }

        return VaultDraft(
            kind: kind,
            files: files,
            capturedAt: asset.creationDate,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            duration: asset.mediaType == .video ? asset.duration : nil,
            latitude: asset.location?.coordinate.latitude,
            longitude: asset.location?.coordinate.longitude,
            isFavorite: asset.isFavorite,
            thumbnail: thumbnail
        )
    }

    /// "IMG_1234.JPG" with a HEIC edit → "IMG_1234.HEIC".
    nonisolated private static func renamed(_ name: String?, uti: String) -> String? {
        guard let name, !name.isEmpty else { return nil }
        return (name as NSString).deletingPathExtension + "." + VaultMedia.fileExtension(for: uti).uppercased()
    }

    nonisolated private static func write(_ resource: PHAssetResource, named name: String, in directory: URL) async -> URL? {
        let url = directory.appending(path: "\(name)-\(UUID().uuidString).\(VaultMedia.fileExtension(for: resource.uniformTypeIdentifier))")
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        do {
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
            return url
        } catch {
            return nil
        }
    }

    // MARK: Restore (vault → library)

    /// Puts items back into the photo library with their date, place and favorite mark,
    /// then removes them from the vault.
    func restore(_ targets: [VaultItem]) async -> Bool {
        guard !targets.isEmpty else { return false }
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        guard status == .authorized || status == .limited else {
            toast = DSToastMessage(symbol: "exclamationmark", text: String(localized: "Allow photo access in Settings"), swatch: .delete)
            return false
        }

        var exported: [(VaultItem, [VaultItem.File.Role: URL])] = []
        for item in targets {
            guard let urls = await plainFiles(for: item) else { continue }
            exported.append((item, urls))
        }
        defer { for (_, urls) in exported { urls.values.forEach { try? FileManager.default.removeItem(at: $0) } } }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                for (item, urls) in exported {
                    let request = PHAssetCreationRequest.forAsset()
                    for file in item.files {
                        guard let url = urls[file.role] else { continue }
                        let options = PHAssetResourceCreationOptions()
                        options.originalFilename = file.originalFilename
                        let type: PHAssetResourceType = switch file.role {
                        case .photo: .photo
                        case .video: .video
                        case .pairedVideo: .pairedVideo
                        }
                        request.addResource(with: type, fileURL: url, options: options)
                    }
                    request.creationDate = item.capturedAt
                    if let lat = item.latitude, let lon = item.longitude {
                        request.location = CLLocation(latitude: lat, longitude: lon)
                    }
                    request.isFavorite = item.isFavorite
                }
            }
        } catch {
            toast = DSToastMessage(symbol: "exclamationmark", text: String(localized: "Couldn't restore to your library"), swatch: .delete)
            return false
        }

        let restored = Set(exported.map(\.0.id))
        for id in restored { store.delete(id) }
        withAnimation(DS.Motion.standard) { items.removeAll { restored.contains($0.id) } }
        refreshCount()
        DSHaptics.shared.play(.save)
        toast = DSToastMessage(
            symbol: "arrow.up.forward",
            text: restored.count == 1 ? String(localized: "Restored to your library") : String(localized: "\(restored.count) restored to your library"),
            swatch: .keep
        )
        return true
    }

    // MARK: Delete

    func delete(_ targets: [VaultItem]) {
        let ids = Set(targets.map(\.id))
        for id in ids {
            store.delete(id)
            thumbnails.removeObject(forKey: id as NSUUID)
        }
        withAnimation(DS.Motion.standard) { items.removeAll { ids.contains($0.id) } }
        refreshCount()
        DSHaptics.shared.play(.delete)
        toast = DSToastMessage(
            symbol: "trash.fill",
            text: ids.count == 1 ? String(localized: "Deleted forever") : String(localized: "\(ids.count) deleted forever"),
            swatch: .delete
        )
    }

    /// The whole vault: files, albums, the key and the code. Nothing can be brought back.
    func eraseEverything() {
        lock.reset()
        didLock()
        pendingRemovals = []
        store.wipe()
        VaultCrypto.deleteKey()
        VaultStore.clearScratch()
        refreshCount()
    }

    // MARK: Favorites & albums

    func toggleFavorite(_ targets: [VaultItem]) {
        let makeFavorite = !targets.allSatisfy(\.isFavorite)
        update(targets) { $0.isFavorite = makeFavorite }
        DSHaptics.shared.play(makeFavorite ? .save : .tap)
    }

    @discardableResult
    func createAlbum(_ rawTitle: String) -> VaultAlbum? {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let album = VaultAlbum(id: UUID(), title: title, createdAt: .now)
        withAnimation(DS.Motion.standard) { albums.append(album) }
        store.saveAlbums(albums)
        return album
    }

    func rename(_ album: VaultAlbum, to rawTitle: String) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = albums.firstIndex(of: album) else { return }
        albums[index].title = title
        store.saveAlbums(albums)
    }

    /// The album goes; its photos stay in the vault.
    func deleteAlbum(_ album: VaultAlbum) {
        withAnimation(DS.Motion.standard) { albums.removeAll { $0.id == album.id } }
        store.saveAlbums(albums)
        update(items.filter { $0.albumIDs.contains(album.id) }) { $0.albumIDs.remove(album.id) }
    }

    func isEvery(_ targets: [VaultItem], in album: VaultAlbum) -> Bool {
        !targets.isEmpty && targets.allSatisfy { $0.albumIDs.contains(album.id) }
    }

    /// Adds all to the album — or takes them out if they're all already there.
    func toggle(_ targets: [VaultItem], in album: VaultAlbum) {
        let remove = isEvery(targets, in: album)
        update(targets) { item in
            if remove { item.albumIDs.remove(album.id) } else { item.albumIDs.insert(album.id) }
        }
        DSHaptics.shared.play(remove ? .tap : .save)
        toast = DSToastMessage(
            symbol: remove ? "minus" : "rectangle.stack.fill",
            text: remove ? String(localized: "Removed from “\(album.title)”") : String(localized: "Added to “\(album.title)”"),
            swatch: .vault,
            key: "vault.album"
        )
    }

    private func update(_ targets: [VaultItem], _ change: (inout VaultItem) -> Void) {
        let ids = Set(targets.map(\.id))
        for index in items.indices where ids.contains(items[index].id) {
            change(&items[index])
            try? store.update(items[index])
        }
    }

    // MARK: Compress

    struct CompressProgress: Equatable {
        var done = 0
        var total = 0
        var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
    }

    private(set) var compressProgress: CompressProgress?

    /// Expected size after compressing at `level`.
    func estimate(_ targets: [VaultItem], level: MediaShrinker.Level) -> (before: Int64, after: Int64) {
        targets.reduce((Int64(0), Int64(0))) { sum, item in
            guard let file = item.primaryFile else { return sum }
            let after = Int64(Double(file.bytes) * level.ratio(isVideo: item.isVideo, uti: file.uti))
            return (sum.0 + item.bytes, sum.1 + item.bytes - file.bytes + after)
        }
    }

    /// Re-encodes inside the vault; returns the bytes saved. Live Photos keep their motion.
    @discardableResult
    func compress(_ targets: [VaultItem], level: MediaShrinker.Level) async -> Int64 {
        compressProgress = CompressProgress(done: 0, total: targets.count)
        defer { compressProgress = nil }
        var saved: Int64 = 0
        let store = store
        for item in targets {
            guard lock.isUnlocked, let file = item.primaryFile else { continue }
            let updated: VaultItem? = await Task.detached(priority: .userInitiated) {
                let scratch = VaultStore.scratchDirectory()
                defer { try? FileManager.default.removeItem(at: scratch) }
                guard let urls = try? store.export(item, to: scratch), let plain = urls[file.role],
                      let result = try? await MediaShrinker.shrink(plain, isVideo: item.isVideo, level: level, in: scratch)
                else { return nil }
                let ext = VaultMedia.fileExtension(for: result.uti).uppercased()
                let name = file.originalFilename.map { ($0 as NSString).deletingPathExtension + "." + ext }
                return try? store.replace(file.role, of: item, with: result.url, uti: result.uti, filename: name)
            }.value
            if let updated, let index = items.firstIndex(where: { $0.id == item.id }) {
                saved += max(0, item.bytes - updated.bytes)
                items[index] = updated
                thumbnails.removeObject(forKey: item.id as NSUUID)
            }
            compressProgress?.done += 1
        }
        DSHaptics.shared.play(saved > 0 ? .save : .tap)
        toast = DSToastMessage(
            symbol: saved > 0 ? "arrow.down.right.and.arrow.up.left" : "checkmark",
            text: saved > 0 ? String(localized: "Compressed: −\(DS.Format.bytes(saved))") : String(localized: "Already small, so we left them as is"),
            swatch: saved > 0 ? .grape : .vault
        )
        return saved
    }

    // MARK: Originals left behind by the share extension

    /// Finds them in the library and removes them in one system prompt.
    func removePendingOriginals() async {
        let pending = pendingRemovals
        guard !pending.isEmpty else { return }
        let clues = pending.map {
            LibraryMatcher.Clue(filename: $0.originalFilename, capturedAt: $0.capturedAt, pixelWidth: $0.pixelWidth, pixelHeight: $0.pixelHeight, isVideo: $0.isVideo)
        }
        let found = await Task.detached(priority: .userInitiated) { LibraryMatcher.find(clues) }.value
        let assets = found.compactMap { $0 }
        if !assets.isEmpty {
            do {
                try await PhotoManager.shared.delete(assets: assets, countsAsCleanup: false)
            } catch {
                return
            }
        }
        store.clearPendingRemovals(Set(pending.map(\.id)))
        withAnimation(DS.Motion.standard) { pendingRemovals = [] }
        toast = assets.isEmpty
            ? DSToastMessage(symbol: "checkmark", text: String(localized: "They're no longer in your library"), swatch: .vault)
            : DSToastMessage(symbol: "checkmark", text: String(localized: "Originals removed from your library"), swatch: .keep)
    }

    func dismissPendingOriginals() {
        store.clearPendingRemovals(Set(pendingRemovals.map(\.id)))
        withAnimation(DS.Motion.standard) { pendingRemovals = [] }
    }
}

// MARK: - Swipe cards that can be hidden

extension LibraryVideo: SwipeVaultHideable { var vaultAsset: PHAsset { asset } }
extension LibraryPhoto: SwipeVaultHideable { var vaultAsset: PHAsset { asset } }
extension JunkPhoto: SwipeVaultHideable { var vaultAsset: PHAsset { asset } }
