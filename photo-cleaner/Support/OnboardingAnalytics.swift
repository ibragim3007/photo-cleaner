import Foundation

/// Events of the first-launch flow, one per step and per answer.
enum OnboardingAnalytics {
    enum NotificationsAnswer: String { case allowed, denied, skipped }

    /// Where photo access was answered.
    enum AccessOrigin: String {
        case prompt
        /// Turned on there after a refusal.
        case settings
        /// Already on before the step.
        case earlier
    }

    /// A step's screen came up.
    static func shown(_ step: OnboardingStep) {
        log("onboarding_step", ["step": "\(step)"])
    }

    static func demoDone(_ mode: AppMode) {
        log("onboarding_demo_done", ["demo": mode.rawValue])
    }

    static func photoAccessAnswered(_ access: PhotoAuthorizationState, _ origin: AccessOrigin) {
        let status = switch access {
        case .authorized: "full"
        case .limited: "limited"
        case .denied, .restricted, .notDetermined: "denied"
        }
        log("photo_access_answer", ["status": status, "via": origin.rawValue])
    }

    /// A card of the try-out; `number` counts from 1.
    static func tourSwiped(number: Int, _ direction: SwipeDirection) {
        let name = switch direction {
        case .left: "left"
        case .right: "right"
        case .up: "up"
        case .down: "down"
        }
        log("tour_swipe", ["number": number, "direction": name])
    }

    /// Every card of the try-out is swiped (all there were, in a tiny library).
    static func tourCompleted(swiped: Int) {
        guard swiped > 0 else { return }
        log("tour_completed", ["swiped": swiped])
    }

    /// Premium was already on, so the flow went around the paywall.
    static func paywallSkipped() {
        log("onboarding_paywall_skipped")
    }

    static func notificationsAnswered(_ answer: NotificationsAnswer) {
        log("notifications_answer", ["answer": answer.rawValue])
    }

    static func finished() {
        log("onboarding_finished")
    }

    private static func log(_ name: String, _ parameters: [String: any AnalyticsValue] = [:]) {
        AppAnalytics.shared.track(name, parameters)
    }
}
