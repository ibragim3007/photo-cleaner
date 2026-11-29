import Foundation
import Photos
import SwiftUI
import UIKit
import Combine

@MainActor
final class PhotoViewModel: ObservableObject {
    @Published private(set) var authorization: PhotoAuthorizationState = .notDetermined

    @Published private(set) var assets: [PHAsset] = []
    @Published private(set) var currentIndex: Int = 0

    @Published private(set) var deletionQueue: [PHAsset] = []
    @Published private(set) var deletionQueueBytes: Int64 = 0

    @Published var isCleaning: Bool = false
    @Published private(set) var isLoading: Bool = false

    /// Swipe history for undo.
    @Published private(set) var history: [SwipeRecord] = []

    struct SwipeRecord {
        let asset: PHAsset
        let direction: SwipeDirection
        /// False when a left swipe hit an asset that was already queued.
        let didQueue: Bool
    }

    private let manager: PhotoManager

    init(manager: PhotoManager = .shared) {
        self.manager = manager
        self.authorization = manager.currentAuthorization()
    }

    var spaceToBeFreedFormatted: String {
        DS.Format.bytes(deletionQueueBytes)
    }

    var hasMoreCards: Bool {
        currentIndex < assets.count
    }

    /// Assets that are still waiting to be swiped (top card first).
    var remainingAssets: ArraySlice<PHAsset> {
        assets[min(currentIndex, assets.count)...]
    }

    var canUndo: Bool { !history.isEmpty }

    func onAppear() async {
        authorization = manager.currentAuthorization()
        if authorization == .notDetermined {
            authorization = await manager.requestAuthorization()
        }
        await loadIfNeeded()
    }

    func loadIfNeeded() async {
        guard authorization == .authorized || authorization == .limited else { return }
        guard assets.isEmpty, !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        // was: screenshots only
        // assets = manager.fetchScreenshots(limit: 300)

        // now: random photos from the whole library
        assets = manager.fetchRandomPhotos(limit: 300)
        currentIndex = 0
        history.removeAll()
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

    /// Everything a swipe card shows: image, date and a short meta line.
    func cardContent(for asset: PHAsset, targetSize: CGSize) async -> SwipeCardContent? {
        guard let image = await manager.requestThumbnail(for: asset, targetSize: targetSize) else { return nil }

        var meta: [String] = []
        if asset.mediaSubtypes.contains(.photoScreenshot) {
            meta.append("Скриншот")
        } else if asset.mediaSubtypes.contains(.photoLive) {
            meta.append("Live Photo")
        }
        let bytes = manager.estimatedFileSizeBytes(for: asset)
        if bytes > 0 {
            meta.append(DS.Format.bytes(bytes))
        }

        return SwipeCardContent(
            image: image,
            title: asset.creationDate.map(DS.Format.date),
            subtitle: meta.isEmpty ? nil : meta.joined(separator: " · "),
            isFavorite: asset.isFavorite
        )
    }

    func swipeLeftDelete(_ asset: PHAsset) {
        let alreadyQueued = deletionQueue.contains(where: { $0.localIdentifier == asset.localIdentifier })
        if !alreadyQueued {
            deletionQueue.append(asset)
            deletionQueueBytes += manager.estimatedFileSizeBytes(for: asset)
        }
        history.append(SwipeRecord(asset: asset, direction: .left, didQueue: !alreadyQueued))
        advance()
    }

    func swipeRightKeep(_ asset: PHAsset) {
        history.append(SwipeRecord(asset: asset, direction: .right, didQueue: false))
        advance()
    }

    /// Reverts the last swipe. Returns its direction so the card can fly back from that side.
    func undo() -> SwipeDirection? {
        guard let last = history.popLast() else { return nil }
        if last.didQueue {
            unqueueFromDeletion(last.asset)
        }
        currentIndex = max(0, currentIndex - 1)
        return last.direction
    }

    private func advance() {
        currentIndex = min(currentIndex + 1, assets.count)
    }

    func cleanTrash() async {
        guard !deletionQueue.isEmpty, !isCleaning else { return }
        isCleaning = true
        defer { isCleaning = false }

        do {
            // IMPORTANT: batch delete => one system confirmation.
            try await manager.delete(assets: deletionQueue)
            deletionQueue.removeAll()
            deletionQueueBytes = 0

            // Simple refresh so deleted items don't reappear in the feed.
            assets.removeAll()
            currentIndex = 0
            history.removeAll()
            await loadIfNeeded()
        } catch {
            // MVP: keep it silent-ish; you can surface an alert later.
            // print("Delete failed:", error)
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
