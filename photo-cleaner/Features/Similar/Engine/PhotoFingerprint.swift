import Accelerate
import CoreML
import Photos
import UIKit
import Vision
import os

/// Image math for the similar-photo scanner. Everything here is synchronous and
/// meant to run on background threads.
nonisolated enum PhotoFingerprint {
    // MARK: Loading

    /// Local thumbnail no larger than `side` — never touches the network,
    /// so iCloud-only photos still get their on-device preview.
    static func image(for asset: PHAsset, side: CGFloat) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        var result: CGImage?
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: side, height: side),
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            result = image?.cgImage
        }
        return result
    }

    /// 8-bit grayscale pixels of `image` resampled to `width × height`.
    static func grayscale(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    // MARK: B — difference hash

    /// 64-bit dHash: each bit says whether a pixel is brighter than its right
    /// neighbour on a 9×8 grayscale copy. Survives re-compression and resizing.
    static func differenceHash(_ image: CGImage) -> UInt64? {
        guard let gray = grayscale(image, width: 9, height: 8) else { return nil }
        var hash: UInt64 = 0
        for row in 0..<8 {
            for column in 0..<8 {
                hash <<= 1
                if gray[row * 9 + column] > gray[row * 9 + column + 1] { hash |= 1 }
            }
        }
        return hash
    }

    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    // MARK: C — Vision feature print

    /// Unit-length feature print as Float16, ready for `distance(_:_:)`.
    static func featurePrint(_ image: CGImage) -> [Float16]? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.imageCropAndScaleOption = .scaleFill
        runOnCPUInSimulator(request)
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first else { return nil }

        let count = observation.elementCount
        var values = [Float](repeating: 0, count: count)
        observation.data.withUnsafeBytes { raw in
            switch observation.elementType {
            case .float:
                for i in 0..<count { values[i] = raw.load(fromByteOffset: i * 4, as: Float.self) }
            case .double:
                for i in 0..<count { values[i] = Float(raw.load(fromByteOffset: i * 8, as: Double.self)) }
            default:
                break
            }
        }
        let norm = values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard norm > 0 else { return nil }
        return values.map { Float16($0 / norm) }
    }

    /// Euclidean distance between two unit feature prints: 0 = identical, ~1.4 = unrelated.
    static func distance(_ a: [Float16], _ b: [Float16]) -> Float {
        guard a.count == b.count else { return .greatestFiniteMagnitude }
        var sum: Float = 0
        for i in 0..<a.count {
            let d = Float(a[i]) - Float(b[i])
            sum += d * d
        }
        return sum.squareRoot()
    }

    static func encode(_ print: [Float16]) -> Data {
        print.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func decode(_ data: Data) -> [Float16] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float16.self)) }
    }

    // MARK: A — pixel check for duplicates

    /// Long side of the grayscale copy used to confirm duplicates. Lower sizes
    /// blur a changed digit on a screenshot into re-compression noise.
    static let signatureSide = 1024
    private static let blockSide = 8

    /// Slightly blurred grayscale copy at a size that depends only on the aspect
    /// ratio, so two copies of the same picture produce arrays of the same shape.
    /// The blur removes JPEG ringing around sharp edges; real changes survive it.
    static func signature(_ image: CGImage, aspect: Double) -> PixelSignature? {
        let side = Double(signatureSide)
        let short = max(blockSide, Int((side * min(aspect, 1 / aspect) / Double(blockSide)).rounded()) * blockSide)
        let (width, height) = aspect >= 1 ? (signatureSide, short) : (short, signatureSide)
        guard let pixels = grayscale(image, width: width, height: height) else { return nil }
        return PixelSignature(width: width, height: height, pixels: boxBlur(pixels, width: width, height: height, radius: 2))
    }

    /// True when two signatures show the same picture: re-compression and
    /// resizing noise is allowed, a changed number, QR code or face is not.
    ///
    /// Calibrated on recompressed / resized photos and screenshots: copies stay
    /// under ~9 in the worst 8×8 block, a single changed digit goes above 20,
    /// a 10 % brightness edit lands at ~22 (an edit is "similar", not a copy).
    static func isSamePicture(_ a: PixelSignature, _ b: PixelSignature) -> Bool {
        guard a.width == b.width, a.height == b.height else { return false }
        let (width, height) = (a.width, a.height)
        var total = 0
        var worst = 0
        a.pixels.withUnsafeBufferPointer { pa in
            b.pixels.withUnsafeBufferPointer { pb in
                for blockY in stride(from: 0, to: height, by: blockSide) {
                    for blockX in stride(from: 0, to: width, by: blockSide) {
                        var sum = 0
                        for y in blockY..<min(blockY + blockSide, height) {
                            let row = y * width
                            for x in blockX..<min(blockX + blockSide, width) {
                                let d = Int(pa[row + x]) &- Int(pb[row + x])
                                sum &+= d < 0 ? -d : d
                            }
                        }
                        total &+= sum
                        worst = max(worst, sum)
                    }
                }
            }
        }
        let mean = Double(total) / Double(width * height)
        let worstBlock = Double(worst) / Double(blockSide * blockSide)
        return mean <= 3 && worstBlock <= 14
    }

    /// 5×5 box blur (vImage) with extended edges.
    private static func boxBlur(_ pixels: [UInt8], width: Int, height: Int, radius: Int) -> [UInt8] {
        var source = pixels
        var result = [UInt8](repeating: 0, count: pixels.count)
        let side = UInt32(radius * 2 + 1)
        source.withUnsafeMutableBytes { src in
            result.withUnsafeMutableBytes { dst in
                var input = vImage_Buffer(data: src.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                var output = vImage_Buffer(data: dst.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                vImageBoxConvolve_Planar8(&input, &output, nil, 0, 0, side, side, 0, vImage_Flags(kvImageEdgeExtend))
            }
        }
        return result
    }

    // MARK: Quality

    /// Sharpness, faces and Vision aesthetics for one photo.
    static func quality(_ image: CGImage) -> PhotoQuality {
        let handler = VNImageRequestHandler(cgImage: image)

        let aesthetics = VNCalculateImageAestheticsScoresRequest()
        runOnCPUInSimulator(aesthetics)
        try? handler.perform([aesthetics])
        let scores = aesthetics.results?.first

        let faces = VNDetectFaceCaptureQualityRequest()
        runOnCPUInSimulator(faces)
        try? handler.perform([faces])
        let faceScores = (faces.results ?? []).compactMap(\.faceCaptureQuality)

        return PhotoQuality(
            aesthetics: scores?.overallScore,
            isUtility: scores?.isUtility ?? false,
            sharpness: sharpness(image),
            faces: faceScores.isEmpty ? nil : faceScores.reduce(0, +) / Float(faceScores.count)
        )
    }

    /// Variance of the 4-neighbour Laplacian on a 512 px grayscale copy.
    /// Motion blur and missed focus flatten edges and drive it down.
    static func sharpness(_ image: CGImage) -> Float {
        let side = 512.0
        let scale = min(1, side / Double(max(image.width, image.height)))
        let width = max(3, Int(Double(image.width) * scale))
        let height = max(3, Int(Double(image.height) * scale))
        guard let gray = grayscale(image, width: width, height: height) else { return 0 }

        var sum: Double = 0
        var sumSquares: Double = 0
        var count = 0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let laplacian = 4 * Int(gray[i]) - Int(gray[i - 1]) - Int(gray[i + 1]) - Int(gray[i - width]) - Int(gray[i + width])
                let value = Double(laplacian)
                sum += value
                sumSquares += value * value
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / Double(count)
        return Float(sumSquares / Double(count) - mean * mean)
    }

    // MARK: Simulator

    /// The simulator has no Neural Engine; Vision models fail there unless pinned to the CPU.
    static func runOnCPUInSimulator(_ request: VNRequest) {
        #if targetEnvironment(simulator)
        guard let devices = try? request.supportedComputeStageDevices else { return }
        for (stage, list) in devices {
            if let cpu = list.first(where: { if case .cpu = $0 { true } else { false } }) {
                request.setComputeDevice(cpu, for: stage)
            }
        }
        #endif
    }
}

/// Small grayscale copy for the pixel-level duplicate check.
nonisolated struct PixelSignature: Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt8]
}

