import AVFoundation
import CoreMedia
import os
import VideoToolbox

/// Re-encodes a video to HEVC at an exact bitrate and size.
///
/// Frames are decoded with `AVAssetReader` and encoded with `AVAssetWriter`, so the
/// output size is predictable (unlike export presets). Rotation, HDR (10-bit HLG/PQ)
/// and metadata are preserved; audio is copied untouched when possible.
nonisolated final class VideoTranscoder: Sendable {
    func transcode(
        _ asset: AVAsset,
        plan: CompressionPlan,
        to url: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try? FileManager.default.removeItem(at: url)

        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.shouldOptimizeForNetworkUse = true
        if let metadata = try? await asset.load(.metadata) {
            writer.metadata = metadata
        }

        // Video: decode → HEVC.
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw CompressionError.noVideoTrack
        }
        let (naturalSize, transform, descriptions) = try await videoTrack.load(.naturalSize, .preferredTransform, .formatDescriptions)
        let duration = try await asset.load(.duration)

        let pixelFormat = plan.isHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let videoOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
        )
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw CompressionError.unsupported }
        reader.add(videoOutput)

        guard let settings = Self.videoSettings(for: plan, source: descriptions.first, writer: writer) else {
            throw CompressionError.unsupported
        }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = false
        videoInput.transform = Self.transform(transform, scaledBy: plan.outputSize.width / max(1, abs(naturalSize.width)))
        guard writer.canAdd(videoInput) else { throw CompressionError.unsupported }
        writer.add(videoInput)

        // Audio: passthrough for plain files; compositions (slo-mo, edits) need a re-encode.
        let reencodeAudio = asset is AVComposition
        var audioPairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = []
        for track in try await asset.loadTracks(withMediaType: .audio) {
            let hint = try? await track.load(.formatDescriptions).first
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: reencodeAudio ? Self.pcmSettings : nil)
            let input = reencodeAudio
                ? AVAssetWriterInput(mediaType: .audio, outputSettings: Self.aacSettings)
                : AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: hint)
            input.expectsMediaDataInRealTime = false
            guard reader.canAdd(output), writer.canAdd(input) else { continue }
            reader.add(output)
            writer.add(input)
            audioPairs.append((output, input))
            if reencodeAudio { break } // One mixed-down track is enough.
        }

        guard reader.startReading() else { throw CompressionError.failed(reader.error) }
        guard writer.startWriting() else { throw CompressionError.failed(writer.error) }
        writer.startSession(atSourceTime: .zero)

        let tracker = ProgressTracker(total: max(duration.seconds, 0.001), report: progress)
        let box = UncheckedBox((reader, writer, videoOutput, videoInput, audioPairs))

        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { group in
                let (reader, writer, videoOutput, videoInput, audioPairs) = box.value
                group.addTask {
                    await Self.pump(videoOutput, into: videoInput, reader: reader, writer: writer, label: "video") {
                        tracker.update($0.seconds)
                    }
                }
                for (output, input) in audioPairs {
                    let pair = UncheckedBox((output, input))
                    group.addTask {
                        await Self.pump(pair.value.0, into: pair.value.1, reader: reader, writer: writer, label: "audio", onSample: nil)
                    }
                }
            }
        } onCancel: {
            box.value.0.cancelReading()
        }

        if Task.isCancelled || reader.status == .cancelled {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw CancellationError()
        }
        if reader.status == .failed {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw CompressionError.failed(reader.error)
        }

        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: url)
            throw CompressionError.failed(writer.error)
        }
        progress(1)
    }

    // MARK: Pumping

    /// Moves samples from a reader output into a writer input until either side runs out.
    private static func pump(
        _ output: AVAssetReaderOutput,
        into input: AVAssetWriterInput,
        reader: AVAssetReader,
        writer: AVAssetWriter,
        label: String,
        onSample: (@Sendable (CMTime) -> Void)?
    ) async {
        let queue = DispatchQueue(label: "photo-cleaner.transcode.\(label)", qos: .userInitiated)
        let finished = OSAllocatedUnfairLock(initialState: false)
        let refs = UncheckedBox((output, input, reader, writer))

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            refs.value.1.requestMediaDataWhenReady(on: queue) {
                let (output, input, reader, writer) = refs.value
                func finish() {
                    if writer.status == .writing { input.markAsFinished() }
                    let isFirst = finished.withLock { done -> Bool in
                        defer { done = true }
                        return !done
                    }
                    if isFirst { continuation.resume() }
                }

                while input.isReadyForMoreMediaData {
                    guard reader.status == .reading, let sample = output.copyNextSampleBuffer() else {
                        finish()
                        return
                    }
                    onSample?(CMSampleBufferGetPresentationTimeStamp(sample))
                    guard input.append(sample) else {
                        finish()
                        return
                    }
                }
            }
        }
    }

    // MARK: Settings

    /// HEVC settings for the plan. Optional keys the encoder rejects are dropped one by one.
    private static func videoSettings(for plan: CompressionPlan, source: CMFormatDescription?, writer: AVAssetWriter) -> [String: Any]? {
        let profile = plan.isHDR ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel
        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: Int(plan.videoBitrate),
            AVVideoExpectedSourceFrameRateKey: Int(plan.frameRate.rounded()),
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
            AVVideoAllowFrameReorderingKey: true,
            AVVideoProfileLevelKey: profile as String,
        ]
        var settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(plan.outputSize.width),
            AVVideoHeightKey: Int(plan.outputSize.height),
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            AVVideoCompressionPropertiesKey: compression,
        ]
        if let color = colorProperties(of: source) {
            settings[AVVideoColorPropertiesKey] = color
        }

        if writer.canApply(outputSettings: settings, forMediaType: .video) { return settings }
        settings[AVVideoColorPropertiesKey] = nil
        if writer.canApply(outputSettings: settings, forMediaType: .video) { return settings }
        settings[AVVideoScalingModeKey] = nil
        if writer.canApply(outputSettings: settings, forMediaType: .video) { return settings }
        var plain = compression
        plain[AVVideoProfileLevelKey] = nil
        settings[AVVideoCompressionPropertiesKey] = plain
        return writer.canApply(outputSettings: settings, forMediaType: .video) ? settings : nil
    }

    /// Source color tags (BT.709, P3, BT.2020 HLG/PQ) so colors and HDR survive the re-encode.
    private static func colorProperties(of description: CMFormatDescription?) -> [String: Any]? {
        guard
            let description,
            let extensions = CMFormatDescriptionGetExtensions(description) as? [String: Any],
            let primaries = extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String,
            let transfer = extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String,
            let matrix = extensions[kCMFormatDescriptionExtension_YCbCrMatrix as String] as? String
        else { return nil }
        return [
            AVVideoColorPrimariesKey: primaries,
            AVVideoTransferFunctionKey: transfer,
            AVVideoYCbCrMatrixKey: matrix,
        ]
    }

    private static let pcmSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVNumberOfChannelsKey: 2,
        AVSampleRateKey: 44_100,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    private static let aacSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: 2,
        AVSampleRateKey: 44_100,
        AVEncoderBitRateKey: 160_000,
    ]

    /// The rotation matrix's translation is in source pixels; scale it with the frame.
    private static func transform(_ transform: CGAffineTransform, scaledBy scale: CGFloat) -> CGAffineTransform {
        var result = transform
        result.tx *= scale
        result.ty *= scale
        return result
    }
}

// MARK: - Helpers

/// Throttled progress reporting from the encoding queue.
nonisolated private final class ProgressTracker: Sendable {
    private let total: Double
    private let report: @Sendable (Double) -> Void
    private let last = OSAllocatedUnfairLock(initialState: -1.0)

    init(total: Double, report: @escaping @Sendable (Double) -> Void) {
        self.total = total
        self.report = report
    }

    func update(_ seconds: Double) {
        let value = min(max(seconds / total, 0), 0.999)
        let shouldReport = last.withLock { last -> Bool in
            guard value - last >= 0.004 else { return false }
            last = value
            return true
        }
        if shouldReport { report(value) }
    }
}

/// AVFoundation reader/writer objects are thread-safe for the way they're used here
/// but aren't marked `Sendable`.
nonisolated private struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
