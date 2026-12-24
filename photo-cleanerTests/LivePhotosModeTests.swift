import Testing
@testable import photo_cleaner

/// «Live в обычные»: its own mode on Home, with figures that match what the run frees.
@MainActor
struct LivePhotosModeTests {
    private func sizes(all: Int64, still: Int64, motion: Int64) -> AssetSizes {
        AssetSizes(modified: 0, bytes: all, imageBytes: still, pairedVideoBytes: motion)
    }

    @Test func savingsAreEverythingButTheStill() {
        #expect(sizes(all: 5_000_000, still: 2_000_000, motion: 3_000_000).liveSavings == 3_000_000)
        // An edited one also drops the originals kept beside the current version.
        #expect(sizes(all: 9_000_000, still: 2_000_000, motion: 3_000_000).liveSavings == 7_000_000)
        #expect(sizes(all: 5_000_000, still: 5_000_000, motion: 0).liveSavings == 0)
        // The still's size is unknown: promise the video only, not the whole photo.
        #expect(sizes(all: 5_000_000, still: 0, motion: 3_000_000).liveSavings == 3_000_000)
    }

    @Test func liveIsItsOwnModeNotAPreset() {
        let live = PhotoCompressViewModel(goal: .removeLive)
        #expect(live.preset == .removeLive)
        #expect(live.availablePresets == [.removeLive])
        #expect(live.settings.removesLiveOnly)
        #expect(live.jobMode == .livePhotos)
        live.prepareSetup()
        #expect(live.preset == .removeLive)

        let compress = PhotoCompressViewModel()
        #expect(compress.availablePresets == [.gentle, .compact])
        #expect(compress.jobMode == .compressPhotos)
    }

    @Test func homeCountsLiveUnderItsOwnRow() {
        var estimate = LibraryCleanupEstimate()
        estimate.livePhotos.bytes = 200_000_000
        estimate.allLivePhotos.bytes = 300_000_000
        let numbers = HomeLibraryNumbers()
        // The header never promises less than the row below it.
        #expect(numbers.reclaimable(estimate: estimate) == 300_000_000)
        let best = numbers.bestCleanupMode(estimate: estimate, excluding: [])
        #expect(best?.mode == .livePhotos)
        #expect(best?.bytes == 300_000_000)
        #expect(numbers.bestCleanupMode(estimate: estimate, excluding: [.livePhotos]) == nil)
    }
}
