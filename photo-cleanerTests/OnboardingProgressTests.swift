import Foundation
import Testing
@testable import photo_cleaner

/// Onboarding carries on after iOS closes the app over a photo access change in Settings.
struct OnboardingProgressTests {
    @Test func firstLaunchOpensTheWelcomeScreen() {
        let progress = Self.progress()
        #expect(progress.resumeStep(access: .notDetermined, isPremium: false) == .welcome)
        #expect(progress.resumeStep(access: .authorized, isPremium: false) == .welcome)
    }

    @Test func theIntroIsNotSaved() {
        let progress = Self.progress()
        for step in [OnboardingStep.welcome, .features, .privacy] {
            progress.save(step)
            #expect(progress.resumeStep(access: .denied, isPremium: false) == .welcome)
        }
    }

    @Test func accessTurnedOnInSettingsLeadsToTheReport() {
        let progress = Self.progress()
        progress.save(.photos)
        #expect(progress.resumeStep(access: .authorized, isPremium: false) == .library)
        #expect(progress.resumeStep(access: .limited, isPremium: false) == .library)
    }

    @Test func withoutAccessTheFlowStaysOnPhotoAccess() {
        let progress = Self.progress()
        for step in [OnboardingStep.photos, .library, .tour] {
            progress.save(step)
            #expect(progress.resumeStep(access: .denied, isPremium: false) == .photos)
        }
    }

    @Test func laterStepsReopenWhereTheyWere() {
        let progress = Self.progress()
        for step in [OnboardingStep.library, .tour, .paywall, .notifications] {
            progress.save(step)
            #expect(progress.resumeStep(access: .authorized, isPremium: false) == step)
        }
    }

    @Test func premiumSkipsThePaywall() {
        let progress = Self.progress()
        progress.save(.paywall)
        #expect(progress.resumeStep(access: .authorized, isPremium: true) == .notifications)
    }

    @Test func clearedOrUnknownStepStartsOver() {
        let progress = Self.progress()
        progress.save(.tour)
        progress.clear()
        #expect(progress.resumeStep(access: .authorized, isPremium: false) == .welcome)
        progress.defaults.set("removedStep", forKey: OnboardingProgress.stepKey)
        #expect(progress.resumeStep(access: .authorized, isPremium: false) == .welcome)
    }

    private static func progress() -> OnboardingProgress {
        let name = "OnboardingProgressTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return OnboardingProgress(defaults: defaults)
    }
}
