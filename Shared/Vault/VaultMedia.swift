import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Reads plain media files: what they are, when they were taken, a thumbnail.
nonisolated enum VaultMedia {
    static func fileExtension(for uti: String) -> String {
        UTType(uti)?.preferredFilenameExtension ?? "dat"
    }

    static func uti(of url: URL) -> String {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.identifier
            ?? UTType(filenameExtension: url.pathExtension)?.identifier
            ?? UTType.data.identifier
    }

    static func isVideo(_ url: URL) -> Bool {
        UTType(uti(of: url))?.conforms(to: .movie) == true
    }

    // MARK: Drafts from plain files

    /// A draft for a photo or video file (from the share sheet), with whatever its metadata says.
    static func draft(forFile url: URL, originalFilename: String?) async -> VaultDraft {
        let uti = uti(of: url)
        if UTType(uti)?.conforms(to: .movie) == true {
            var draft = VaultDraft(kind: .video, files: [
                VaultDraftFile(role: .video, url: url, uti: uti, originalFilename: originalFilename),
            ])
            let asset = AVURLAsset(url: url)
            if let duration = try? await asset.load(.duration) { draft.duration = duration.seconds }
            if let track = try? await asset.loadTracks(withMediaType: .video).first,
               let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                let rect = CGRect(origin: .zero, size: size).applying(transform)
                draft.pixelWidth = Int(abs(rect.width))
                draft.pixelHeight = Int(abs(rect.height))
            }
            if let date = try? await asset.load(.creationDate)?.load(.dateValue) { draft.capturedAt = date }
            draft.thumbnail = await videoThumbnail(of: url)
            return draft
        }

        var draft = VaultDraft(kind: .photo, files: [
            VaultDraftFile(role: .photo, url: url, uti: uti, originalFilename: originalFilename),
        ])
        let info = imageInfo(url)
        draft.pixelWidth = info.width
        draft.pixelHeight = info.height
        draft.capturedAt = info.date
        draft.latitude = info.latitude
        draft.longitude = info.longitude
        draft.thumbnail = thumbnail(ofPhoto: url)
        return draft
    }

    struct ImageInfo {
        var width = 0
        var height = 0
        var date: Date?
        var latitude: Double?
        var longitude: Double?
    }

    static func imageInfo(_ url: URL) -> ImageInfo {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return ImageInfo() }
        var info = ImageInfo()
        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        // 5…8 are rotated a quarter turn.
        (info.width, info.height) = orientation >= 5 ? (height, width) : (width, height)

        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String
            info.date = exifDate(raw, offset: offset)
        } else if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
                  let raw = tiff[kCGImagePropertyTIFFDateTime] as? String {
            info.date = exifDate(raw, offset: nil)
        }
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let lat = gps[kCGImagePropertyGPSLatitude] as? Double,
           let lon = gps[kCGImagePropertyGPSLongitude] as? Double {
            info.latitude = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -lat : lat
            info.longitude = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lon : lon
        }
        return info
    }

    /// "2024:05:14 18:03:11" (+ "+03:00") → Date. Without an offset, the device's time zone.
    private static func exifDate(_ raw: String, offset: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let offset {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            return formatter.date(from: raw + offset)
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    // MARK: Thumbnails & previews

    /// 480 px JPEG of a photo for the grid.
    static func thumbnail(ofPhoto url: URL) -> Data? {
        guard let image = downsample(url: url, maxPixelSize: 480) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.78)
    }

    /// 480 px JPEG of a video's first frame.
    static func videoThumbnail(of url: URL) async -> Data? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        guard let (image, _) = try? await generator.image(at: CMTime(seconds: 0.1, preferredTimescale: 600)) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.78)
    }

    static func thumbnail(of image: UIImage) -> Data? {
        let side: CGFloat = 480
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.78)
    }

    /// Orientation-corrected image no bigger than `maxPixelSize` — decoding a 48 MP photo whole
    /// for a phone screen would waste ~190 MB.
    static func downsample(url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions(maxPixelSize))
    }

    static func downsample(data: Data, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions(maxPixelSize))
        else { return nil }
        return UIImage(cgImage: image)
    }

    private static func thumbnailOptions(_ maxPixelSize: Int) -> CFDictionary {
        [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary
    }
}
