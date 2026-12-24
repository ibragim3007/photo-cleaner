import CoreGraphics
import Testing
@testable import photo_cleaner

/// The paywall says the same number as Home, and never draws two equal bars.
@MainActor
struct PaywallFiguresTests {
    @Test func totalMatchesHomeHeader() {
        let estimate = LibraryCleanupEstimate.demo
        var numbers = HomeLibraryNumbers()
        #expect(PaywallInsights.home(numbers: numbers, estimate: estimate).reclaimable == numbers.reclaimable(estimate: estimate))

        numbers.similarBytes = estimate.bytes + 1_000_000_000
        let raised = PaywallInsights.home(numbers: numbers, estimate: estimate)
        #expect(raised.reclaimable == numbers.reclaimable(estimate: estimate))
        #expect(raised.categories.map(\.kind) == [.similar])
    }

    @Test func gainIsShownOnlyWhereItCanBeSeen() {
        var insights = PaywallInsights(storage: DeviceStorage(free: 107_000_000_000, total: 256_000_000_000))
        insights.categories = [.init(kind: .videos, title: "", detail: "", bytes: 300_000_000)]
        #expect(insights.visibleGain == nil)

        insights.libraryBytes = 1_000_000_000
        #expect(insights.visibleGain == .library(before: 1_000_000_000, after: 700_000_000))

        insights.storage = DeviceStorage(free: 1_000_000_000, total: 256_000_000_000)
        #expect(insights.visibleGain == .freeSpace(before: 1_000_000_000, after: 1_300_000_000))
    }

    /// «Компактно» frees more than «Без потерь», whatever the source.
    @Test(arguments: [VideoProbe.Codec.hevc, .h264, .prores, .other], [2_000_000.0, 12_000_000, 80_000_000])
    func compactBeatsLossless(codec: VideoProbe.Codec, bitrate: Double) throws {
        let probe = VideoProbe(
            codec: codec, naturalSize: CGSize(width: 1920, height: 1080),
            frameRate: 30, videoBitrate: bitrate, isHDR: false, duration: 60
        )
        let bytes = Int64(bitrate * 60 / 8)
        let lossless = CompressionPlanner.plan(for: probe, bytes: bytes, mode: .lossless)?.estimatedBytes ?? bytes
        for share in [0.1, 0.5, 0.9] {
            let compact = CompressionPlanner.plan(for: probe, bytes: bytes, mode: .reduced(share))?.estimatedBytes ?? bytes
            #expect(compact <= lossless)
        }
        let standard = try #require(CompressionPlanner.plan(for: probe, bytes: bytes, mode: .reduced(0.5)))
        #expect(standard.estimatedBytes < lossless)
    }
}
