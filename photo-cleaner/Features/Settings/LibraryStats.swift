import Observation
import os
import Photos
import SwiftUI

/// What the photo library is made of: how much each kind of media weighs,
/// plus the heaviest single items.
nonisolated struct MediaBreakdown: Equatable, @unchecked Sendable {
    enum Kind: CaseIterable, Hashable, Sendable {
        case videos, photos, live, screenshots
    }

    struct Bucket: Equatable, Sendable {
        var count = 0
        var bytes: Int64 = 0
    }

    struct Item: Identifiable, Equatable {
        let asset: PHAsset
        let bytes: Int64

        var id: String { asset.localIdentifier }
        var isVideo: Bool { asset.mediaType == .video }
    }

    var buckets: [Kind: Bucket] = [:]
    var heaviest: [Item] = []

    var totalBytes: Int64 { buckets.values.reduce(0) { $0 + $1.bytes } }
    var totalCount: Int { buckets.values.reduce(0) { $0 + $1.count } }

    func bucket(_ kind: Kind) -> Bucket { buckets[kind] ?? Bucket() }

    /// Kinds that have anything in them, heaviest first.
    var kinds: [Kind] {
        Kind.allCases
            .filter { bucket($0).count > 0 }
            .sorted { bucket($0).bytes > bucket($1).bytes }
    }
}

/// Reads the library breakdown once per session and keeps it; later visits show
/// the last result straight away and refresh it quietly in the background.
@MainActor
@Observable
final class LibraryStats {
    static let shared = LibraryStats()

    enum State: Equatable {
        case idle
        case noAccess
        /// First scan, 0…1.
        case scanning(Double)
        case ready(MediaBreakdown)
    }

    private(set) var state: State = .idle

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var scannedAt: Date?

    /// How many of the heaviest items to keep.
    private static let heaviestCount = 12

    var breakdown: MediaBreakdown? {
        if case .ready(let breakdown) = state { breakdown } else { nil }
    }

    func refresh() {
        let access = PhotoAuthorizationState.from(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        guard access.isGranted else {
            task?.cancel()
            state = .noAccess
            return
        }
        guard task == nil else { return }
        if let scannedAt, Date.now.timeIntervalSince(scannedAt) < 30, breakdown != nil { return }

        if breakdown == nil { state = .scanning(0) }
        task = Task { [weak self] in
            let result = await Self.scan(keeping: Self.heaviestCount) { progress in
                Task { @MainActor in LibraryStats.shared.report(progress) }
            }
            guard let self else { return }
            self.task = nil
            guard !Task.isCancelled else { return }
            self.scannedAt = .now
            self.state = .ready(result)
        }
    }

    /// Asks for library access when it hasn't been asked yet; otherwise opens Settings.
    func requestAccess() {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined else {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            return
        }
        Task {
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            refresh()
        }
    }

    private func report(_ progress: Double) {
        guard case .scanning = state else { return }
        state = .scanning(progress)
    }

    func reset() {
        task?.cancel()
        task = nil
        scannedAt = nil
        state = .idle
    }

    // MARK: Scan

    /// Reads every asset's resource sizes, split across cores — on big libraries
    /// it's the slow part.
    private nonisolated static func scan(keeping heaviestCount: Int, progress: @escaping @Sendable (Double) -> Void) async -> MediaBreakdown {
        await Task.detached(priority: .userInitiated) {
            let result = PHAsset.fetchAssets(with: PHFetchOptions())
            let total = result.count
            guard total > 0 else { return MediaBreakdown() }

            struct Partial {
                var buckets: [MediaBreakdown.Kind: MediaBreakdown.Bucket] = [:]
                var sizes: [(index: Int, bytes: Int64)] = []
            }

            let chunks = max(1, min(8, ProcessInfo.processInfo.activeProcessorCount))
            let chunkSize = (total + chunks - 1) / chunks
            let partials = OSAllocatedUnfairLock(initialState: [Partial]())
            let done = OSAllocatedUnfairLock(initialState: 0)

            DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
                let range = (chunk * chunkSize)..<min(total, (chunk + 1) * chunkSize)
                guard !range.isEmpty else { return }
                var partial = Partial()
                partial.sizes.reserveCapacity(range.count)

                for index in range {
                    let asset = result.object(at: index)
                    guard let kind = kind(of: asset) else { continue }
                    let bytes = VideoLibrary.fileSize(of: asset)
                    partial.buckets[kind, default: .init()].count += 1
                    partial.buckets[kind, default: .init()].bytes += bytes
                    partial.sizes.append((index, bytes))

                    if index % 200 == 199 {
                        let finished = done.withLock { $0 += 200; return $0 }
                        progress(min(1, Double(finished) / Double(total)))
                    }
                }
                let finished = partial
                partials.withLock { $0.append(finished) }
            }

            var breakdown = MediaBreakdown()
            var sizes: [(index: Int, bytes: Int64)] = []
            for partial in partials.withLock({ $0 }) {
                for (kind, bucket) in partial.buckets {
                    breakdown.buckets[kind, default: .init()].count += bucket.count
                    breakdown.buckets[kind, default: .init()].bytes += bucket.bytes
                }
                sizes += partial.sizes
            }
            breakdown.heaviest = sizes
                .sorted { $0.bytes > $1.bytes }
                .prefix(heaviestCount)
                .map { MediaBreakdown.Item(asset: result.object(at: $0.index), bytes: $0.bytes) }
            progress(1)
            return breakdown
        }.value
    }

    private nonisolated static func kind(of asset: PHAsset) -> MediaBreakdown.Kind? {
        switch asset.mediaType {
        case .video:
            return .videos
        case .image:
            if asset.mediaSubtypes.contains(.photoScreenshot) { return .screenshots }
            if asset.mediaSubtypes.contains(.photoLive) { return .live }
            return .photos
        default:
            return nil
        }
    }
}

// MARK: - Presentation

@MainActor
extension MediaBreakdown.Kind {
    var title: String {
        switch self {
        case .videos: "Видео"
        case .photos: "Фото"
        case .live: "Live Photos"
        case .screenshots: "Скриншоты"
        }
    }

    func countText(_ count: Int) -> String {
        let number = count.formatted(.number.locale(DS.Format.locale))
        return switch self {
        case .videos: "\(number) \(DS.Format.plural(count, "видео", "видео", "видео"))"
        case .photos, .live: "\(number) \(DS.Format.plural(count, "снимок", "снимка", "снимков"))"
        case .screenshots: "\(number) \(DS.Format.plural(count, "скриншот", "скриншота", "скриншотов"))"
        }
    }

    var swatch: DS.Swatch {
        switch self {
        case .videos: .sunset
        case .photos: .ocean
        case .live: .lagoon
        case .screenshots: .amber
        }
    }
}