/// Runs `body` for every index in batches, so callers can report progress and stop between
/// batches. `workers` caps how many threads a batch uses (all cores by default); it's asked
/// again before every batch, so a caller can slow down when the phone heats up.
nonisolated func forEachConcurrently(
    _ count: Int,
    batch: Int = 48,
    workers: () -> Int = { ProcessInfo.processInfo.activeProcessorCount },
    shouldStop: () -> Bool = { Task.isCancelled },
    progress: (Int) -> Void,
    _ body: @Sendable (Int) -> Void
) {
    var start = 0
    while start < count, !shouldStop() {
        let base = start
        let end = min(base + batch, count)
        let width = max(1, min(workers(), end - base))
        if width >= end - base {
            DispatchQueue.concurrentPerform(iterations: end - base) { offset in
                autoreleasepool { body(base + offset) }
            }
        } else {
            // `width` threads share the batch, each taking the next index as it frees up.
            let next = OSAllocatedUnfairLock(initialState: base)
            DispatchQueue.concurrentPerform(iterations: width) { _ in
                while let index = next.withLock({ value -> Int? in
                    guard value < end else { return nil }
                    value += 1
                    return value - 1
                }) {
                    autoreleasepool { body(index) }
                }
            }
        }
        start = end
        progress(start)
    }
}
