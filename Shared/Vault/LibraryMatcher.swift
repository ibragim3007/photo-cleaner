import Photos

/// Finds the library asset a shared file came from. The share sheet hands over a copy
/// without its library ID, so it's matched by file name, capture time and size.
nonisolated enum LibraryMatcher {
    struct Clue: Sendable {
        var filename: String?
        var capturedAt: Date?
        var pixelWidth: Int
        var pixelHeight: Int
        var isVideo: Bool
    }

    static var canRead: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    static func find(_ clues: [Clue]) -> [PHAsset?] {
        guard canRead else { return clues.map { _ in nil } }
        var taken = Set<String>()
        return clues.map { clue in
            guard let asset = find(clue, excluding: taken) else { return nil }
            taken.insert(asset.localIdentifier)
            return asset
        }
    }

    private static func find(_ clue: Clue, excluding taken: Set<String>) -> PHAsset? {
        let type: PHAssetMediaType = clue.isVideo ? .video : .image
        let options = PHFetchOptions()
        var predicates = [NSPredicate(format: "mediaType == %d", type.rawValue)]
        if let date = clue.capturedAt {
            // EXIF times can lack a zone: allow a day either way, then let the name decide.
            predicates.append(NSPredicate(
                format: "creationDate >= %@ AND creationDate <= %@",
                date.addingTimeInterval(-26 * 3600) as NSDate,
                date.addingTimeInterval(26 * 3600) as NSDate
            ))
        } else {
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.fetchLimit = 3000
        }
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        let result = PHAsset.fetchAssets(with: options)

        var best: (asset: PHAsset, score: Int)?
        result.enumerateObjects { asset, _, stop in
            guard !taken.contains(asset.localIdentifier) else { return }
            var score = 0
            if let name = clue.filename?.lowercased(), !name.isEmpty {
                let names = PHAssetResource.assetResources(for: asset).map { $0.originalFilename.lowercased() }
                let stem = (name as NSString).deletingPathExtension
                if names.contains(name) {
                    score += 4
                } else if names.contains(where: { ($0 as NSString).deletingPathExtension == stem }) {
                    score += 3
                }
            }
            let sizeMatches = clue.pixelWidth > 0
                && ((asset.pixelWidth == clue.pixelWidth && asset.pixelHeight == clue.pixelHeight)
                    || (asset.pixelWidth == clue.pixelHeight && asset.pixelHeight == clue.pixelWidth))
            if sizeMatches { score += 2 }
            if let date = clue.capturedAt, let created = asset.creationDate, abs(created.timeIntervalSince(date)) < 2 {
                score += 2
            }
            // A name match plus one more sign, or an exact time and size.
            guard score >= 4 else { return }
            if score > (best?.score ?? 0) { best = (asset, score) }
            if score >= 8 { stop.pointee = true }
        }
        return best?.asset
    }
}
