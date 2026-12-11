import Photos
import os

/// Finds duplicate and similar photos in the library.
///
/// Four signals, cheapest first:
/// - **A. Exact copies** — same pixel size and same file size of the main image.
/// - **B. Difference hash** — 64-bit dHash, matched library-wide; catches re-saved,
///   re-compressed and resized copies taken on any day.
/// - **C. Vision feature print** — semantic similarity between photos taken close
///   together in time (series, retakes, near-identical shots).
/// - **D. Bursts** — frames sharing a `burstIdentifier` always form one group.
///
/// A and B only *propose* duplicates; every proposal is confirmed pixel by pixel,
/// so two screenshots that differ by a QR code or a number stay apart.
/// Duplicates are safe to clean in bulk, similar groups get a closer look.
nonisolated enum SimilarScanner {
    // MARK: Tuning

    /// Photos further apart than this are never "similar" (duplicates have no limit).
    static let timeWindow: TimeInterval = 90
    /// Feature-print distance for two shots of the same moment.
    static let similarDistance: Float = 0.65
    /// Feature-print distance below which neighbours are checked as duplicates.
    static let duplicateDistance: Float = 0.2
    /// dHash bits that may differ for a duplicate candidate (4 × 16-bit index ⇒ ≤ 3 is exact).
    static let hashDistance = 3
    /// dHash bits two shots of one series may differ by when there's no feature print.
    static let fallbackHashDistance = 10
    /// Aspect ratios further apart than this can't be the same picture.
    static let aspectTolerance = 0.015
    /// Buckets bigger than this are flat images (black frames…) — pairing them all costs too much.
    static let maxBucket = 400
    static let maxGroupSize = 40
    /// Neighbours in time checked for each photo.
    static let neighbourLimit = 12

    // MARK: Scan

    /// Looks closely at photos taken since `start` (`nil` — the whole library) and matches them
    /// against everything an earlier scan already fingerprinted. Groups without a single photo
    /// from the period are left out.
    static func scan(since start: Date?, progress report: @escaping @Sendable (SimilarScanProgress) -> Void) -> SimilarScanResult {
        let empty = SimilarScanResult(duplicates: [], similar: [])
        let began = Date.now
        report(SimilarScanProgress(phase: .reading))

        let library = fetchAssets()
        let cache = SimilarCache.load()

        // MARK: Reading — sizes, reusing the cache for untouched photos

        // Working set: every photo in the period, plus older ones the cache already knows
        // (comparing against those costs nothing). Kept in date order.
        var items: [PHAsset] = []
        var entries: [SimilarCache.Entry] = []
        var inScope: [Bool] = []
        var fresh = 0
        for (i, asset) in library.enumerated() {
            let modified = asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0
            let isInScope = start.map { start in asset.creationDate.map { $0 >= start } ?? false } ?? true
            if let cached = cache.entries[asset.localIdentifier], cached.modified == modified {
                entries.append(cached)
            } else if isInScope {
                let (bytes, still) = sizes(of: asset)
                entries.append(SimilarCache.Entry(modified: modified, bytes: bytes, stillBytes: still))
                fresh += 1
            } else {
                continue
            }
            items.append(asset)
            inScope.append(isInScope)
            if i % 250 == 249 {
                report(SimilarScanProgress(phase: .reading, done: i + 1, total: library.count))
                if Task.isCancelled { return empty }
            }
        }

        let assets = AssetList(items)
        let n = items.count
        guard n > 1, inScope.contains(true) else { return empty }

        let dates = assets.items.map { $0.creationDate?.timeIntervalSinceReferenceDate }
        // Feature prints are only worth computing for photos with a neighbour in time.
        var needsPrint = [Bool](repeating: false, count: n)
        for i in 1..<n {
            if let a = dates[i - 1], let b = dates[i], b - a <= timeWindow {
                needsPrint[i - 1] = true
                needsPrint[i] = true
            }
        }

        // MARK: Fingerprinting — B + C from one 256 px thumbnail

        let shared = OSAllocatedUnfairLock(initialState: entries)
        let needs = needsPrint
        // Only the period is fingerprinted; photos from outside it bring what the cache has.
        let todo = (0..<n).filter { inScope[$0] && (entries[$0].hash == nil || (needs[$0] && entries[$0].print == nil)) }
        report(SimilarScanProgress(phase: .fingerprinting, done: 0, total: todo.count))
        forEachConcurrently(todo.count, progress: {
            report(SimilarScanProgress(phase: .fingerprinting, done: $0, total: todo.count))
        }) { k in
            let i = todo[k]
            guard let image = PhotoFingerprint.image(for: assets.items[i], side: 256) else { return }
            let hash = PhotoFingerprint.differenceHash(image)
            let print = needs[i] ? PhotoFingerprint.featurePrint(image).map(PhotoFingerprint.encode) : nil
            shared.withLock { entries in
                if let hash { entries[i].hash = Int64(bitPattern: hash) }
                if let print { entries[i].print = print }
            }
        }
        if Task.isCancelled { return empty }
        entries = shared.withLock { $0 }

        let hashes = entries.map(\.dHash)
        var prints: [[Float16]?] = (0..<n).map { i in
            needs[i] ? entries[i].print.map(PhotoFingerprint.decode) : nil
        }
        // Vision without a Neural Engine (the simulator) returns the same print for every
        // photo. Trusting it would glue unrelated photos together — fall back to dHash.
        let visionWorks = isVisionSane(prints: prints, hashes: hashes)
        if !visionWorks {
            prints = Array(repeating: nil, count: n)
            for i in 0..<n { entries[i].print = nil }
        }

        // MARK: Comparing — duplicates

        report(SimilarScanProgress(phase: .comparing))
        let aspects = assets.items.map { Double(max(1, $0.pixelWidth)) / Double(max(1, $0.pixelHeight)) }
        var candidates = Set<UInt64>()

        func propose(_ a: Int, _ b: Int) {
            guard a != b, abs(aspects[a] / aspects[b] - 1) <= aspectTolerance else { return }
            candidates.insert(pairKey(a, b))
        }

        // A: same pixel size + same main-image file size.
        var exact: [ExactKey: [Int]] = [:]
        for i in 0..<n where entries[i].stillBytes > 0 {
            let asset = assets.items[i]
            exact[ExactKey(width: asset.pixelWidth, height: asset.pixelHeight, bytes: entries[i].stillBytes), default: []].append(i)
        }
        for members in exact.values where members.count > 1 && members.count <= maxBucket {
            forEachPair(members, propose)
        }

        // B: dHash within `hashDistance`, found through four 16-bit bucket indexes
        // (pigeonhole: ≤ 3 differing bits leave at least one chunk identical).
        for chunk in 0..<4 {
            var buckets: [UInt16: [Int]] = [:]
            for i in 0..<n {
                guard let hash = hashes[i] else { continue }
                buckets[UInt16(truncatingIfNeeded: hash >> (chunk * 16)), default: []].append(i)
            }
            for members in buckets.values where members.count > 1 && members.count <= maxBucket {
                forEachPair(members) { a, b in
                    guard let ha = hashes[a], let hb = hashes[b],
                          PhotoFingerprint.hammingDistance(ha, hb) <= hashDistance else { return }
                    propose(a, b)
                }
            }
        }

        // C: neighbours in time that Vision sees as nearly the same.
        forEachNeighbourPair(count: n, dates: dates) { a, b in
            guard let pa = prints[a], let pb = prints[b],
                  PhotoFingerprint.distance(pa, pb) <= duplicateDistance else { return }
            propose(a, b)
        }
        if Task.isCancelled { return empty }

        // Confirm every proposal on pixels, pair by pair (1024 px copies are too big to keep around).
        let pairs = candidates.map { (Int($0 >> 32), Int($0 & 0xFFFF_FFFF)) }.filter { a, b in
            // Two old photos were already checked by the scan that covered them.
            guard inScope[a] || inScope[b] else { return false }
            // Vision must not object either, when it has an opinion.
            guard let pa = prints[a], let pb = prints[b] else { return true }
            return PhotoFingerprint.distance(pa, pb) <= duplicateDistance * 1.5
        }
        let confirmed = OSAllocatedUnfairLock(initialState: [(Int, Int)]())
        let aspectList = aspects
        // The pixel check is the slow part of comparing, so its pairs are what we count.
        let pairTotal = max(pairs.count, 1)
        report(SimilarScanProgress(phase: .comparing, done: 0, total: pairTotal))
        forEachConcurrently(pairs.count, batch: 8, progress: {
            report(SimilarScanProgress(phase: .comparing, done: $0, total: pairTotal))
        }) { k in
            let (a, b) = pairs[k]
            let side = CGFloat(PhotoFingerprint.signatureSide)
            guard let ia = PhotoFingerprint.image(for: assets.items[a], side: side),
                  let sa = PhotoFingerprint.signature(ia, aspect: aspectList[a]),
                  let ib = PhotoFingerprint.image(for: assets.items[b], side: side),
                  let sb = PhotoFingerprint.signature(ib, aspect: aspectList[a]),
                  PhotoFingerprint.isSamePicture(sa, sb)
            else { return }
            confirmed.withLock { $0.append((a, b)) }
        }
        if Task.isCancelled { return empty }

        var duplicateSets = UnionFind(count: n)
        for (a, b) in confirmed.withLock({ $0 }) {
            duplicateSets.union(a, b)
        }
        let duplicateClusters = clusters(from: &duplicateSets, count: n)

        // MARK: Comparing — similar (C + D)

        var eligible = [Bool](repeating: true, count: n)
        var duplicateKeepers: [(members: [Int], keeper: Int, reason: BestReason)] = []
        for members in duplicateClusters {
            let (keeper, reason) = duplicateKeeper(members, assets: assets.items, entries: entries)
            duplicateKeepers.append((members, keeper, reason))
            for i in members where i != keeper { eligible[i] = false }
        }

        var similarClusters: [[Int]] = []
        var current: [Int] = []
        func flush() {
            if current.count > 1 { similarClusters.append(current) }
            current = []
        }
        for i in 0..<n where eligible[i] {
            if let last = current.last, let anchor = current.first,
               current.count < maxGroupSize,
               isSameMoment(last, i, anchor: anchor, assets: assets.items, dates: dates, prints: prints, hashes: hashes) {
                current.append(i)
            } else {
                flush()
                current = [i]
            }
        }
        flush()
        // Only groups that touch the period: the rest belong to a scope the user isn't looking at.
        let touchesScope = { (members: [Int]) in members.contains { inScope[$0] } }
        similarClusters = similarClusters.filter(touchesScope)
        duplicateKeepers = duplicateKeepers.filter { touchesScope($0.members) }
        report(SimilarScanProgress(phase: .comparing, done: pairTotal, total: pairTotal))
        if Task.isCancelled { return empty }

        // MARK: Ranking — quality of every photo in a similar group

        let ranked = Array(Set(similarClusters.joined()))
        let rankTodo = ranked.filter { entries[$0].quality == nil }
        shared.withLock { $0 = entries }
        report(SimilarScanProgress(phase: .ranking, done: 0, total: rankTodo.count))
        forEachConcurrently(rankTodo.count, batch: 16, progress: {
            report(SimilarScanProgress(phase: .ranking, done: $0, total: rankTodo.count))
        }) { k in
            let i = rankTodo[k]
            guard let image = PhotoFingerprint.image(for: assets.items[i], side: 512) else { return }
            let quality = PhotoFingerprint.quality(image)
            shared.withLock { $0[i].quality = quality }
        }
        if Task.isCancelled { return empty }
        entries = shared.withLock { $0 }

        // MARK: Result

        // Everything still in the library and up to date; out-of-date entries for photos
        // outside the period are dropped and recomputed once a scan reaches them.
        var next = SimilarCache()
        for (i, asset) in assets.items.enumerated() {
            next.entries[asset.localIdentifier] = entries[i]
        }
        next.save()
        SimilarScanPace.record(photos: fresh, seconds: Date.now.timeIntervalSince(began))

        func photo(_ i: Int) -> SimilarPhoto {
            SimilarPhoto(asset: assets.items[i], bytes: entries[i].bytes)
        }
        func ordered(_ members: [Int], best: Int) -> [SimilarPhoto] {
            [photo(best)] + members.filter { $0 != best }.map(photo)
        }

        let duplicates = duplicateKeepers.map { item in
            SimilarGroup(
                kind: .duplicate,
                photos: ordered(item.members, best: item.keeper),
                bestID: assets.items[item.keeper].localIdentifier,
                reason: item.reason
            )
        }
        .sorted { $0.reclaimableBytes > $1.reclaimableBytes }

        let similar = similarClusters.map { members in
            let (best, reason) = similarBest(members, assets: assets.items, entries: entries)
            return SimilarGroup(
                kind: .similar,
                photos: ordered(members, best: best),
                bestID: assets.items[best].localIdentifier,
                reason: reason
            )
        }
        .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }

        return SimilarScanResult(duplicates: duplicates, similar: similar)
    }

    // MARK: - Library

    private static func fetchAssets() -> [PHAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        // Every burst frame, not just the representative one (D).
        options.includeAllBurstAssets = true
        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            // Shared and synced-from-computer photos can't be deleted, so there's nothing to offer.
            if asset.canPerform(.delete) { assets.append(asset) }
        }
        return assets
    }

    /// (all resources, main still image) in bytes.
    private static func sizes(of asset: PHAsset) -> (Int64, Int64) {
        var total: Int64 = 0
        var still: Int64 = 0
        var stillIsEdited = false
        for resource in PHAssetResource.assetResources(for: asset) {
            let size = PhotoLibraryScan.size(of: resource)
            total += size
            switch resource.type {
            case .fullSizePhoto:
                still = size
                stillIsEdited = true
            case .photo where !stillIsEdited:
                still = size
            default:
                break
            }
        }
        return (total, still)
    }

    // MARK: - Pairs and clusters

    private struct ExactKey: Hashable {
        let width: Int
        let height: Int
        let bytes: Int64
    }

    private static func pairKey(_ a: Int, _ b: Int) -> UInt64 {
        UInt64(min(a, b)) << 32 | UInt64(max(a, b))
    }

    private static func forEachPair(_ members: [Int], _ body: (Int, Int) -> Void) {
        for x in 0..<members.count {
            for y in (x + 1)..<members.count {
                body(members[x], members[y])
            }
        }
    }

    /// Pairs of photos taken within `timeWindow` of each other (assets are sorted by date).
    private static func forEachNeighbourPair(count n: Int, dates: [Double?], _ body: (Int, Int) -> Void) {
        for a in 0..<n {
            guard let da = dates[a] else { continue }
            var b = a + 1
            while b < n, b - a <= neighbourLimit, let db = dates[b], db - da <= timeWindow {
                body(a, b)
                b += 1
            }
        }
    }

    private static func clusters(from sets: inout UnionFind, count: Int) -> [[Int]] {
        var byRoot: [Int: [Int]] = [:]
        for i in 0..<count {
            byRoot[sets.find(i), default: []].append(i)
        }
        return byRoot.values.filter { $0.count > 1 }.map { $0.sorted() }
    }

    /// Whether `next` continues the series that `last` (and `anchor`, its first photo) belong to.
    private static func isSameMoment(
        _ last: Int, _ next: Int, anchor: Int,
        assets: [PHAsset], dates: [Double?], prints: [[Float16]?], hashes: [UInt64?]
    ) -> Bool {
        // D: frames of one burst always belong together.
        if let burst = assets[last].burstIdentifier, burst == assets[next].burstIdentifier { return true }

        guard let dl = dates[last], let dn = dates[next], dn - dl <= timeWindow else { return false }

        // Close to the previous shot, and not drifted too far from where the series started.
        if let pl = prints[last], let pn = prints[next], let pa = prints[anchor] {
            return PhotoFingerprint.distance(pl, pn) <= similarDistance
                && PhotoFingerprint.distance(pa, pn) <= similarDistance * 1.25
        }
        // No feature print (Vision unavailable): the coarser dHash still catches retakes.
        guard let hl = hashes[last], let hn = hashes[next], let ha = hashes[anchor] else { return false }
        return PhotoFingerprint.hammingDistance(hl, hn) <= fallbackHashDistance
            && PhotoFingerprint.hammingDistance(ha, hn) <= fallbackHashDistance + 4
    }

    /// Unrelated photos (very different dHash) must be far apart for Vision too.
    private static func isVisionSane(prints: [[Float16]?], hashes: [UInt64?]) -> Bool {
        let indices = prints.indices.filter { prints[$0] != nil && hashes[$0] != nil }
        guard indices.count > 1 else { return true }
        var distances: [Float] = []
        outer: for x in 0..<indices.count {
            for y in (x + 1)..<indices.count {
                let (a, b) = (indices[x], indices[y])
                guard let ha = hashes[a], let hb = hashes[b], PhotoFingerprint.hammingDistance(ha, hb) >= 24,
                      let pa = prints[a], let pb = prints[b] else { continue }
                distances.append(PhotoFingerprint.distance(pa, pb))
                if distances.count >= 64 { break outer }
            }
        }
        guard distances.count >= 3 else { return true }
        return distances.sorted()[distances.count / 2] > 0.1
    }

    // MARK: - Picking the keeper

    /// Duplicates show the same picture, so the best copy is the most complete file:
    /// favourite → most pixels → least compressed → oldest (the original).
    private static func duplicateKeeper(
        _ members: [Int], assets: [PHAsset], entries: [SimilarCache.Entry]
    ) -> (Int, BestReason) {
        func rank(_ i: Int) -> (Int, Int, Int64, Double) {
            let asset = assets[i]
            return (
                asset.isFavorite ? 1 : 0,
                asset.pixelWidth * asset.pixelHeight,
                entries[i].stillBytes,
                -(asset.creationDate?.timeIntervalSinceReferenceDate ?? 0)
            )
        }
        let sorted = members.sorted { rank($0) > rank($1) }
        let (best, runner) = (sorted[0], sorted[1])
        let (rb, rr) = (rank(best), rank(runner))
        let reason: BestReason = if rb.0 > rr.0 {
            .favorite
        } else if rb.1 > rr.1 {
            .resolution
        } else if Double(rb.2) > Double(rr.2) * 1.02 {
            .lessCompressed
        } else {
            .original
        }
        return (best, reason)
    }

    /// Similar shots differ in content, so the keeper is the best-looking one:
    /// a favourite or a burst pick wins outright, otherwise Vision aesthetics,
    /// sharpness, faces and resolution are weighed against the rest of the group.
    private static func similarBest(
        _ members: [Int], assets: [PHAsset], entries: [SimilarCache.Entry]
    ) -> (Int, BestReason) {
        let favorites = members.filter { assets[$0].isFavorite }
        let picks = members.filter { assets[$0].burstSelectionTypes.contains(.userPick) }
        let pool = !favorites.isEmpty ? favorites : (!picks.isEmpty ? picks : members)

        let qualities = members.map { entries[$0].quality }
        let aesthetics = normalized(qualities.map { $0?.aesthetics })
        let sharpness = normalized(qualities.map { $0.map { log1p(max(0, $0.sharpness)) } })
        let faces = normalized(qualities.map { $0?.faces }, missing: 0.3)
        let maxPixels = Float(members.map { assets[$0].pixelWidth * assets[$0].pixelHeight }.max() ?? 1)
        let resolution = members.map { Float(assets[$0].pixelWidth * assets[$0].pixelHeight) / max(1, maxPixels) }

        let weights: [(BestReason, Float, [Float])] = [
            (.aesthetics, 0.4, aesthetics),
            (.sharper, 0.35, sharpness),
            (.faces, 0.25, faces),
            (.resolution, 0.3, resolution),
        ]
        func score(_ k: Int) -> Float {
            weights.reduce(0) { $0 + $1.1 * $1.2[k] }
        }

        let indices = Array(members.indices)
        let best = indices.filter { pool.contains(members[$0]) }.max { score($0) < score($1) - 0.0001 || (abs(score($0) - score($1)) <= 0.0001 && $0 > $1) } ?? 0
        if !favorites.isEmpty { return (members[best], .favorite) }
        if !picks.isEmpty { return (members[best], .userPick) }

        let runner = indices.filter { $0 != best }.max { score($0) < score($1) } ?? best
        let gains = weights.map { ($0.0, $0.1 * ($0.2[best] - $0.2[runner])) }
        guard let top = gains.max(by: { $0.1 < $1.1 }), top.1 > 0.02 else {
            // Nothing tells the shots apart — keep the first one taken.
            return (members[best], .firstShot)
        }
        return (members[best], top.0)
    }

    /// Min–max scaling to 0…1 inside a group; `missing` stands in for photos without a value.
    private static func normalized(_ values: [Float?], missing: Float = 0.5) -> [Float] {
        let known = values.compactMap { $0 }
        // Differences of a few percent are noise, not a reason to prefer one shot.
        guard let low = known.min(), let high = known.max(),
              high - low > max(0.0001, abs(high) * 0.03) else {
            return values.map { _ in 0.5 }
        }
        return values.map { value in value.map { ($0 - low) / (high - low) } ?? missing }
    }
}

/// PHAsset isn't Sendable, but it's an immutable snapshot that PhotoKit allows reading from any thread.
nonisolated private struct AssetList: @unchecked Sendable {
    let items: [PHAsset]
    init(_ items: [PHAsset]) { self.items = items }
}
