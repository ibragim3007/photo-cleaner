import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Makes plain photo and video files smaller: photos → HEIC, videos → HEVC.
/// Used by the vault and the share extension, so it depends on nothing else in the app.
nonisolated enum MediaShrinker {
    enum Level: String, CaseIterable, Hashable, Sendable {
        /// No visible difference.
        case gentle
        /// Smaller still; fine for phones and messengers.
        case strong

        var title: String {
            switch self {
            case .gentle: String(localized: "Gentle")
            case .strong: String(localized: "Stronger")
            }
        }

        var detail: String {
            switch self {
            case .gentle: String(localized: "No visible difference")
            case .strong: String(localized: "Even lighter, still fine on a phone")
            }
        }

        var photoQuality: Double { self == .gentle ? 0.72 : 0.5 }
        /// Long side cap for photos; nil keeps the resolution.
        var photoMaxSide: Int? { self == .gentle ? nil : 3024 }
        var videoPreset: String { self == .gentle ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHEVC1920x1080 }

        /// Rough share of the original size, for the estimate before compressing.
        func ratio(isVideo: Bool, uti: String) -> Double {
            let isHEIC = uti == UTType.heic.identifier || uti == UTType.heif.identifier
            let isHEVC = uti == UTType.quickTimeMovie.identifier
            switch (self, isVideo) {
            case (.gentle, false): return isHEIC ? 0.75 : 0.4
            case (.strong, false): return isHEIC ? 0.45 : 0.22
            case (.gentle, true): return isHEVC ? 0.7 : 0.5
            case (.strong, true): return 0.35
            }
        }
    }

    /// Savings under this share aren't worth swapping the file.
    static let minimumGain = 0.1

    struct Result: Sendable {
        let url: URL
        let uti: String
        let bytes: Int64
    }

    /// Writes the smaller copy next to `directory`; nil when it wouldn't be meaningfully smaller.
    static func shrink(_ url: URL, isVideo: Bool, level: Level, in directory: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> Result? {
        let original = fileSize(url)
        let base = url.deletingPathExtension().lastPathComponent
        let result: Result
        if isVideo {
            let output = directory.appending(path: base + "_small.mov")
            try await shrinkVideo(url, to: output, preset: level.videoPreset, progress: progress)
            result = Result(url: output, uti: UTType.quickTimeMovie.identifier, bytes: fileSize(output))
        } else {
            let output = directory.appending(path: base + "_small.heic")
            try shrinkPhoto(url, to: output, quality: level.photoQuality, maxSide: level.photoMaxSide)
            progress?(1)
            result = Result(url: output, uti: UTType.heic.identifier, bytes: fileSize(output))
        }
        guard result.bytes > 0, Double(result.bytes) < Double(original) * (1 - minimumGain) else {
            try? FileManager.default.removeItem(at: result.url)
            return nil
        }
        return result
    }

    static func fileSize(_ url: URL) -> Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    // MARK: Photo

    /// HEIC with the original's metadata (date, place, orientation) and HDR gain map.
    static func shrinkPhoto(_ url: URL, to output: URL, quality: Double, maxSide: Int?) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.heic.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileReadCorruptFile) }
        var options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImageDestinationPreserveGainMap: true,
        ]
        if let maxSide { options[kCGImageDestinationImageMaxPixelSize] = maxSide }
        CGImageDestinationAddImageFromSource(destination, source, 0, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    // MARK: Video

    static func shrinkVideo(_ url: URL, to output: URL, preset: String, progress: (@Sendable (Double) -> Void)?) async throws {
        try? FileManager.default.removeItem(at: output)
        let asset = AVURLAsset(url: url)
        let compatible = await AVAssetExportSession.compatibility(ofExportPreset: preset, with: asset, outputFileType: .mov)
        guard let session = AVAssetExportSession(asset: asset, presetName: compatible ? preset : AVAssetExportPresetHEVCHighestQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        session.shouldOptimizeForNetworkUse = true
        let watcher = Task {
            for await state in session.states(updateInterval: 0.2) {
                if case .exporting(let p) = state { progress?(p.fractionCompleted) }
            }
        }
        defer { watcher.cancel() }
        try await session.export(to: output, as: .mov)
        progress?(1)
    }
}
