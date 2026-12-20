import AVFoundation
import Photos

/// A library video plus what the compress screens need to show and sort it.
nonisolated struct LibraryVideo: Identifiable, Hashable, @unchecked Sendable {
    let asset: PHAsset
    /// Storage taken by every resource of the asset — what deleting it frees.
    let bytes: Int64

    var id: String { asset.localIdentifier }
    var duration: TimeInterval { asset.duration }
    var pixelSize: CGSize { CGSize(width: asset.pixelWidth, height: asset.pixelHeight) }
    var shortSide: Double { Double(min(asset.pixelWidth, asset.pixelHeight)) }
}

/// PhotoKit access for the video compressor. Everything here is safe to call off the main actor.
nonisolated enum VideoLibrary {
    // MARK: Fetching

    /// Every video in the library, heaviest first.
    /// `excluded` local identifiers are skipped before their sizes are read.
    static func fetchVideos(excluding excluded: Set<String> = []) -> [LibraryVideo] {
        let all: [LibraryVideo]
        if let videos = memo.current() {
            all = videos
        } else {
            let token = LibraryStamp.now
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
            let result = PHAsset.fetchAssets(with: options)

            var videos: [LibraryVideo] = []
            videos.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                videos.append(LibraryVideo(asset: asset, bytes: AssetIndex.shared.bytes(of: asset)))
            }
            AssetIndex.shared.save()
            all = videos.sorted { $0.bytes > $1.bytes }
            memo.store(all, token: token)
        }
        guard !excluded.isEmpty else { return all }
        return all.filter { !excluded.contains($0.id) }
    }

    /// The last full list, while the library stays as it was.
    static let memo = LibraryMemo<[LibraryVideo]>()

    /// Reads PhotoKit directly — callers on the main actor use it. Bulk scans go through `AssetIndex`.
    static func fileSize(of asset: PHAsset) -> Int64 {
        PHAssetResource.assetResources(for: asset).reduce(into: Int64(0)) { total, resource in
            // Not public API, but the only cheap way to read sizes without streaming the files.
            if let size = resource.value(forKey: "fileSize") as? CLong {
                total += Int64(size)
            } else if let size = resource.value(forKey: "fileSize") as? Int64 {
                total += size
            }
        }
    }

    // MARK: Reading

    /// The playable video. With `allowsNetwork`, iCloud originals are downloaded first
    /// and `onDownload` reports 0…1; without it, videos that aren't on the device fail fast.
    static func avAsset(
        for asset: PHAsset,
        allowsNetwork: Bool = true,
        onDownload: (@Sendable (Double) -> Void)? = nil
    ) async throws -> AVAsset {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = allowsNetwork
            options.deliveryMode = .highQualityFormat
            options.version = .current
            if let onDownload {
                options.progressHandler = { progress, _, _, _ in onDownload(progress) }
            }

            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, info in
                if let avAsset {
                    continuation.resume(returning: avAsset)
                } else if (info?[PHImageCancelledKey] as? Bool) == true {
                    continuation.resume(throwing: CancellationError())
                } else {
                    let error = info?[PHImageErrorKey] as? Error
                    continuation.resume(throwing: error ?? CompressionError.unavailable)
                }
            }
        }
    }

    // MARK: Writing

    /// Adds the compressed file to the library as a new video that keeps the original's
    /// date, place, favorite flag and albums. The file is moved, not copied.
    /// Returns the new video's local identifier (for the before/after comparison).
    @discardableResult
    static func saveCompressedVideo(at url: URL, replacing original: PHAsset) async throws -> String? {
        var albums: [PHAssetCollection] = []
        PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
            .enumerateObjects { collection, _, _ in
                if collection.canPerform(.addContent) { albums.append(collection) }
            }
        let targetAlbums = albums
        let createdID = CreatedAssetID()

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = true
            request.addResource(with: .video, fileURL: url, options: options)
            request.creationDate = original.creationDate
            request.location = original.location
            request.isFavorite = original.isFavorite

            if let placeholder = request.placeholderForCreatedAsset {
                createdID.value = placeholder.localIdentifier
                for album in targetAlbums {
                    PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                }
            }
        }
        return createdID.value
    }
}

/// Carries the placeholder's identifier out of the `performChanges` block.
nonisolated private final class CreatedAssetID: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?

    var value: String? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

nonisolated enum CompressionError: LocalizedError {
    case unavailable
    case noVideoTrack
    case unsupported
    case notEnoughSpace
    case failed(Error?)

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "Video unavailable")
        case .noVideoTrack: String(localized: "The file has no video track")
        case .unsupported: String(localized: "Format not supported")
        case .notEnoughSpace: String(localized: "Not enough space on your device")
        case .failed(let error): error?.localizedDescription ?? String(localized: "Couldn't compress")
        }
    }
}
