import Photos
import Vision
import os

/// Finds photos that are almost certainly not worth keeping: blurry, too dark,
/// or empty (pocket shots, covered lens, blank or blown-out frames).
///
/// Cheap pixel statistics run on every photo; Vision only double-checks the
/// candidates: a clear sky isn't a blur, a concert isn't a black frame, and a
/// document or a dark-mode screen isn't an empty or dark shot.
/// Nothing is deleted here — the screen pre-selects, the user decides.
nonisolated enum JunkScanner {
    // MARK: Tuning

    /// Luminance spread below which a frame is flat: pocket, lens cap, ceiling.
    static let flatSpread: Float = 9
    /// Dark: low mean, and either mostly black pixels or too little contrast
    /// to make anything out. Night shots with bright lights have a big spread and stay.
    static let darkMean: Float = 35
    static let darkShare: Float = 0.6
    static let darkSpread: Float = 18
    /// A dark frame keeps any visible light source out: concerts, night streets,
    /// a lit screen. Under 1 % of pixels above `litLevel`, highlights below `darkHighlight`.
    static let litLevel: UInt8 = 120
    static let darkLitShare: Float = 0.01
    static let darkHighlight: Float = 110
    /// Truly empty bright frames have no edges; a page of text or a white UI does.
    static let emptySharpness: Float = 40
    /// Blown out: high mean and most pixels near white.
    static let brightMean: Float = 232
    static let whiteShare: Float = 0.6
    /// Laplacian variance (512 px) under which a photo is a blur candidate.
    /// Downscaling sharpens mild blur, so only clearly smeared shots get here.
    static let blurSharpness: Float = 35
    /// Vision must agree the shot looks bad.
    static let blurAesthetics: Float = -0.15

    static func scan(kept: Set<String>, progress report: @escaping @Sendable (JunkScanProgress) -> Void) -> [JunkPhoto] {
        report(JunkScanProgress(phase: .reading))
        let assets = Assets(fetchAssets().filter { !kept.contains($0.localIdentifier) })
        let n = assets.items.count
        guard n > 0 else { return [] }

        // MARK: Analyzing — reuse the cache for untouched photos

        let cache = JunkCache.load()
        var metrics = [JunkMetrics?](repeating: nil, count: n)
        var todo: [Int] = []
        for (i, asset) in assets.items.enumerated() {
            let modified = asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0
            if let cached = cache.entries[asset.localIdentifier], cached.modified == modified {
                metrics[i] = cached
            } else {
                todo.append(i)
            }
        }

        let shared = OSAllocatedUnfairLock(initialState: metrics)
        report(JunkScanProgress(phase: .analyzing, done: 0, total: todo.count))
        forEachConcurrently(todo.count, progress: {
            report(JunkScanProgress(phase: .analyzing, done: $0, total: todo.count))
        }) { k in
            let i = todo[k]
            let asset = assets.items[i]
            guard let image = PhotoFingerprint.image(for: asset, side: 512),
                  let measured = measure(image, modified: asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0)
            else { return }
            shared.withLock { $0[i] = measured }
        }
        if Task.isCancelled { return [] }
        metrics = shared.withLock { $0 }

        // Measured once is enough, even if the check below never gets to its end.
        if !todo.isEmpty {
            var measured = cache
            measured.isPartial = cache.hasFindings ? nil : true
            for i in todo {
                if let m = metrics[i] { measured.entries[assets.items[i].localIdentifier] = m }
            }
            measured.save()
        }

        // MARK: Checking — Vision on every candidate

        let candidates = (0..<n).filter { i in
            guard let m = metrics[i] else { return false }
            return pixelCategory(of: m) != nil && !m.visionChecked
        }
        report(JunkScanProgress(phase: .checking, done: 0, total: candidates.count))
        shared.withLock { $0 = metrics }
        // Never on all cores: an aesthetics request holds a slot of Vision's internal queue while
        // it waits for a second one, so as many requests at once as there are slots (one per core)
        // lock each other up for good.
        forEachConcurrently(candidates.count, batch: 16, workers: SimilarThermal.workers, progress: {
            report(JunkScanProgress(phase: .checking, done: $0, total: candidates.count))
        }) { k in
            let i = candidates[k]
            guard let image = PhotoFingerprint.image(for: assets.items[i], side: 512) else { return }
            let verdict = inspect(image)
            shared.withLock {
                $0[i]?.aesthetics = verdict.aesthetics
                $0[i]?.isUtility = verdict.isUtility
                $0[i]?.hasText = verdict.hasText
                $0[i]?.visionChecked = true
            }
        }
        if Task.isCancelled { return [] }
        metrics = shared.withLock { $0 }

        // MARK: Result

        var photos: [JunkPhoto] = []
        for i in 0..<n {
            guard var m = metrics[i], let category = category(of: m) else { continue }
            let bytes = m.bytes ?? size(of: assets.items[i])
            m.bytes = bytes
            metrics[i] = m
            photos.append(JunkPhoto(asset: assets.items[i], bytes: bytes, category: category))
        }

        // Kept photos stay in the cache too, so un-keeping (a reinstall) stays fast.
        var next = JunkCache()
        next.entries = cache.entries.filter { kept.contains($0.key) }
        for (i, asset) in assets.items.enumerated() {
            if let m = metrics[i] { next.entries[asset.localIdentifier] = m }
        }
        next.save()
        AssetIndex.shared.save()

        // Newest first: that's what the user still remembers.
        return photos.sorted {
            ($0.asset.creationDate ?? .distantPast) > ($1.asset.creationDate ?? .distantPast)
        }
    }

    /// The findings of the last finished scan, from the metrics cache — no pixels read.
    /// Photos deleted, edited, favourited or kept since are dropped.
    /// Nil when no scan has finished on this device yet.
    static func restore(kept: Set<String>) -> [JunkPhoto]? {
        let cache = JunkCache.load()
        guard cache.hasFindings else { return nil }
        let found = cache.entries.filter { id, m in
            !kept.contains(id) && m.bytes != nil && category(of: m) != nil
        }
        guard !found.isEmpty else { return [] }

        var photos: [JunkPhoto] = []
        PHAsset.fetchAssets(withLocalIdentifiers: Array(found.keys), options: nil).enumerateObjects { asset, _, _ in
            guard let m = found[asset.localIdentifier],
                  m.modified == asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0,
                  asset.canPerform(.delete),
                  !asset.isFavorite,
                  !asset.mediaSubtypes.contains(.photoScreenshot),
                  let bytes = m.bytes,
                  let category = category(of: m)
            else { return }
            photos.append(JunkPhoto(asset: asset, bytes: bytes, category: category))
        }
        return photos.sorted {
            ($0.asset.creationDate ?? .distantPast) > ($1.asset.creationDate ?? .distantPast)
        }
    }

    // MARK: - Classification

    static func category(of m: JunkMetrics) -> JunkCategory? {
        guard let category = pixelCategory(of: m) else { return nil }
        // Without Vision's opinion (an iCloud photo with no local preview, say) stay quiet.
        guard m.visionChecked else { return nil }
        // Documents, receipts, slides, saved screens — dark mode or white — are content.
        if m.isUtility || m.hasText { return nil }
        if category == .blurry {
            guard let aesthetics = m.aesthetics else { return nil }
            return aesthetics <= blurAesthetics ? .blurry : nil
        }
        return category
    }

    /// What the pixels alone suggest, before Vision has a say.
    private static func pixelCategory(of m: JunkMetrics) -> JunkCategory? {
        let unlit = m.litShare < darkLitShare && m.highlight < darkHighlight
        // Flat and dark: pocket, lens cap. Flat and bright: white wall, blank sheet.
        if m.spread < flatSpread, unlit || m.sharpness < emptySharpness { return .empty }
        if m.mean >= brightMean, m.whiteShare >= whiteShare, m.sharpness < emptySharpness { return .empty }
        if m.mean <= darkMean, unlit, m.blackShare >= darkShare || m.spread < darkSpread { return .dark }
        if m.sharpness < blurSharpness, m.spread >= flatSpread { return .blurry }
        return nil
    }

    // MARK: - Vision

    private struct Verdict {
        var aesthetics: Float?
        var isUtility = false
        var hasText = false
    }

    /// Aesthetics, the utility flag and a text check in one pass.
    private static func inspect(_ image: CGImage) -> Verdict {
        let handler = VNImageRequestHandler(cgImage: image)
        let aesthetics = VNCalculateImageAestheticsScoresRequest()
        PhotoFingerprint.runOnCPUInSimulator(aesthetics)
        let text = VNDetectTextRectanglesRequest()
        PhotoFingerprint.runOnCPUInSimulator(text)
        try? handler.perform([aesthetics, text])

        let scores = aesthetics.results?.first
        // A couple of stray boxes can be noise in a black frame; real text comes in lines.
        let lines = (text.results ?? []).filter { $0.confidence > 0.3 }
        return Verdict(
            aesthetics: scores?.overallScore,
            isUtility: scores?.isUtility ?? false,
            hasText: lines.count >= 2
        )
    }

    // MARK: - Measuring

    private static func measure(_ image: CGImage, modified: Double) -> JunkMetrics? {
        guard let gray = PhotoFingerprint.grayscale(image, width: 64, height: 64) else { return nil }
        var sum: Float = 0
        var sumSquares: Float = 0
        var black = 0
        var white = 0
        var lit = 0
        var histogram = [Int](repeating: 0, count: 256)
        for value in gray {
            let v = Float(value)
            sum += v
            sumSquares += v * v
            histogram[Int(value)] += 1
            if value < 24 { black += 1 }
            if value > 244 { white += 1 }
            if value > litLevel { lit += 1 }
        }
        let count = Float(gray.count)
        let mean = sum / count
        let spread = max(0, sumSquares / count - mean * mean).squareRoot()
        // Luminance the brightest 1 % reaches.
        var highlight = 255
        var above = 0
        let top = max(1, gray.count / 100)
        while highlight > 0 {
            above += histogram[highlight]
            if above >= top { break }
            highlight -= 1
        }
        return JunkMetrics(
            modified: modified,
            sharpness: PhotoFingerprint.sharpness(image),
            mean: mean,
            spread: spread,
            blackShare: Float(black) / count,
            whiteShare: Float(white) / count,
            litShare: Float(lit) / count,
            highlight: Float(highlight)
        )
    }

    // MARK: - Library

    private static func fetchAssets() -> [PHAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            // Screenshots are flat by nature, favourites are wanted, shared photos can't be deleted.
            guard asset.canPerform(.delete),
                  !asset.isFavorite,
                  !asset.mediaSubtypes.contains(.photoScreenshot)
            else { return }
            assets.append(asset)
        }
        return assets
    }

    private static func size(of asset: PHAsset) -> Int64 {
        AssetIndex.shared.bytes(of: asset)
    }
}

/// PHAsset is an immutable snapshot that PhotoKit allows reading from any thread.
nonisolated private struct Assets: @unchecked Sendable {
    let items: [PHAsset]
    init(_ items: [PHAsset]) { self.items = items }
}
