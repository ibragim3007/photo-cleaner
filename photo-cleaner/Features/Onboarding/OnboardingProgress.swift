import Foundation

/// Where onboarding stopped, kept across launches. iOS closes the app when photo access is
/// changed in Settings, so coming back from there is a fresh launch: without this the flow
/// would start over from the welcome screen.
struct OnboardingProgress {
    static let stepKey = "onboarding.step"

    var defaults: UserDefaults = .standard

    /// Saves steps from photo access on; the short intro before it simply plays again.
    func save(_ step: OnboardingStep) {
        guard step.rawValue >= OnboardingStep.photos.rawValue else { return }
        // By name: the raw values shift when a step is added.
        defaults.set("\(step)", forKey: Self.stepKey)
    }

    func clear() {
        defaults.removeObject(forKey: Self.stepKey)
    }

    /// The step the flow was closed on.
    var saved: OnboardingStep? {
        let name = defaults.string(forKey: Self.stepKey)
        return OnboardingStep.allCases.first { "\($0)" == name }
    }

    /// The step to open on launch, given what photo access is by now.
    func resumeStep(access: PhotoAuthorizationState, isPremium: Bool) -> OnboardingStep {
        guard let saved else { return .welcome }
        switch saved {
        case .welcome, .features, .privacy:
            return .welcome
        case .photos:
            // Access was turned on in Settings: straight to the library report.
            return access.isGranted ? .library : .photos
        case .library, .tour:
            return access.isGranted ? saved : .photos
        case .paywall:
            return isPremium ? .notifications : .paywall
        case .notifications:
            return .notifications
        }
    }
}
