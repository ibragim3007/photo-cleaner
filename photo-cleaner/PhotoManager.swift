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
}

final class PhotoManager {
    static let shared = PhotoManager()

    // Preview mocks (internet URLs)
    static let previewMockImageURLs: [URL] = [
        URL(string: "https://i.postimg.cc/QxqdyP0n/Chat-GPT-Image-17-2025-10-52-28.png")!,
        URL(string: "https://i.postimg.cc/sDDbQjnS/IMG-4148-2.jpg")!,
        URL(string: "https://i.postimg.cc/MTCsW9Mm/Chat-GPT-Image-10-2025-14-53-31.png")!,
        URL(string: "https://i.postimg.cc/8kLM0GJJ/Chat-GPT-Image-10-2025-19-27-37.png")!
    ]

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

    func fetchScreenshots(limit: Int = 250) -> [PHAsset] {
        let options = PHFetchOptions()

        // Filter: only screenshots
        let screenshotBit = PHAssetMediaSubtype.photoScreenshot.rawValue
        options.predicate = NSPredicate(format: "(mediaSubtype & %d) != 0", screenshotBit)

        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = limit

        let result = PHAsset.fetchAssets(with: .image, options: options)

        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        return assets
    }

    // MARK: Fetching (Random Photos)

    /// Endless-style feed over the whole library: random order, no repeats.
    func makeRandomPhotoFeed() -> RandomPhotoFeed {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        // No sort needed for randomness.
        return RandomPhotoFeed(result: PHAsset.fetchAssets(with: options))
    }

    // MARK: Thumbnails

    /// Returns nil if the image could not be loaded or the calling task was cancelled.
    /// iCloud originals can take a while, so there is no short timeout here.
    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit // <-- was .aspectFill
    ) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        let request = ImageRequest(imageManager: imageManager)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }

                let requestID = imageManager.requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: contentMode,
                    options: options
                ) { image, info in
                    let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    let hasError = info?[PHImageErrorKey] != nil

                    if isDegraded && !hasError {
                        // The final image is still on its way.
                        request.storeDegraded(image)
                    } else {
                        request.finish(with: image)
                    }
                }
                request.setRequestID(requestID)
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
    func delete(assets: [PHAsset]) async throws {
        // Skip photos that were already removed elsewhere (e.g. in the Photos app).
        let existing = PHAsset.fetchAssets(
            withLocalIdentifiers: assets.map { $0.localIdentifier },
            options: nil
        )
        guard existing.count > 0 else { return }

        // PhotoKit runs both closures on a background queue, so they must not be MainActor-isolated.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({ @Sendable in
                PHAssetChangeRequest.deleteAssets(existing)
            }, completionHandler: { @Sendable success, error in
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

// MARK: - Random feed

/// Walks a snapshot of the library in random order, one page at a time.
final class RandomPhotoFeed {
    private let result: PHFetchResult<PHAsset>
    private var remainingIndices: [Int]

    init(result: PHFetchResult<PHAsset>) {
        self.result = result
        self.remainingIndices = Array(0..<result.count).shuffled()
    }

    var isExhausted: Bool { remainingIndices.isEmpty }

    func nextPage(size: Int) -> [PHAsset] {
        let page = remainingIndices.suffix(size)
        remainingIndices.removeLast(page.count)
        guard !page.isEmpty else { return [] }
        return result.objects(at: IndexSet(page)).shuffled()
    }
}

// MARK: - Image request

/// Bridges one PhotoKit image request to a continuation and resumes it exactly once,
/// whichever comes first: the final image, an error or task cancellation.
private nonisolated final class ImageRequest: @unchecked Sendable {
    private let imageManager: PHImageManager
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UIImage?, Never>?
    private var requestID: PHImageRequestID?
    private var degradedImage: UIImage?
    private var isCancelled = false

    init(imageManager: PHImageManager) {
        self.imageManager = imageManager
    }

    /// Returns false (and resumes with nil) if the task was cancelled before the request started.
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

    func setRequestID(_ id: PHImageRequestID) {
        lock.lock()
        requestID = id
        let shouldCancel = isCancelled
        lock.unlock()
        if shouldCancel {
            imageManager.cancelImageRequest(id)
        }
    }

    func storeDegraded(_ image: UIImage?) {
        lock.lock()
        degradedImage = image
        lock.unlock()
    }

    func finish(with image: UIImage?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        let finalImage = image ?? degradedImage
        lock.unlock()
        pending?.resume(returning: finalImage)
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let pending = continuation
        continuation = nil
        let id = requestID
        lock.unlock()

        if let id {
            imageManager.cancelImageRequest(id)
        }
        pending?.resume(returning: nil)
    }
}
