import Photos

/// What the tournament needs to know about a photo, read from metadata alone.
nonisolated struct TournamentPhoto: Sendable, Equatable {
    let id: String
    var date: Date?
    var width = 0
    var height = 0

    var isPortrait: Bool { height > width }
}

/// Picks the photos that play: series of similar shots, and the draw of a cup.
nonisolated enum TournamentLibrary {
    /// Shots of one series are taken at most this far apart.
    static let seriesGap: TimeInterval = 30
    /// More than this at once is a chore; the rest come as the next series.
    static let longestSeries = 12
    /// Shots closer in time than this are one moment: a cup takes one of them.
    static let sameMoment: TimeInterval = 60

    // MARK: Reading

    /// Every photo but screenshots, newest first. Metadata only, so it's quick on a big library.
    static func read() -> [TournamentPhoto] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: options)
        var photos: [TournamentPhoto] = []
        photos.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            guard !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            photos.append(TournamentPhoto(
                id: asset.localIdentifier, date: asset.creationDate,
                width: asset.pixelWidth, height: asset.pixelHeight
            ))
        }
        return photos
    }

    // MARK: Series

    /// Runs of shots taken one after another the same way up — likely series, to be checked
    /// by their looks. `photos` are newest first; within a run the oldest shot comes first.
    static func runs(in photos: [TournamentPhoto], excluding settled: Set<String>) -> [[String]] {
        var runs: [[String]] = []
        var run: [TournamentPhoto] = []
        func close() {
            if run.count > 1 { runs.append(run.reversed().map(\.id)) }
            run.removeAll(keepingCapacity: true)
        }
        for photo in photos where !settled.contains(photo.id) {
            guard let date = photo.date else { continue }
            if let last = run.last, let lastDate = last.date,
               lastDate.timeIntervalSince(date) > seriesGap || last.isPortrait != photo.isPortrait {
                close()
            }
            run.append(photo)
        }
        close()
        return runs
    }

    /// Splits a run where the picture changes, by comparing thumbnails already on the iPhone.
    static func similarSeries(in run: [String]) -> [[String]] {
        var assets: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: run, options: nil).enumerateObjects { asset, _, _ in
            assets[asset.localIdentifier] = asset
        }
        var looks: [(id: String, look: Look)] = []
        for id in run {
            if Task.isCancelled { return [] }
            guard let asset = assets[id], let look = autoreleasepool(invoking: { Look(asset) }) else { continue }
            looks.append((id, look))
        }
        return split(looks) { $0.look.isSimilar(to: $1.look) }.map { $0.map(\.id) }
    }

    /// Neighbours that look alike stay together, `longestSeries` at most.
    static func split<Element>(_ items: [Element], isSimilar: (Element, Element) -> Bool) -> [[Element]] {
        var series: [[Element]] = []
        for item in items {
            if let last = series.last?.last, series[series.count - 1].count < longestSeries, isSimilar(last, item) {
                series[series.count - 1].append(item)
            } else {
                series.append([item])
            }
        }
        return series.filter { $0.count > 1 }
    }

    /// How a photo looks, by the same measures and limits as «Похожие».
    private struct Look {
        let hash: UInt64?
        let print: [Float16]?

        init?(_ asset: PHAsset) {
            guard let image = PhotoFingerprint.image(for: asset, side: 256) else { return nil }
            hash = PhotoFingerprint.differenceHash(image)
            #if targetEnvironment(simulator)
            // Vision gives every photo the same print there.
            print = nil
            #else
            print = PhotoFingerprint.featurePrint(image)
            #endif
        }

        func isSimilar(to other: Look) -> Bool {
            if let print, let theirs = other.print {
                return PhotoFingerprint.distance(print, theirs) <= SimilarScanner.similarDistance
            }
            guard let hash, let theirs = other.hash else { return false }
            return PhotoFingerprint.hammingDistance(hash, theirs) <= SimilarScanner.fallbackHashDistance
        }
    }

    // MARK: Cup

    /// Years with enough photos for the smallest cup, newest first.
    static func years(in photos: [TournamentPhoto], calendar: Calendar = .current) -> [Int] {
        var counts: [Int: Int] = [:]
        for photo in photos {
            guard let date = photo.date else { continue }
            counts[calendar.component(.year, from: date), default: 0] += 1
        }
        return counts.filter { $0.value >= CupMatch.sizes[0] }.keys.sorted(by: >)
    }

    /// `size` random photos. Shots that haven't been in a cup go first, one from each moment;
    /// only when those run out come the rest. `nil` when there aren't enough photos at all.
    static func draw(_ size: Int, from photos: [TournamentPhoto], seen: Set<String>) -> [String]? {
        guard photos.count >= size else { return nil }
        let shuffled = photos.shuffled()
        let ordered = shuffled.filter { !seen.contains($0.id) } + shuffled.filter { seen.contains($0.id) }

        var chosen: [String] = []
        var spare: [String] = []
        var moments = Set<Int>()
        for photo in ordered {
            if chosen.count == size { break }
            // The neighbouring slots too, so shots on both sides of a slot's edge don't meet.
            let slot = photo.date.map { Int(($0.timeIntervalSinceReferenceDate / sameMoment).rounded(.down)) }
            if let slot, [slot - 1, slot, slot + 1].contains(where: moments.contains) {
                spare.append(photo.id)
                continue
            }
            if let slot { moments.insert(slot) }
            chosen.append(photo.id)
        }
        chosen += spare.prefix(size - chosen.count)
        return chosen.shuffled()
    }
}
