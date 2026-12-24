import Photos
import UniformTypeIdentifiers

/// A library photo plus what the compress screens need to show, sort and estimate it.
nonisolated struct LibraryPhoto: Identifiable, Hashable, @unchecked Sendable {
    enum Format: String, Sendable, Hashable, CaseIterable {
        case heic, jpeg, png, raw, other

        /// Short badge text; HEIC is the iPhone default, so it gets none.
        var badge: String? {
            switch self {
            case .heic: nil
            case .jpeg: "JPEG"
            case .png: "PNG"
            case .raw: "RAW"
            case .other: nil
            }
        }
    }

    let asset: PHAsset
    /// Storage taken by every resource of the asset — what deleting it frees.
    let bytes: Int64
    /// The still image of the current version (edited rendition when there is one).
    let imageBytes: Int64
    /// Motion part of a Live Photo, current version; 0 for plain photos.
    let pairedVideoBytes: Int64
    /// What dropping that motion frees.
    let liveSavings: Int64
    let format: Format
    /// Name the photo was imported with, e.g. "IMG_1234.HEIC".
    let originalFilename: String?

    var id: String { asset.localIdentifier }
    var isLive: Bool { pairedVideoBytes > 0 }
    var isScreenshot: Bool { asset.mediaSubtypes.contains(.photoScreenshot) }
    var longSide: Int { max(asset.pixelWidth, asset.pixelHeight) }
    var megapixels: Double { Double(asset.pixelWidth * asset.pixelHeight) / 1_000_000 }
}

/// PhotoKit reads for the photo compressor. Safe to call off the main actor.
nonisolated enum PhotoLibraryScan {
    /// Photos smaller than this can't free anything worth the wait.
    static let minimumBytes: Int64 = 150_000

    /// Every photo that can be replaced, heaviest first.
    /// `progress(done, total)` is called every few hundred photos — reading sizes takes a while on big libraries.
    static func fetchPhotos(progress: @escaping @Sendable (Int, Int) -> Void) -> [LibraryPhoto] {
        if let photos = memo.current() {
            progress(photos.count, photos.count)
            return photos
        }
        let token = LibraryStamp.now
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        let total = result.count
        progress(0, total)

        var photos: [LibraryPhoto] = []
        photos.reserveCapacity(total)
        result.enumerateObjects { asset, index, _ in
            if let photo = makePhoto(asset) { photos.append(photo) }
            if index % 250 == 249 { progress(index + 1, total) }
        }
        progress(total, total)
        AssetIndex.shared.save()
        let sorted = photos.sorted { $0.bytes > $1.bytes }
        memo.store(sorted, token: token)
        return sorted
    }

    /// The last list, while the library stays as it was.
    static let memo = LibraryMemo<[LibraryPhoto]>()

    /// One photo, or nil when it can't be replaced (shared, synced, GIF, already tiny).
    /// Reads the asset directly rather than through the index: it's called on the main actor.
    static func photo(for asset: PHAsset) -> LibraryPhoto? {
        guard asset.mediaType == .image else { return nil }
        return makePhoto(asset, sizes: AssetIndex.read)
    }

    /// A Live Photo that turning into a still makes lighter. Home counts them with this too,
    /// so its row promises exactly what the screen then lists.
    static func livePhoto(for asset: PHAsset) -> LibraryPhoto? {
        guard asset.mediaSubtypes.contains(.photoLive), let photo = makePhoto(asset), photo.liveSavings > 0 else { return nil }
        return photo
    }

    private static func makePhoto(_ asset: PHAsset, sizes read: (PHAsset) -> AssetSizes = AssetIndex.shared.sizes(of:)) -> LibraryPhoto? {
        // Synced-from-computer and shared photos can't be deleted, so they can't be replaced either.
        guard asset.canPerform(.delete), asset.canPerform(.content) else { return nil }

        let sizes = read(asset)
        guard let stillType = sizes.stillType, sizes.bytes >= minimumBytes else { return nil }
        let type = UTType(stillType)
        // Animated GIFs would lose their animation.
        if type?.conforms(to: .gif) == true { return nil }

        let isLive = asset.mediaSubtypes.contains(.photoLive)
        return LibraryPhoto(
            asset: asset,
            bytes: sizes.bytes,
            imageBytes: sizes.imageBytes,
            pairedVideoBytes: isLive ? sizes.pairedVideoBytes : 0,
            liveSavings: isLive ? sizes.liveSavings : 0,
            format: format(of: type),
            originalFilename: sizes.filename
        )
    }

    private static func format(of type: UTType?) -> LibraryPhoto.Format {
        guard let type else { return .other }
        if type.conforms(to: .heic) || type.conforms(to: .heif) { return .heic }
        if type.conforms(to: .jpeg) { return .jpeg }
        if type.conforms(to: .png) { return .png }
        if type.conforms(to: .rawImage) || type.identifier.localizedCaseInsensitiveContains("dng") { return .raw }
        return .other
    }

    static func size(of resource: PHAssetResource) -> Int64 {
        AssetIndex.size(of: resource)
    }
}
