import Foundation

/// When Home asks «Нравится ли вам CleanMe?».
///
/// Only right after a cleanup of this run, once the app has proved useful, and seldom: iOS shows
/// its own rating sheet three times a year at most, so a good moment isn't to be wasted.
@MainActor
final class ReviewPrompt {
    static let shared = ReviewPrompt()

    enum Answer: String {
        case yes, no
        /// Closed without an answer.
        case later
    }

    /// Cleanups past onboarding before the first question.
    static let minCleanups = 3
    static let minFreedBytes: Int64 = 100_000_000
    /// Since the first of those cleanups: the question isn't for the first day.
    static let minAge: TimeInterval = 24 * 60 * 60
    /// Questions in the life of an install.
    static let maxAsks = 3

    private let defaults: UserDefaults
    private let version: String
    /// Cleanups already behind when the app was launched, or when it last asked.
    private var handledCleanups: Int
    private var isForced = false

    private static let asksKey = "review.asks"
    private static let askedAtKey = "review.askedAt"
    private static let answerKey = "review.answer"
    private static let versionKey = "review.version"

    init(
        defaults: UserDefaults = .standard,
        version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    ) {
        self.defaults = defaults
        self.version = version
        handledCleanups = CleanupProgress.cleanups(in: defaults)
        #if DEBUG
        isForced = ProcessInfo.processInfo.arguments.contains("-reviewPrompt")
        #endif
    }

    /// Whether to ask now. A `true` counts as asked, even if the app is closed before an answer.
    func claim(now: Date = .now) -> Bool {
        guard isForced || isDue(now: now) else { return false }
        isForced = false
        handledCleanups = CleanupProgress.cleanups(in: defaults)
        defaults.set(defaults.integer(forKey: Self.asksKey) + 1, forKey: Self.asksKey)
        defaults.set(now, forKey: Self.askedAtKey)
        defaults.set(version, forKey: Self.versionKey)
        defaults.set(Answer.later.rawValue, forKey: Self.answerKey)
        return true
    }

    func record(_ answer: Answer) {
        defaults.set(answer.rawValue, forKey: Self.answerKey)
    }

    private func isDue(now: Date) -> Bool {
        let cleanups = CleanupProgress.cleanups(in: defaults)
        guard cleanups != handledCleanups, cleanups >= Self.minCleanups,
              CleanupProgress.freedBytes(in: defaults) >= Self.minFreedBytes,
              let first = CleanupProgress.firstCleanup(in: defaults),
              now.timeIntervalSince(first) >= Self.minAge,
              defaults.integer(forKey: Self.asksKey) < Self.maxAsks else { return false }

        guard let askedAt = defaults.object(forKey: Self.askedAtKey) as? Date else { return true }
        let answer = defaults.string(forKey: Self.answerKey).flatMap(Answer.init) ?? .later
        guard now.timeIntervalSince(askedAt) >= Self.pause(after: answer) else { return false }
        // Whoever answered hears it again only about another version.
        return answer == .later || defaults.string(forKey: Self.versionKey) != version
    }

    static func pause(after answer: Answer) -> TimeInterval {
        let days: Double = switch answer {
        case .later: 60
        case .yes: 120
        case .no: 180
        }
        return days * 24 * 60 * 60
    }
}

/// Why someone doesn't like the app: the chips of the feedback sheet.
enum FeedbackReason: String, CaseIterable, Identifiable {
    case limits, price, confusing, slow, wrongPhotos = "wrong_photos", littleSpace = "little_space", trust, missing

    var id: Self { self }

    var title: String {
        switch self {
        case .limits: String(localized: "Too many limits")
        case .price: String(localized: "Too expensive")
        case .confusing: String(localized: "Hard to use")
        case .slow: String(localized: "Slow or freezes")
        case .wrongPhotos: String(localized: "Wrong photos")
        case .littleSpace: String(localized: "Freed too little")
        case .trust: String(localized: "Afraid to lose photos")
        case .missing: String(localized: "Missing a feature")
        }
    }

    /// The input's placeholder once the chip is picked: a question that's easy to answer.
    var question: String {
        switch self {
        case .limits: String(localized: "Which limit gets in your way?")
        case .price: String(localized: "What price would feel fair?")
        case .confusing: String(localized: "Where did you get stuck?")
        case .slow: String(localized: "What were you doing when it slowed down?")
        case .wrongPhotos: String(localized: "What did it pick by mistake?")
        case .littleSpace: String(localized: "What did you expect to clean up?")
        case .trust: String(localized: "What would make you feel safe?")
        case .missing: String(localized: "What should we add?")
        }
    }
}

enum ReviewAnalytics {
    /// The server refuses longer values, and the whole batch with them. In UTF-16 units, as it counts.
    static let textLimit = 200

    static func shown() { AppAnalytics.shared.track("review_question_shown") }

    static func answered(_ answer: ReviewPrompt.Answer) {
        AppAnalytics.shared.track("review_question_answered", ["answer": answer.rawValue])
    }

    static func feedback(_ reasons: Set<FeedbackReason>, text: String) {
        var params: [String: any AnalyticsValue] = [:]
        if !reasons.isEmpty {
            params["reasons"] = FeedbackReason.allCases.filter(reasons.contains).map(\.rawValue).joined(separator: ",")
        }
        let text = clipped(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if !text.isEmpty { params["text"] = text }
        // Someone's own words go to our server only.
        AppAnalytics.shared.track("feedback_sent", params, notForFirebase: ["text"])
    }

    /// Cut between characters, never inside an emoji.
    static func clipped(_ text: String) -> String {
        var text = text
        while text.utf16.count > textLimit { text.removeLast() }
        return text
    }
}
