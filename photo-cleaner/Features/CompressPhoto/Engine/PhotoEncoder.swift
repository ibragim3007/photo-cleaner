import CoreGraphics
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// Exact encoder settings for one run.
nonisolated struct PhotoCompressionSettings: Hashable, Sendable {
    /// HEIC lossy quality, 0…1.
    var quality: Double
    /// Long side cap in pixels; `nil` keeps the resolution.
    var maxLongSide: Int?
    /// Live Photos keep their motion (only the still is re-encoded).
    var keepsLive: Bool
    /// Only drops the motion of Live Photos: the still is copied byte for byte,
    /// `quality` and `maxLongSide` are ignored.
    var removesLiveOnly = false

    /// Long side after compression.
    func outputLongSide(for photo: LibraryPhoto) -> Int {
        guard !removesLiveOnly, let maxLongSide else { return photo.longSide }
        return min(photo.longSide, maxLongSide)
    }

    func outputMegapixels(for photo: LibraryPhoto) -> Double {
        let scale = Double(outputLongSide(for: photo)) / Double(max(1, photo.longSide))
        return photo.megapixels * scale * scale
    }
}

/// Size estimates and the ImageIO pipeline: original data → HEIC with the original's metadata.
nonisolated enum PhotoEncoder {
    /// Savings smaller than this share aren't worth replacing the photo.
    static let minimumGain = 0.1

    // MARK: Estimates

    /// Expected still size for a format at a quality, as a share of the source still.
    /// Measured on camera photos; `calibration` corrects it with a real encode of a sample.
    static func stillRatio(for format: LibraryPhoto.Format, quality: Double) -> Double {
        let q = min(max(quality, 0), 1)
        // A camera HEIC stays the same size at 0.8 and roughly halves at 0.5.
        let heic = max(0.12, 0.37 + 1.675 * (q - 0.4))
        switch format {
        case .heic: return heic
        // JPEG → HEIC wins a lot more, and the gap widens as quality drops.
        case .jpeg: return heic * max(0.1, 0.15 + 1.37 * (q - 0.5))
        case .png: return heic * 0.22
        case .raw: return heic * 0.12
        case .other: return heic * 0.7
        }
    }

    /// Expected size of the replacement asset (still + kept motion).
    static func estimatedBytes(
        for photo: LibraryPhoto,
        settings: PhotoCompressionSettings,
        calibration: Double = 1
    ) -> Int64 {
        if settings.removesLiveOnly {
            return photo.isLive ? min(photo.imageBytes, photo.bytes) : photo.bytes
        }
        let pixelShare = settings.outputMegapixels(for: photo) / max(0.01, photo.megapixels)
        let ratio = stillRatio(for: photo.format, quality: settings.quality) * pow(pixelShare, 0.9) * calibration
        let still = Double(photo.imageBytes) * min(max(ratio, 0.02), 1.2)
        let motion = settings.keepsLive ? photo.pairedVideoBytes : 0
        return Int64(still) + motion
    }

    /// Whether replacing frees enough to be worth it.
    static func isWorthReplacing(original bytes: Int64, with newBytes: Int64) -> Bool {
        newBytes > 0 && Double(newBytes) < Double(bytes) * (1 - minimumGain)
    }

    // MARK: Reading

    /// Image data of the current version (with edits). iCloud originals are downloaded;
    /// `onDownload` reports 0…1.
    static func imageData(
        for asset: PHAsset,
        onDownload: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.version = .current
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            if let onDownload {
                options.progressHandler = { progress, _, _, _ in onDownload(progress) }
            }

            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                if let data {
                    continuation.resume(returning: data)
                } else if (info?[PHImageCancelledKey] as? Bool) == true {
                    continuation.resume(throwing: CancellationError())
                } else {
                    let error = info?[PHImageErrorKey] as? Error
                    continuation.resume(throwing: error ?? PhotoCompressionError.unavailable)
                }
            }
        }
    }

    /// Writes the Live Photo's motion (current version) to `url`.
    static func exportPairedVideo(of asset: PHAsset, to url: URL) async throws {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let video = resources.first(where: { $0.type == .fullSizePairedVideo })
            ?? resources.first(where: { $0.type == .pairedVideo })
        else { throw PhotoCompressionError.unavailable }

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: video, toFile: url, options: options)
    }

    /// Writes the still of the current version to `directory`, byte for byte — no re-encode.
    /// Returns the file, named `name` with the still's own extension.
    static func exportStill(
        of asset: PHAsset,
        named name: String,
        in directory: URL,
        onDownload: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let still = resources.first(where: { $0.type == .fullSizePhoto })
            ?? resources.first(where: { $0.type == .photo })
        else { throw PhotoCompressionError.unavailable }

        let ext = UTType(still.uniformTypeIdentifier)?.preferredFilenameExtension ?? "heic"
        let url = directory.appending(path: "\(name).\(ext)")
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        if let onDownload {
            options.progressHandler = { onDownload($0) }
        }
        try await PHAssetResourceManager.default().writeData(for: still, toFile: url, options: options)
        return url
    }

    // MARK: Encoding

    /// Re-encodes to HEIC, keeping EXIF/GPS/orientation, maker notes (Live Photo pairing),
    /// the HDR gain map and — at the original resolution, when the encoder accepts it — depth.
    static func encode(_ data: Data, settings: PhotoCompressionSettings) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { throw PhotoCompressionError.unsupported }

        let resizes = settings.maxLongSide.map { longSide(of: source) > $0 } ?? false
        // Depth / portrait mattes ride along only at the original size. Some encoders
        // refuse them, so fall back to the plain image instead of failing the photo.
        if !resizes, let encoded = encode(source, settings: settings, resizes: false, copiesDepth: true) {
            return encoded
        }
        guard let encoded = encode(source, settings: settings, resizes: resizes, copiesDepth: false) else {
            throw PhotoCompressionError.unsupported
        }
        return encoded
    }

    private static let depthTypes = [
        kCGImageAuxiliaryDataTypeDisparity,
        kCGImageAuxiliaryDataTypeDepth,
        kCGImageAuxiliaryDataTypePortraitEffectsMatte,
    ]

    private static func encode(
        _ source: CGImageSource,
        settings: PhotoCompressionSettings,
        resizes: Bool,
        copiesDepth: Bool
    ) -> Data? {
        let depth = copiesDepth
            ? depthTypes.compactMap { type in CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, type).map { (type, $0) } }
            : []
        // Nothing to add — the plain pass will produce the same file.
        if copiesDepth && depth.isEmpty { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.heic.identifier as CFString, 1, nil) else {
            return nil
        }
        var options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: settings.quality,
            kCGImageDestinationPreserveGainMap: true,
            kCGImageDestinationEmbedThumbnail: false,
        ]
        if resizes, let maxLongSide = settings.maxLongSide {
            options[kCGImageDestinationImageMaxPixelSize] = maxLongSide
        }

        CGImageDestinationAddImageFromSource(destination, source, 0, options as CFDictionary)
        for (type, info) in depth {
            CGImageDestinationAddAuxiliaryDataInfo(destination, type, info)
        }
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// Display-sized, orientation-corrected image for previews.
    static func previewImage(from data: Data, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    private static func longSide(of source: CGImageSource) -> Int {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return 0 }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        return max(width, height)
    }
}

nonisolated enum PhotoCompressionError: LocalizedError {
    case unavailable
    case unsupported
    case livePhoto

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "Photo unavailable")
        case .unsupported: String(localized: "Format not supported")
        case .livePhoto: String(localized: "Couldn't save the Live Photo")
        }
    }
}
