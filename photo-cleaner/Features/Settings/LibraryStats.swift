import Observation
import os
import Photos
import SwiftUI

/// What the photo library is made of: how much each kind of media weighs,
/// plus the heaviest single items.
nonisolated struct MediaBreakdown: Equatable, @unchecked Sendable {
    enum Kind: String, CaseIterable, Hashable, Sendable, Codable {
        case videos, photos, live, screenshots
    }

    struct Bucket: Equatable, Sendable, Codable {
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
    /// By the year each item was taken.
    var years: [Int: Bucket] = [:]
    /// Running time of all videos together.
    var videoSeconds: Double = 0
    var favorites = 0
    var oldest: Date?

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

/// The library breakdown, kept on disk between launches: every visit shows the last
/// result straight away and rescans quietly only when the library has changed.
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
    /// Tells a finished run apart from the one `reset()` replaced.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var checkedAt: Date?
    /// Where the library stood when the shown breakdown was measured.
    @ObservationIgnored private var token: PHPersistentChangeToken?

    /// How many of the heaviest items to keep.
    private static let heaviestCount = 12
    private nonisolated static let stampName = "breakdown"

    var breakdown: MediaBreakdown? {
        if case .ready(let breakdown) = state { breakdown } else { nil }
    }

    func refresh() {
        let access = PhotoAuthorizationState.from(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        guard access.isGranted else {
            task?.cancel()
            task = nil
            state = .noAccess
            return
        }
        guard task == nil else { return }
        if let checkedAt, Date.now.timeIntervalSince(checkedAt) < 30, breakdown != nil { return }

        let run = generation
        task = Task { [weak self] in
            await self?.update()
            guard let self, self.generation == run else { return }
            self.task = nil
        }
    }

    private func update() async {
        // First visit this launch: the last result from disk, straight away.
        if breakdown == nil {
            let saved = await Task.detached(priority: .userInitiated) { () -> (MediaBreakdown, PHPersistentChangeToken?)? in
                guard let breakdown = BreakdownSnapshot.restore() else { return nil }
                return (breakdown, LibraryStamp.saved(Self.stampName))
            }.value
            guard !Task.isCancelled else { return }
            if let (breakdown, token) = saved {
                state = .ready(breakdown)
                self.token = token
            }
        }

        // Nobody touched the library since: what's on screen is still true.
        if breakdown != nil, let token {
            let unchanged = await Task.detached(priority: .utility) { LibraryStamp.isUnchanged(since: token) }.value
            guard !Task.isCancelled else { return }
            if unchanged {
                checkedAt = .now
                return
            }
        }

        if breakdown == nil { state = .scanning(0) }
        // A quiet refresh: waits for a compression or a scan, and steps aside for one started meanwhile.
        let scanned = await HeavyWork.shared.perform(.refresh, for: self, title: "подсчёта медиатеки") {
            await Self.scan(keeping: Self.heaviestCount) { progress in
                Task { @MainActor in LibraryStats.shared.report(progress) }
            }
        }
        guard let (result, token) = scanned, !Task.isCancelled else { return }
        checkedAt = .now
        self.token = token
        state = .ready(result)
        Task.detached(priority: .utility) {
            BreakdownSnapshot(result).save()
            LibraryStamp.save(token, as: Self.stampName)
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

    /// «Удалить аккаунт»: forgets the breakdown, on disk too.
    func reset() {
        task?.cancel()
        task = nil
        generation += 1
        checkedAt = nil
        token = nil
        state = .idle
        BreakdownSnapshot.remove()
        LibraryStamp.remove(Self.stampName)
    }

    // MARK: Scan

    /// Reads every asset's resource sizes, split across cores — on big libraries
    /// it's the slow part, so sizes come from `AssetIndex` for anything already seen.
    /// Also returns where the library stood when the scan started; `nil` once cancelled.
    private nonisolated static func scan(
        keeping heaviestCount: Int,
        progress: @escaping @Sendable (Double) -> Void
    ) async -> (MediaBreakdown, PHPersistentChangeToken)? {
        // Worker threads can't see the task's cancellation: they check this instead.
        let stop = OSAllocatedUnfairLock(initialState: false)
        let task = Task.detached(priority: .userInitiated) { () -> (MediaBreakdown, PHPersistentChangeToken)? in
            let token = LibraryStamp.now
            let result = PHAsset.fetchAssets(with: PHFetchOptions())
            let total = result.count
            guard total > 0 else { return (MediaBreakdown(), token) }

            struct Partial {
                var buckets: [MediaBreakdown.Kind: MediaBreakdown.Bucket] = [:]
                var years: [Int: MediaBreakdown.Bucket] = [:]
                var sizes: [(index: Int, bytes: Int64)] = []
                var ids: [String] = []
                var videoSeconds: Double = 0
                var favorites = 0
                var oldest: Date?
            }
            let calendar = Calendar.current

            let chunks = max(1, min(total, 8, ProcessInfo.processInfo.activeProcessorCount))
            let partials = OSAllocatedUnfairLock(initialState: [Partial]())
            let done = OSAllocatedUnfairLock(initialState: 0)

            DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
                // Adjacent chunks share a boundary even when the library doesn't divide evenly.
                let range = (total * chunk / chunks)..<(total * (chunk + 1) / chunks)
                var partial = Partial()
                partial.sizes.reserveCapacity(range.count)

                for index in range {
                    if index % 200 == 0, stop.withLock({ $0 }) { break }
                    let asset = result.object(at: index)
                    guard let kind = kind(of: asset) else { continue }
                    let bytes = AssetIndex.shared.bytes(of: asset)
                    partial.ids.append(asset.localIdentifier)
                    partial.buckets[kind, default: .init()].count += 1
                    partial.buckets[kind, default: .init()].bytes += bytes
                    partial.sizes.append((index, bytes))
                    if kind == .videos { partial.videoSeconds += asset.duration }
                    if asset.isFavorite { partial.favorites += 1 }
                    if let date = asset.creationDate {
                        let year = calendar.component(.year, from: date)
                        partial.years[year, default: .init()].count += 1
                        partial.years[year, default: .init()].bytes += bytes
                        if partial.oldest.map({ date < $0 }) ?? true { partial.oldest = date }
                    }

                    if index % 200 == 199 {
                        let finished = done.withLock { $0 += 200; return $0 }
                        progress(min(1, Double(finished) / Double(total)))
                    }
                }
                let finished = partial
                partials.withLock { $0.append(finished) }
            }

            // Stopped half way: a partial count must not prune the index below.
            guard !stop.withLock({ $0 }) else { return nil }

            var breakdown = MediaBreakdown()
            var sizes: [(index: Int, bytes: Int64)] = []
            var ids = Set<String>(minimumCapacity: total)
            for partial in partials.withLock({ $0 }) {
                ids.formUnion(partial.ids)
                for (kind, bucket) in partial.buckets {
                    breakdown.buckets[kind, default: .init()].count += bucket.count
                    breakdown.buckets[kind, default: .init()].bytes += bucket.bytes
                }
                for (year, bucket) in partial.years {
                    breakdown.years[year, default: .init()].count += bucket.count
                    breakdown.years[year, default: .init()].bytes += bucket.bytes
                }
                breakdown.videoSeconds += partial.videoSeconds
                breakdown.favorites += partial.favorites
                if let date = partial.oldest, breakdown.oldest.map({ date < $0 }) ?? true { breakdown.oldest = date }
                sizes += partial.sizes
            }
            breakdown.heaviest = sizes
                .sorted { $0.bytes > $1.bytes }
                .prefix(heaviestCount)
                .map { MediaBreakdown.Item(asset: result.object(at: $0.index), bytes: $0.bytes) }
            // This scan saw the whole library: whatever it didn't see is gone.
            AssetIndex.shared.prune(keeping: ids)
            AssetIndex.shared.save()
            progress(1)
            return (breakdown, token)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            stop.withLock { $0 = true }
        }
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

// MARK: - Snapshot

/// The last breakdown on disk, so settings open with numbers after a relaunch.
/// The heaviest items are kept as identifiers and fetched again on restore.
nonisolated struct BreakdownSnapshot: Codable {
    struct Heavy: Codable {
        let id: String
        let bytes: Int64
    }

    static let version = 1

    var version = BreakdownSnapshot.version
    var buckets: [MediaBreakdown.Kind: MediaBreakdown.Bucket]
    var years: [Int: MediaBreakdown.Bucket]
    var heaviest: [Heavy]
    var videoSeconds: Double
    var favorites: Int
    var oldest: Date?

    init(_ breakdown: MediaBreakdown) {
        buckets = breakdown.buckets
        years = breakdown.years
        heaviest = breakdown.heaviest.map { Heavy(id: $0.id, bytes: $0.bytes) }
        videoSeconds = breakdown.videoSeconds
        favorites = breakdown.favorites
        oldest = breakdown.oldest
    }

    private static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "library-breakdown.json")
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }

    static func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// The saved breakdown; heaviest items deleted since are dropped.
    static func restore() -> MediaBreakdown? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(BreakdownSnapshot.self, from: data),
              snapshot.version == version
        else { return nil }

        var assets: [String: PHAsset] = [:]
        if !snapshot.heaviest.isEmpty {
            PHAsset.fetchAssets(withLocalIdentifiers: snapshot.heaviest.map(\.id), options: nil)
                .enumerateObjects { asset, _, _ in assets[asset.localIdentifier] = asset }
        }
        var breakdown = MediaBreakdown()
        breakdown.buckets = snapshot.buckets
        breakdown.years = snapshot.years
        breakdown.heaviest = snapshot.heaviest.compactMap { heavy in
            assets[heavy.id].map { MediaBreakdown.Item(asset: $0, bytes: heavy.bytes) }
        }
        breakdown.videoSeconds = snapshot.videoSeconds
        breakdown.favorites = snapshot.favorites
        breakdown.oldest = snapshot.oldest
        return breakdown
    }
}

// MARK: - Presentation

@MainActor
extension MediaBreakdown {
    /// Share of the whole library: «18%», «<1%», «>99%».
    func shareText(_ bytes: Int64) -> String {
        let total = totalBytes
        guard total > 0 else { return "0%" }
        let value = Double(bytes) / Double(total) * 100
        if value < 1 && bytes > 0 { return "<1%" }
        if value > 99 && bytes < total { return ">99%" }
        return "\(Int(value.rounded()))%"
    }
}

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
