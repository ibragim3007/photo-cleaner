import Foundation
import Photos
import UIKit

enum PhotoAuthorizationState: Equatable {
    case notDetermined
    case restricted
    case denied
    case authorized
    case limited

    static func from(_ status: PHAuthorizationStatus) -> PhotoAuthorizationState {
        switch status {
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        case .authorized: return .authorized
        case .limited: return .limited
        @unknown default: return .denied
        }
    }

    /// Full or limited access — enough to work with the library.
    var isGranted: Bool { self == .authorized || self == .limited }
}

final class PhotoManager {
    static let shared = PhotoManager()

    private let imageManager = PHCachingImageManager()
    private init() {}

    // MARK: Authorization

    func currentAuthorization() -> PhotoAuthorizationState {
        PhotoAuthorizationState.from(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func requestAuthorization() async -> PhotoAuthorizationState {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return PhotoAuthorizationState.from(status)
    }

    // MARK: Fetching (Screenshots)

    /// Screenshots, newest first, leaving out `excluded` local identifiers;
    /// with `end`, only the ones taken before it.
    func fetchScreenshots(before end: Date? = nil, excluding excluded: Set<String> = []) -> [PHAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "mediaType == %d AND (mediaSubtypes & %d) != 0",
            PHAssetMediaType.image.rawValue, PHAssetMediaSubtype.photoScreenshot.rawValue
        )
        if let end, let screenshots = options.predicate {
            options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                screenshots, NSPredicate(format: "creationDate < %@", end as NSDate),
            ])
        }
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            if !excluded.contains(asset.localIdentifier) { assets.append(asset) }
        }
        return assets
    }

    /// Assets still in the library, by local identifier. Missing ones are simply absent.
    func assets(withIDs ids: [String]) -> [String: PHAsset] {
        guard !ids.isEmpty else { return [:] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var found = [String: PHAsset](minimumCapacity: result.count)
        result.enumerateObjects { asset, _, _ in found[asset.localIdentifier] = asset }
        return found
    }

    // MARK: Fetching (Random Photos)

    /// Random images across the whole library, leaving out `excluded` local identifiers
    /// (photos the user already chose to keep).
    /// Note: This returns random assets by randomly sampling indices from PHFetchResult.
    func fetchRandomPhotos(limit: Int = 250, excluding excluded: Set<String> = []) -> [PHAsset] {
        let options = PHFetchOptions()
        let isImage = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        // Filtered by Photos itself, so kept photos are never even loaded.
        options.predicate = excluded.isEmpty
            ? isImage
            : NSCompoundPredicate(andPredicateWithSubpredicates: [
                isImage,
                NSPredicate(format: "NOT (localIdentifier IN %@)", Array(excluded)),
            ])
        // No sort needed for randomness.

        let result = PHAsset.fetchAssets(with: options)
        let total = result.count
        guard total > 0 else { return [] }

        let count = min(limit, total)
        if count == total {
            var all: [PHAsset] = []
            all.reserveCapacity(total)
            result.enumerateObjects { asset, _, _ in all.append(asset) }
            all.shuffle()
            return all
        }

        var chosen = Set<Int>()
        chosen.reserveCapacity(count)
        while chosen.count < count {
            chosen.insert(Int.random(in: 0..<total))
        }

        var assets: [PHAsset] = []
        assets.reserveCapacity(count)
        for idx in chosen {
            assets.append(result.object(at: idx))
        }
        assets.shuffle()
        return assets
    }

    // MARK: Fetching (Period)

    /// Images taken within `interval`, newest first, leaving out `excluded` local identifiers.
    func fetchPhotos(in interval: DateInterval, limit: Int = 1000, excluding excluded: Set<String> = []) -> [PHAsset] {
        var predicates = [
            NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue),
            NSPredicate(format: "creationDate >= %@ AND creationDate < %@", interval.start as NSDate, interval.end as NSDate),
        ]
        if !excluded.isEmpty {
            predicates.append(NSPredicate(format: "NOT (localIdentifier IN %@)", Array(excluded)))
        }
        let options = PHFetchOptions()
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = limit

        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }

    // MARK: Thumbnails

    /// One image at `targetSize`. Waits for the final (non-degraded) result, and cancels the
    /// PhotoKit request when the calling task is cancelled (card thrown, cell scrolled away),
    /// so no decode or iCloud download keeps running for an image nobody will show.
    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit,
        resizeMode: PHImageRequestOptionsResizeMode = .fast
    ) async -> UIImage? {
        let options = PHImageRequestOptions()
        // One callback with the final image — no throwaway degraded decode first.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = resizeMode
        options.isNetworkAccessAllowed = true

        let request = ThumbnailRequest(manager: imageManager)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let id = imageManager.requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: contentMode,
                    options: options
                ) { image, info in
                    let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let failed = isCancelled || info?[PHImageErrorKey] != nil
                    // A degraded frame is only a stand-in; the final one follows.
                    if isDegraded, image != nil, !failed { return }
                    request.finish(failed ? nil : image)
                }
                request.track(id)
            }
        } onCancel: {
            request.cancel()
        }
    }

    // Convenience for grids (fills the cell nicely)
    func requestGridThumbnail(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await requestThumbnail(for: asset, targetSize: targetSize, contentMode: .aspectFill)
    }

    // MARK: Size (for "Space to be freed")

    func estimatedFileSizeBytes(for asset: PHAsset) -> Int64 {
        // MVP: Uses KVC "fileSize" on PHAssetResource (not public API).
        // If you want a fully-supported approach, you must stream data via PHAssetResourceManager (more expensive).
        let resources = PHAssetResource.assetResources(for: asset)
        let sum = resources.reduce(into: Int64(0)) { acc, res in
            if let n = res.value(forKey: "fileSize") as? CLong {
                acc += Int64(n)
            } else if let n = res.value(forKey: "fileSize") as? Int64 {
                acc += n
            }
        }
        return sum
    }

    // MARK: Batch Deletion

    /// Deletes all queued assets in ONE transaction so the system confirmation popup appears only once.
    /// `countsAsCleanup: false` for deletions that aren't cleaning (into the vault) or that
    /// credit their own saving (compressed originals) — Home's progress ring leaves them out.
    func delete(assets: [PHAsset], knownBytes: Int64? = nil, countsAsCleanup: Bool = true) async throws {
        guard !assets.isEmpty else { return }
        // Reuse the scanner's resource total when available. Deleted assets no longer report it.
        let bytes = knownBytes ?? assets.reduce(Int64(0)) { $0 + VideoLibrary.fileSize(of: $1) }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }, completionHandler: { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                if success {
                    continuation.resume(returning: ())
                } else {
                    let err = NSError(domain: "PhotoCleaner", code: 1, userInfo: [NSLocalizedDescriptionKey: "Delete failed"]) 
                    continuation.resume(throwing: err)
                }
            })
        }
        // It went to «Недавно удалённые» — the space only comes back once that's emptied.
        RecentlyDeletedLedger.record(bytes: bytes)
        guard countsAsCleanup else { return }
        CleanupProgress.record(bytes, files: assets.count)
        // Before onboarding is over the only thing to clean is the try-out's cards.
        let isTour = !UserDefaults.standard.bool(forKey: OnboardingView.completedKey)
        AppAnalytics.shared.track("cleanup_done", ["count": assets.count, "tour": isTour ? 1 : 0])
    }
  
    // MARK: Preview helpers (not used by PhotoKit flow)
    func fetchRemotePreviewImage(from url: URL) async -> UIImage? {
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            return UIImage(data: data)
        } catch {
            return nil
        }
    }

    /// Utility: targetSize (px) for a 3-column square grid cell.
    func gridTargetSizePx(containerWidthPoints: CGFloat, horizontalPaddingPoints: CGFloat = 16, spacingPoints: CGFloat = 10) -> CGSize {
        let columns: CGFloat = 3
        let totalSpacing = spacingPoints * (columns - 1)
        let available = max(0, containerWidthPoints - (horizontalPaddingPoints * 2) - totalSpacing)
        let cellPoints = floor(available / columns)
        let px = cellPoints * UIScreen.main.scale
        return CGSize(width: px, height: px)
    }
}

// MARK: - Thumbnail request

/// Ties one PhotoKit image request to one continuation: resumes it exactly once,
/// and cancels the request if the task is cancelled first.
nonisolated private final class ThumbnailRequest: @unchecked Sendable {
    private let lock = NSLock()
    private let manager: PHImageManager
    private var continuation: CheckedContinuation<UIImage?, Never>?
    private var requestID: PHImageRequestID?
    private var isCancelled = false

    init(manager: PHImageManager) {
        self.manager = manager
    }

    /// Returns false (and resumes with nil) if the task was already cancelled.
    func begin(_ continuation: CheckedContinuation<UIImage?, Never>) -> Bool {
        lock.lock()
        if isCancelled {
            lock.unlock()
            continuation.resume(returning: nil)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func track(_ id: PHImageRequestID) {
        lock.lock()
        if isCancelled {
            lock.unlock()
            manager.cancelImageRequest(id)
            return
        }
        requestID = id
        lock.unlock()
    }

    func finish(_ image: UIImage?) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: image)
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let id = requestID
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        if let id { manager.cancelImageRequest(id) }
        continuation?.resume(returning: nil)
    }
}
