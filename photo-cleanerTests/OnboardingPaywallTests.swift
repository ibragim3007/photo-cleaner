import Foundation
import Testing
@testable import photo_cleaner

/// The onboarding paywall says the same numbers as the library report before it.
struct OnboardingPaywallTests {
    @Test func paywallTotalIsTheReportsTotal() {
        let estimate = LibraryCleanupEstimate.demo
        let insights = PaywallInsights.onboarding(estimate)
        #expect(insights.reclaimable == estimate.bytes)
        #expect(insights.libraryBytes == estimate.library.bytes)
        #expect(insights.samples == estimate.samples)
    }

    /// Compressed videos and Live Photos stay in the library, so they aren't «удалить».
    @Test func onlyWhatGetsDeletedCountsAsExtra() {
        let insights = PaywallInsights.onboarding(.demo)
        #expect(insights.extrasCount == 14 + 320 + 740)
        #expect(insights.compressibleVideos == 96)
        #expect(insights.photoCount == 13_480 - 1_240)
    }

    @Test func aTidyLibraryHasNothingToLeadWith() {
        #expect(!PaywallInsights.onboarding(LibraryCleanupEstimate()).hasFindings)
        #expect(PaywallInsights.onboarding(.demo).hasFindings)
    }

    @Test func videoTimeTurnsToHoursPastSixtyMinutes() {
        #expect(PaywallInsights.videoTime(59 * 60_000_000).contains("59"))
        #expect(PaywallInsights.videoTime(14_400_000_000).contains("4"))
        #expect(PaywallInsights.videoTime(1_000_000).contains("1"))
    }
}
