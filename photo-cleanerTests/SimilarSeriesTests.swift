import Photos
import Testing
@testable import photo_cleaner

@MainActor
struct SimilarSeriesTests {
    private final class Asset: PHAsset, @unchecked Sendable {
        private let key = UUID().uuidString
        override var localIdentifier: String { key }
    }

    private func group(_ kind: SimilarGroup.Kind = .similar) -> SimilarGroup {
        let photos = (1...3).map { _ in SimilarPhoto(asset: Asset(), bytes: 100) }
        return SimilarGroup(kind: kind, photos: photos, bestID: photos[0].id, reason: .sharper)
    }

    private func model(similar: [SimilarGroup] = [], duplicates: [SimilarGroup] = []) -> SimilarViewModel {
        let key = UUID().uuidString
        let defaults = UserDefaults(suiteName: key)!
        let quota = DailySwipeQuota(key: key, kind: .similarGroups, defaults: defaults)
        return SimilarViewModel(
            decisions: SimilarDecisions(), quota: quota,
            snapshot: SimilarScanResult(duplicates: duplicates, similar: similar),
            saveDecisions: { _ in }
        )
    }

    @Test func acceptingDefaultCountsAsReviewAndDoesNotTouchNextSeries() throws {
        let a = group(.duplicate), b = group(.duplicate)
        let vm = model(duplicates: [a, b])
        var pass = SimilarSeriesPass()
        pass.advance(try #require(vm.review(a, keeping: a.best)))
        #expect(vm.isReviewed(a))
        #expect(!vm.isReviewed(b))
        #expect(pass.position == 2)
        #expect(vm.reviewedPhotos(in: pass.completed).map(\.id) == a.others.map(\.id))
    }

    @Test func changingKeeperProtectsOtherCategoryAndUndoRestoresOriginal() throws {
        let a = group()
        var duplicate = group(.duplicate)
        duplicate.photos[0] = a.photos[2]
        duplicate.bestID = a.photos[2].id
        let vm = model(similar: [a], duplicates: [duplicate])
        vm.tab = .similar
        let step = try #require(vm.review(a, keeping: a.photos[1]))
        #expect(vm.similar.first?.bestID == a.photos[1].id)
        #expect(vm.reviewedPhotos(in: [a.id]).map(\.id) == [a.bestID])
        #expect(vm.undoReview(step))
        #expect(vm.similar.first?.bestID == a.bestID)
        #expect(!vm.isReviewed(a))
        #expect(!vm.undoReview(step))
    }

    @Test func keepingAllAdvancesAndCanBeUndone() throws {
        let a = group(), b = group()
        let vm = model(similar: [a, b])
        var pass = SimilarSeriesPass()
        let step = try #require(vm.review(a, keeping: nil))
        pass.advance(step)
        #expect(vm.similar.map(\.id) == [b.id])
        #expect(pass.position == 2)
        #expect(vm.reviewedPhotos(in: pass.completed).isEmpty)
        #expect(vm.undoReview(step))
        pass.goBack()
        #expect(pass.position == 1)
        #expect(vm.similar.map(\.id) == [a.id, b.id])
        #expect(vm.quota.used == 0)
    }

    @Test func reopeningResumesWithNextSeriesAndPreservesChosenShot() throws {
        let a = group(), b = group()
        let vm = model(similar: [a, b])
        _ = try #require(vm.review(a, keeping: a.photos[1]))
        let stored = try JSONEncoder().encode(vm.decisions)
        let restored = SimilarViewModel(
            decisions: try JSONDecoder().decode(SimilarDecisions.self, from: stored),
            quota: vm.quota, snapshot: SimilarScanResult(duplicates: [], similar: [a, b]),
            saveDecisions: { _ in }
        )
        #expect(restored.openVisibleGroups.first?.id == b.id)
        #expect(restored.openVisibleGroups.last?.bestID == a.photos[1].id)
        #expect(restored.deletablePhotos.map(\.id) == [a.photos[0].id, a.photos[2].id])
    }
}
