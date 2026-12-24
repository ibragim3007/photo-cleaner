import Foundation
import Testing
@testable import photo_cleaner

/// When Home may ask whether the app is liked.
@MainActor
struct ReviewPromptTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static func day(_ number: Double) -> Date { start.addingTimeInterval(number * 86_400) }

    @Test func asksAfterTheThirdCleanupOnAnotherDay() {
        let defaults = Self.defaults()
        let prompt = ReviewPrompt(defaults: defaults, version: "1.0")
        Self.clean(defaults, on: 0)
        #expect(!prompt.claim(now: Self.day(0)))
        Self.clean(defaults, on: 2)
        #expect(!prompt.claim(now: Self.day(2)))
        Self.clean(defaults, on: 2)
        #expect(prompt.claim(now: Self.day(2)))
        #expect(!prompt.claim(now: Self.day(2)), "once per moment")
    }

    @Test func neverOnTheFirstDay() {
        let defaults = Self.defaults()
        let prompt = ReviewPrompt(defaults: defaults, version: "1.0")
        for _ in 1...5 { Self.clean(defaults, on: 0) }
        #expect(!prompt.claim(now: Self.day(0.5)))
    }

    @Test func littleFreedIsNoOccasion() {
        let defaults = Self.defaults()
        let prompt = ReviewPrompt(defaults: defaults, version: "1.0")
        for number in 0...4 { Self.clean(defaults, on: Double(number), bytes: 1_000_000) }
        #expect(!prompt.claim(now: Self.day(4)))
    }

    @Test func aLaunchWithoutACleanupDoesNotAsk() {
        let defaults = Self.defaults()
        for number in 0...4 { Self.clean(defaults, on: Double(number)) }
        #expect(!ReviewPrompt(defaults: defaults, version: "1.0").claim(now: Self.day(5)))
    }

    @Test func theOnboardingTryOutDoesNotCount() {
        let defaults = Self.defaults(onboarded: false)
        Self.clean(defaults, on: 0)
        #expect(CleanupProgress.freedBytes(in: defaults) > 0)
        #expect(CleanupProgress.cleanups(in: defaults) == 0)
    }

    @Test(arguments: [(ReviewPrompt.Answer.later, 60.0), (.yes, 120), (.no, 180)])
    func waitsAfterAnAnswer(answer: ReviewPrompt.Answer, days: Double) {
        let defaults = Self.asked(answer)
        let next = ReviewPrompt(defaults: defaults, version: "1.1")
        Self.clean(defaults, on: days)
        #expect(!next.claim(now: Self.day(2 + days - 1)))
        #expect(next.claim(now: Self.day(2 + days)))
    }

    @Test func anAnswerHoldsForItsVersion() {
        let defaults = Self.asked(.yes)
        let same = ReviewPrompt(defaults: defaults, version: "1.0")
        Self.clean(defaults, on: 300)
        #expect(!same.claim(now: Self.day(300)))
    }

    @Test func threeQuestionsAtMost() {
        let defaults = Self.defaults()
        for number in 0...2 { Self.clean(defaults, on: Double(number)) }
        let prompt = ReviewPrompt(defaults: defaults, version: "1.0")
        var asked = 0
        for number in 1...6 {
            Self.clean(defaults, on: Double(number * 100))
            if prompt.claim(now: Self.day(Double(number * 100))) { asked += 1 }
        }
        #expect(asked == 3)
    }

    @Test func feedbackFitsTheServer() {
        #expect(ReviewAnalytics.clipped("Привет") == "Привет")
        let long = ReviewAnalytics.clipped(String(repeating: "👨‍👩‍👧", count: 100))
        #expect(long.utf16.count <= 200)
        #expect(long.allSatisfy { $0 == "👨‍👩‍👧" })
    }

    private static func clean(_ defaults: UserDefaults, on day: Double, bytes: Int64 = 50_000_000) {
        CleanupProgress.record(bytes, in: defaults, now: Self.day(day))
    }

    /// Three cleanups and a question on day 2.
    private static func asked(_ answer: ReviewPrompt.Answer) -> UserDefaults {
        let defaults = defaults()
        let prompt = ReviewPrompt(defaults: defaults, version: "1.0")
        for number in 0...2 { clean(defaults, on: Double(number)) }
        #expect(prompt.claim(now: day(2)))
        prompt.record(answer)
        return defaults
    }

    private static func defaults(onboarded: Bool = true) -> UserDefaults {
        let name = "ReviewPromptTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defaults.set(onboarded, forKey: OnboardingView.completedKey)
        return defaults
    }
}
