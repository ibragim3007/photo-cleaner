import Foundation

/// What the user did with past «С чего начать» suggestions, so the card stops repeating itself:
///
/// - **«Не сейчас»** hides a suggestion. Each repeat hides it longer: till tomorrow, 3 days, a week.
/// - **Ignored**: one that led the deck for a few visits in a row and was never opened
///   steps to the back for a couple of days — something else gets a turn.
/// - **Opened**: the mode was used, so its suggestions start over with a clean slate.
///
/// Stored in UserDefaults as JSON; tiny, read once per session.
struct RecommendationHistory: Codable, Equatable {
    struct Entry: Codable, Equatable {
        /// Hidden by «Не сейчас» until then.
        var snoozedUntil: Date?
        /// Times it was put off — the next «Не сейчас» hides it longer.
        var skips = 0
        var lastSkip: Date?
        /// Visits it led the deck without being opened.
        var ignoredVisits = 0
        /// Stepped to the back of the deck until then, after being ignored too long.
        var restingUntil: Date?
    }

    /// One «Не сейчас»: how long, and what was there before — for «Вернуть».
    struct Snooze: Equatable {
        let until: Date
        /// 1 — till tomorrow, 2 — 3 days, 3 — a week.
        let level: Int
        let previous: Entry
        /// «Скрыли до завтра», «Скрыли на 3 дня», «Скрыли на неделю».
        let headline: String
    }

    private var entries: [String: Entry] = [:]

    // MARK: Tuning

    /// Visits a suggestion may lead without being opened before it steps back.
    static let ignoredVisitsLimit = 3
    static let restDays = 2
    /// A skip this old no longer counts toward a longer hide.
    static let skipMemoryDays = 30

    // MARK: Reading

    func isSnoozed(_ kind: HomeRecommendation.Kind, at now: Date) -> Bool {
        guard let until = entries[kind.rawValue]?.snoozedUntil else { return false }
        return until > now
    }

    func isResting(_ kind: HomeRecommendation.Kind, at now: Date) -> Bool {
        guard let until = entries[kind.rawValue]?.restingUntil else { return false }
        return until > now
    }

    // MARK: Changing

    /// «Не сейчас»: hides the suggestion, longer with every repeat.
    mutating func snooze(_ kind: HomeRecommendation.Kind, at now: Date, calendar: Calendar = .current) -> Snooze {
        let previous = entries[kind.rawValue] ?? Entry()
        var entry = previous

        if let last = entry.lastSkip, now.timeIntervalSince(last) > Double(Self.skipMemoryDays) * 86_400 {
            entry.skips = 0
        }
        let level = min(entry.skips + 1, 3)

        let until: Date
        let headline: String
        switch level {
        case 1:
            // Till the next morning (5 am) that's at least a few hours away:
            // late in the evening — tomorrow morning, past midnight — this morning.
            let today = calendar.startOfDay(for: now)
            var date = calendar.date(byAdding: .hour, value: 5, to: today) ?? now
            while date.timeIntervalSince(now) < 3 * 3_600 {
                date = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86_400)
            }
            until = date
            headline = calendar.isDate(date, inSameDayAs: now) ? String(localized: "Hidden until morning") : String(localized: "Hidden until tomorrow")
        case 2:
            until = now.addingTimeInterval(3 * 86_400)
            headline = String(localized: "Hidden for 3 days")
        default:
            until = now.addingTimeInterval(7 * 86_400)
            headline = String(localized: "Hidden for a week")
        }

        entry.skips += 1
        entry.lastSkip = now
        entry.snoozedUntil = until
        entry.ignoredVisits = 0
        entry.restingUntil = nil
        entries[kind.rawValue] = entry
        return Snooze(until: until, level: level, previous: previous, headline: headline)
    }

    /// «Вернуть»: as if «Не сейчас» was never tapped.
    mutating func restore(_ kind: HomeRecommendation.Kind, to entry: Entry) {
        entries[kind.rawValue] = entry
    }

    /// The suggestion led the deck on a new visit. Too many in a row and it steps back for a while.
    mutating func noteLead(_ kind: HomeRecommendation.Kind, at now: Date) {
        var entry = entries[kind.rawValue] ?? Entry()
        entry.ignoredVisits += 1
        if entry.ignoredVisits >= Self.ignoredVisitsLimit {
            entry.ignoredVisits = 0
            entry.restingUntil = now.addingTimeInterval(Double(Self.restDays) * 86_400)
        }
        entries[kind.rawValue] = entry
    }

    /// The mode was opened — from the card or its tile. Its suggestions start fresh.
    mutating func noteOpened(_ mode: AppMode) {
        for kind in HomeRecommendation.Kind.allCases where kind.mode == mode {
            guard var entry = entries[kind.rawValue] else { continue }
            entry.ignoredVisits = 0
            entry.restingUntil = nil
            entry.skips = 0
            entries[kind.rawValue] = entry
        }
    }

    // MARK: Storage

    private static let key = "home.recommendationHistory"

    static func load(from defaults: UserDefaults = .standard) -> RecommendationHistory {
        guard let data = defaults.data(forKey: key),
              let history = try? JSONDecoder().decode(RecommendationHistory.self, from: data)
        else { return RecommendationHistory() }
        return history
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
