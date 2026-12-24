import AVFoundation
import CoreMedia

// MARK: - Probe

/// What the encoder needs to know about a source video.
nonisolated struct VideoProbe: Sendable, Hashable {
    enum Codec: Sendable, Hashable { case hevc, h264, prores, other }

    var codec: Codec
    /// Encoded frame size, before rotation.
    var naturalSize: CGSize
    var frameRate: Double
    /// Video track bitrate, bits per second.
    var videoBitrate: Double
    var isHDR: Bool
    var duration: Double

    var shortSide: Double { Double(min(naturalSize.width, naturalSize.height)) }

    static func load(from asset: AVAsset, fileBytes: Int64) async throws -> VideoProbe {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw CompressionError.noVideoTrack
        }
        let (size, fps, dataRate, descriptions, characteristics) = try await track.load(
            .naturalSize, .nominalFrameRate, .estimatedDataRate, .formatDescriptions, .mediaCharacteristics
        )
        let duration = try await asset.load(.duration).seconds

        // Compositions (slo-mo, edits) may not report a data rate — fall back to file size.
        var bitrate = Double(dataRate)
        if bitrate <= 0, duration > 0 {
            bitrate = Double(fileBytes) * 8 / duration * 0.95
        }

        return VideoProbe(
            codec: descriptions.first.map { Codec(CMFormatDescriptionGetMediaSubType($0)) } ?? .other,
            naturalSize: CGSize(width: abs(size.width), height: abs(size.height)),
            frameRate: fps > 0 ? Double(fps) : 30,
            videoBitrate: bitrate,
            isHDR: characteristics.contains(.containsHDRVideo),
            duration: duration
        )
    }

    /// Best guess from Photos metadata alone, used until the real probe loads.
    /// Assumes HEVC — the iPhone default — so savings are never overpromised.
    static func estimate(for video: LibraryVideo) -> VideoProbe {
        let duration = max(video.duration, 0.1)
        return VideoProbe(
            codec: .hevc,
            naturalSize: video.pixelSize,
            frameRate: 30,
            videoBitrate: Double(video.bytes) * 8 / duration * 0.95,
            isHDR: false,
            duration: duration
        )
    }
}

nonisolated extension VideoProbe.Codec {
    init(_ subtype: FourCharCode) {
        switch subtype {
        case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha, kCMVideoCodecType_DolbyVisionHEVC:
            self = .hevc
        case kCMVideoCodecType_H264:
            self = .h264
        default:
            // Every ProRes flavor is 'ap**' ('apcn', 'apch', 'ap4h', 'aprn'…).
            self = (subtype >> 16) == 0x6170 ? .prores : .other
        }
    }
}

// MARK: - Mode & plan

nonisolated enum CompressionMode: Hashable, Sendable {
    /// Same resolution and frame rate; only a more efficient codec and bitrate.
    case lossless
    /// Cut this share (0.1…0.9) on top of `lossless`, so it always frees more;
    /// resolution drops when needed.
    case reduced(Double)
}

/// The exact encoder settings for one video.
nonisolated struct CompressionPlan: Sendable, Hashable {
    /// Output frame size, before rotation (same orientation as the source).
    var outputSize: CGSize
    var videoBitrate: Double
    var frameRate: Double
    var isHDR: Bool
    var estimatedBytes: Int64

    var shortSide: Double { Double(min(outputSize.width, outputSize.height)) }
}

/// Turns a probe and a mode into a plan — or `nil` when re-encoding wouldn't help.
nonisolated enum CompressionPlanner {
    /// Bits per pixel at which HEVC looks identical to the source.
    static let transparentBitsPerPixel = 0.12
    /// Below this HEVC starts to fall apart, so resolution drops instead.
    static let minimumBitsPerPixel = 0.035
    static let minimumBitrate = 350_000.0
    /// Gains smaller than this aren't worth a re-encode.
    static let minimumGain = 0.1

    static func plan(for probe: VideoProbe, bytes: Int64, mode: CompressionMode) -> CompressionPlan? {
        let source = probe.videoBitrate
        guard source > 0, probe.duration > 0 else { return nil }

        // HEVC needs ~40% fewer bits than H.264 for the same picture; ProRes is near-raw.
        let ceiling = transparentBitsPerPixel * pixelRate(probe.naturalSize, fps: probe.frameRate)
        let efficient: Double = switch probe.codec {
        case .hevc: source
        case .h264, .other: source * 0.6
        case .prores: ceiling
        }
        let lossless = min(efficient, ceiling, source)

        let target: Double
        let size: CGSize
        switch mode {
        case .lossless:
            target = lossless
            size = probe.naturalSize

        case .reduced(let share):
            target = min(lossless, max(minimumBitrate, lossless * (1 - min(max(share, 0), 0.95))))
            size = outputSize(for: probe.naturalSize, bitrate: target, fps: probe.frameRate)
        }

        guard target < source * (1 - minimumGain) else { return nil }

        let savedBytes = (source - target) * probe.duration / 8
        let estimated = max(Double(bytes) - savedBytes, Double(bytes) * 0.03)

        return CompressionPlan(
            outputSize: size,
            videoBitrate: target.rounded(),
            frameRate: probe.frameRate,
            isHDR: probe.isHDR,
            estimatedBytes: Int64(estimated)
        )
    }

    /// Largest standard resolution that still gets enough bits per pixel.
    static func outputSize(for natural: CGSize, bitrate: Double, fps: Double) -> CGSize {
        let short = Double(min(natural.width, natural.height))
        let tiers = [short] + [2160, 1440, 1080, 720, 540, 480, 360].filter { $0 < short - 1 }

        for tier in tiers {
            let size = scaled(natural, toShortSide: tier)
            if bitrate / pixelRate(size, fps: fps) >= minimumBitsPerPixel {
                return size
            }
        }
        return scaled(natural, toShortSide: tiers.last ?? short)
    }

    private static func scaled(_ size: CGSize, toShortSide side: Double) -> CGSize {
        let short = Double(min(size.width, size.height))
        guard short > 0, side < short else { return size }
        let scale = side / short
        // Encoders want even dimensions.
        func even(_ value: CGFloat) -> CGFloat { max(2, (value * scale / 2).rounded() * 2) }
        return CGSize(width: even(size.width), height: even(size.height))
    }

    private static func pixelRate(_ size: CGSize, fps: Double) -> Double {
        max(1, Double(size.width * size.height) * max(fps, 1))
    }
}
