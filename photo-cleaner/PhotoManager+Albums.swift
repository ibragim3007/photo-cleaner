import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers
import CoreTransferable

/// A user album that photos can be added to.
struct PhotoAlbum: Identifiable, Hashable {
    let id: String
    let title: String
}

extension PhotoManager {
    /// The app's own album for photos worth remembering (swipe up / ★).
    static let momentsAlbumTitle = "Лучшие моменты"

    // MARK: Albums

    /// Regular user albums that accept new photos, in the user's own order.
    func fetchUserAlbums() -> [PhotoAlbum] {
        let result = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var albums: [PhotoAlbum] = []
        result.enumerateObjects { collection, _, _ in
            guard collection.canPerform(.addContent) else { return }
            albums.append(PhotoAlbum(id: collection.localIdentifier, title: collection.localizedTitle ?? "Без названия"))
        }
        return albums
    }

    /// IDs of the user albums that already contain this photo.
    func albumIDs(containing asset: PHAsset) -> Set<String> {
        let result = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        var ids = Set<String>()
        result.enumerateObjects { collection, _, _ in ids.insert(collection.localIdentifier) }
        return ids
    }

    func add(_ asset: PHAsset, toAlbumWithID albumID: String) async throws {
        let album = try collection(withID: albumID)
        try await performChanges {
            PHAssetCollectionChangeRequest(for: album)?.addAssets([asset] as NSArray)
        }
    }

    func remove(_ asset: PHAsset, fromAlbumWithID albumID: String) async throws {
        let album = try collection(withID: albumID)
        try await performChanges {
            PHAssetCollectionChangeRequest(for: album)?.removeAssets([asset] as NSArray)
        }
    }

    /// Creates a new album and puts the photo in it, in one change.
    func createAlbum(titled title: String, adding asset: PHAsset) async throws {
        try await performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            request.addAssets([asset] as NSArray)
        }
    }

    private func collection(withID id: String) throws -> PHAssetCollection {
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw NSError(domain: "PhotoCleaner", code: 2, userInfo: [NSLocalizedDescriptionKey: "Album not found"])
        }
        return album
    }

    private func performChanges(_ changes: @escaping () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges(changes) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: NSError(domain: "PhotoCleaner", code: 3, userInfo: [NSLocalizedDescriptionKey: "Change failed"]))
                }
            }
        }
    }
}

// MARK: - Sharing

/// A library photo that the share sheet can send. The full image is only
/// loaded (as JPEG, the most compatible format) when the user picks a destination.
nonisolated struct ShareablePhoto: Transferable, @unchecked Sendable {
    let asset: PHAsset

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { photo in
            try await photo.jpegData()
        }
    }

    private func jpegData() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.version = .current

            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, typeIdentifier, _, _ in
                guard let data else {
                    continuation.resume(throwing: CocoaError(.fileReadUnknown))
                    return
                }
                if let typeIdentifier, UTType(typeIdentifier)?.conforms(to: .jpeg) == true {
                    continuation.resume(returning: data)
                    return
                }
                // HEIC and friends → JPEG so every app can open it.
                guard let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.92) else {
                    continuation.resume(throwing: CocoaError(.fileReadCorruptFile))
                    return
                }
                continuation.resume(returning: jpeg)
            }
        }
    }
}
