import SwiftUI

struct DemoCompression {
    var mode = AppMode.compressPhotos
    var photoStrength = 0.5
    var videoStrength = 0.5

    static let video = DemoVideo(id: "waterfall", bytes: 47_000_000)

    /// Plan against the sample original, not its small bundled playback proxy.
    var videoPlan: CompressionPlan? {
        let video = Self.video
        let probe = VideoProbe(
            codec: .h264, naturalSize: video.pixelSize, frameRate: 30,
            videoBitrate: Double(video.bytes) * 8 / video.duration * 0.95,
            isHDR: false, duration: video.duration
        )
        return CompressionPlanner.plan(for: probe, bytes: video.bytes, mode: .reduced(videoStrength))
    }
}

struct DemoCompressionView: View {
    @Binding var compression: DemoCompression

    private var isPhoto: Bool { compression.mode == .compressPhotos }
    private var strength: Binding<Double> { isPhoto ? $compression.photoStrength : $compression.videoStrength }

    var body: some View {
        VStack(spacing: DS.Spacing.s) {
            DSSegmentedPicker(selection: $compression.mode, options: [.compressPhotos, .compressVideos], swatch: compression.mode.swatch) { mode, _ in
                Text(mode == .compressPhotos ? "Фото" : "Видео")
                    .dsFont(DS.Typography.button)
            }

            if isPhoto {
                DemoPhotoComparison(strength: compression.photoStrength)
            } else {
                videoPreview
            }

            VStack(spacing: DS.Spacing.xxs) {
                HStack {
                    Text("Степень сжатия")
                    Spacer()
                    Text("\(Int((strength.wrappedValue * 100).rounded()))%")
                        .monospacedDigit()
                }
                .dsFont(DS.Typography.headline)
                .foregroundStyle(DS.Palette.textPrimary)

                DSSlider(value: strength, range: 0.1...0.9, swatch: compression.mode.swatch, accessibilityLabel: "Степень сжатия")
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.vertical, DS.Spacing.xs)
    }

    private var videoPreview: some View {
        let video = DemoCompression.video
        let after = compression.videoPlan?.estimatedBytes ?? video.bytes
        return ZStack {
            Color.black
                .overlay {
                    Image("story-\(video.id)")
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 26)
                        .opacity(0.55)
                }
                .clipped()
            VideoCardMedia(video: video, content: nil, isTop: true, isMuted: true)
            VStack(spacing: DS.Spacing.xxs) {
                Text("После сжатия ≈ \(DS.Format.bytes(after))")
                    .dsFont(DS.Typography.title)
                Text("Экономия около \(DS.Format.bytes(video.bytes - after))")
                    .dsFont(DS.Typography.callout)
            }
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(DS.Spacing.m)
            .background(.black.opacity(0.65), in: .rect(cornerRadius: DS.Radius.l))
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, DS.Spacing.m)
            .allowsHitTesting(false)
        }
        .clipShape(.rect(cornerRadius: DS.Radius.xl))
    }
}

/// Re-encode one in-memory JPEG. A new slider value cancels the previous preview.
private struct DemoPhotoComparison: View {
    let strength: Double
    private static let original = UIImage(named: "story-fjord")
    @State private var preview: Preview?
    @State private var failed = false

    private struct Preview {
        let strength: Double
        let bytes: Int64
        let compressed: UIImage
        let compressedBytes: Int64
    }

    var body: some View {
        Group {
            if failed {
                Text("Не удалось загрузить пример. Попробуйте изменить степень сжатия.")
                    .multilineTextAlignment(.center)
                    .frame(maxHeight: .infinity)
            } else {
                PhotoCompareCard(
                    original: Self.original, compressed: preview?.compressed,
                    originalBytes: preview?.bytes ?? 0, compressedBytes: preview?.compressedBytes,
                    isRendering: preview?.strength != strength
                )
            }
        }
        .task(id: strength) {
            if preview != nil { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            let result = await Self.render(Self.original, strength: strength)
            guard !Task.isCancelled else { return }
            preview = result
            failed = result == nil
        }
    }

    @concurrent
    private static func render(_ image: UIImage?, strength: Double) async -> Preview? {
        guard let image, let data = image.jpegData(compressionQuality: 0.97) else { return nil }
        let quality = 0.8 - 0.65 * strength
        let settings = PhotoCompressionSettings(quality: quality, maxLongSide: nil, keepsLive: false)
        guard let encoded = (try? PhotoEncoder.encode(data, settings: settings)) ?? image.jpegData(compressionQuality: quality),
              let compressed = UIImage(data: encoded) else { return nil }
        return Preview(strength: strength, bytes: Int64(data.count), compressed: compressed, compressedBytes: Int64(encoded.count))
    }
}
