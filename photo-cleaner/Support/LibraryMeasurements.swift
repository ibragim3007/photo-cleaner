import Photos
import os

/// Share both in-flight work and completed results for the current library.
/// A reminder needs only the digest, never the saved similar/junk scans.
@MainActor
final class LibraryMeasurements: NSObject, PHPhotoLibraryChangeObserver {
    static let shared = LibraryMeasurements()

    private var access: PHAuthorizationStatus?
    private var digestTask: Task<LibraryDigest, Never>?
    private var detailsTask: Task<HomeLibraryNumbers, Never>?
    private var detailsRevision = 0
    private var estimateTask: Task<LibraryCleanupEstimate, Never>?

    // Some scans finish writing on background queues. Mark their results stale
    // synchronously, without starting any reads until a screen needs them.
    private nonisolated static let revision = OSAllocatedUnfairLock(initialState: 0)

    nonisolated static func savedAnalysisChanged() {
        revision.withLock { $0 &+= 1 }
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in invalidate() }
    }

    private func invalidate() {
        digestTask?.cancel()
        detailsTask?.cancel()
        estimateTask?.cancel()
        digestTask = nil
        detailsTask = nil
        estimateTask = nil
    }

    private func hasAccess() -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let granted = status == .authorized || status == .limited
        if access != status {
            invalidate()
            if access == .authorized || access == .limited {
                PHPhotoLibrary.shared().unregisterChangeObserver(self)
            }
            access = status
            if granted { PHPhotoLibrary.shared().register(self) }
        }
        return granted
    }

    func digest() async -> LibraryDigest {
        while !Task.isCancelled && hasAccess() {
            let task = digestTask ?? Task.detached(priority: .utility) { LibraryDigest.make() }
            digestTask = task
            let result = await task.value
            guard hasAccess(), task == digestTask else { continue }
            // A photo can age out of a rolling window without a PhotoKit change.
            guard result.isCurrent(at: .now) else {
                digestTask = nil
                continue
            }
            return result.excluding(keptVideos: KeptMediaStore.videos.ids, sortedPhotos: SwipeUpNext.handled)
        }
        return LibraryDigest()
    }

    /// «Можно освободить» on Home: the onboarding report's estimate, kept until the library changes.
    func cleanupEstimate() async -> LibraryCleanupEstimate {
        while !Task.isCancelled && hasAccess() {
            let task = estimateTask ?? Task.detached(priority: .utility) { LibraryCleanupEstimate.measure() }
            estimateTask = task
            let result = await task.value
            guard hasAccess(), task == estimateTask else { continue }
            return result
        }
        return LibraryCleanupEstimate()
    }

    func numbers() async -> HomeLibraryNumbers {
        while !Task.isCancelled && hasAccess() {
            let current = Self.revision.withLock { $0 }
            if detailsRevision != current {
                detailsTask?.cancel()
                detailsTask = nil
                detailsRevision = current
            }
            let task = detailsTask ?? Task.detached(priority: .utility) { HomeLibraryNumbers.measureDetails() }
            detailsTask = task
            var result = await task.value
            result.digest = await digest()
            guard hasAccess(), task == detailsTask, current == Self.revision.withLock({ $0 }) else { continue }
            return result
        }
        return HomeLibraryNumbers()
    }
}
