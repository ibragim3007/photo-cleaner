import Foundation
import Photos
import SwiftUI
import UIKit
import Combine

@MainActor
final class PhotoViewModel: ObservableObject {
    @Published private(set) var authorization: PhotoAuthorizationState = .notDetermined

    /// Photos still to review; the first one is the top card.
    @Published private(set) var assets: [PHAsset] = []

    @Published private(set) var deletionQueue: [PHAsset] = []
    @Published private(set) var deletionQueueBytes: Int64 = 0

    @Published var isCleaning: Bool = false
    @Published var deletionError: String?

    private let manager: PhotoManager

    private static let pageSize = 50
    private static let prefetchThreshold = 10
    @Published private var feed: RandomPhotoFeed?

    init(manager: PhotoManager = .shared) {
        self.manager = manager
        self.authorization = manager.currentAuthorization()
    }

    var spaceToBeFreedFormatted: String {
        ByteCountFormatter.string(fromByteCount: deletionQueueBytes, countStyle: .file)
    }

    var isFeedLoaded: Bool { feed != nil }
    var currentAsset: PHAsset? { assets.first }
    var hasNextAsset: Bool { assets.count > 1 }

    func onAppear() async {
        authorization = manager.currentAuthorization()
        if authorization == .notDetermined {
            authorization = await manager.requestAuthorization()
        }
        loadIfNeeded()
    }

    func loadIfNeeded() {
        guard feed == nil else { return }
        restartFeed()
    }

    /// Starts over with a fresh snapshot of the library in a new random order.
    func restartFeed() {
        guard authorization == .authorized || authorization == .limited else { return }
        assets.removeAll()
        feed = manager.makeRandomPhotoFeed()
        loadMoreIfNeeded()
    }

    /// Tops the stack up before it runs out, so the feed only ends with the library itself.
    private func loadMoreIfNeeded() {
        guard let feed else { return }
        let queuedIDs = Set(deletionQueue.map { $0.localIdentifier })

        while assets.count <= Self.prefetchThreshold, !feed.isExhausted {
            let page = feed.nextPage(size: Self.pageSize)
            assets.append(contentsOf: page.filter { !queuedIDs.contains($0.localIdentifier) })
        }
    }

    func thumbnail(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await manager.requestThumbnail(for: asset, targetSize: targetSize)
    }

    func thumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit
    ) async -> UIImage? {
        await manager.requestThumbnail(for: asset, targetSize: targetSize, contentMode: contentMode)
    }

    func swipeLeftDelete(_ asset: PHAsset) {
        guard isCurrent(asset) else { return }
        if !deletionQueue.contains(where: { $0.localIdentifier == asset.localIdentifier }) {
            deletionQueue.append(asset)
            deletionQueueBytes += manager.estimatedFileSizeBytes(for: asset)
        }
        advance()
    }

    func swipeRightKeep(_ asset: PHAsset) {
        guard isCurrent(asset) else { return }
        advance()
    }

    /// A late or repeated swipe must not affect the card that came after it.
    private func isCurrent(_ asset: PHAsset) -> Bool {
        currentAsset?.localIdentifier == asset.localIdentifier
    }

    private func advance() {
        assets.removeFirst()
        loadMoreIfNeeded()
    }

    func cleanTrash() async {
        guard !deletionQueue.isEmpty, !isCleaning else { return }
        isCleaning = true
        defer { isCleaning = false }

        do {
            // IMPORTANT: batch delete => one system confirmation.
            // Deleted photos have already left the feed, so it just continues from the same place.
            try await manager.delete(assets: deletionQueue)
            deletionQueue.removeAll()
            deletionQueueBytes = 0
        } catch let error as PHPhotosError where error.code == .userCancelled {
            // The user tapped "Don't Allow" in the system dialog: keep the queue as is.
        } catch {
            deletionError = error.localizedDescription
        }
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func unqueueFromDeletion(_ asset: PHAsset) {
        guard let idx = deletionQueue.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) else { return }
        deletionQueue.remove(at: idx)
        // MVP: recalc for this asset on removal (good enough for now)
        deletionQueueBytes = max(0, deletionQueueBytes - manager.estimatedFileSizeBytes(for: asset))
    }
}
