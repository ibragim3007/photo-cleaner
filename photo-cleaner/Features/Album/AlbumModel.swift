import Photos
import SwiftUI

/// The photos and videos of one user album, newest additions first.
/// Follows library changes, so a removal (here or in Фото) shows up at once.
@Observable
final class AlbumModel: NSObject, PHPhotoLibraryChangeObserver {
    let album: PhotoAlbum
    private(set) var assets: [PHAsset] = []
    private(set) var isLoaded = false

    init(album: PhotoAlbum) {
        self.album = album
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    var photoCount: Int { assets.lazy.filter { $0.mediaType == .image }.count }
    var videoCount: Int { assets.lazy.filter { $0.mediaType == .video }.count }

    /// «24 фото · 3 видео».
    var summary: String {
        var parts: [String] = []
        if photoCount > 0 { parts.append(String(localized: "\(photoCount) photos")) }
        if videoCount > 0 { parts.append(String(localized: "\(videoCount) videos")) }
        return parts.isEmpty ? String(localized: "Empty") : parts.joined(separator: " · ")
    }

    func load() {
        defer { isLoaded = true }
        guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album.id], options: nil).firstObject else {
            assets = []
            return
        }
        let result = PHAsset.fetchAssets(in: collection, options: nil)
        var loaded: [PHAsset] = []
        loaded.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in loaded.append(asset) }
        // The album keeps the order things were added in — show the latest on top.
        assets = loaded.reversed()
    }

    func remove(_ asset: PHAsset) async {
        do {
            try await PhotoManager.shared.remove(asset, fromAlbumWithID: album.id)
            DSHaptics.shared.play(.tap)
        } catch {
            load()
        }
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            withAnimation(DS.Motion.standard) { self.load() }
        }
    }
}
