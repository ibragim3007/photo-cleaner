import Foundation

/// What people do in the app besides freeing space: the counters behind the achievements.
/// Each change also dates the achievements it reached.
nonisolated enum ActivityLog {
    private static let modesKey = "activity.modes"
    private static let lastVisitKey = "activity.lastVisit"
    private static let streakKey = "activity.streak"
    private static let bestStreakKey = "activity.bestStreak"
    private static let albumsKey = "activity.albums"
    private static let sharedKey = "activity.shared"
    private static let tournamentsKey = "activity.tournaments"

    // MARK: Days in a row

    /// The app is in front of the person. The first time in a day adds to the streak.
    static func visited(in defaults: UserDefaults = .standard, now: Date = .now, calendar: Calendar = .current) {
        guard let last = defaults.object(forKey: lastVisitKey) as? Date else {
            setStreak(1, in: defaults, now: now)
            return
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case 0: return
        case 1: setStreak(streak(in: defaults) + 1, in: defaults, now: now)
        // The clock went back: a flight west or a changed date. The streak isn't to blame.
        case ..<0: defaults.set(now, forKey: lastVisitKey)
        default: setStreak(1, in: defaults, now: now)
        }
    }

    private static func setStreak(_ days: Int, in defaults: UserDefaults, now: Date) {
        defaults.set(now, forKey: lastVisitKey)
        defaults.set(days, forKey: streakKey)
        let best = bestStreak(in: defaults)
        guard days > best else { return }
        defaults.set(days, forKey: bestStreakKey)
        Achievement.date(.streak, from: best, to: days, in: defaults, now: now)
    }

    /// Days in a row the app was opened, up to the last visit.
    static func streak(in defaults: UserDefaults = .standard) -> Int { defaults.integer(forKey: streakKey) }
    /// The longest one: what's earned stays earned after a missed day.
    static func bestStreak(in defaults: UserDefaults = .standard) -> Int { defaults.integer(forKey: bestStreakKey) }

    // MARK: Modes

    static func opened(_ mode: String, in defaults: UserDefaults = .standard, now: Date = .now) {
        var modes = defaults.stringArray(forKey: modesKey) ?? []
        guard !modes.contains(mode) else { return }
        modes.append(mode)
        defaults.set(modes, forKey: modesKey)
        Achievement.date(.modes, from: modes.count - 1, to: modes.count, in: defaults, now: now)
    }

    static func openedModes(in defaults: UserDefaults = .standard) -> Int {
        defaults.stringArray(forKey: modesKey)?.count ?? 0
    }

    // MARK: Counters

    /// Photos and videos put into albums; `-1` when it's undone.
    static func filedInAlbum(_ count: Int = 1, in defaults: UserDefaults = .standard, now: Date = .now) {
        add(count, to: albumsKey, track: .albums, in: defaults, now: now)
    }

    static func shared(_ count: Int = 1, in defaults: UserDefaults = .standard, now: Date = .now) {
        add(count, to: sharedKey, track: .sharing, in: defaults, now: now)
    }

    /// Series and cups played to the winner; `-1` when the deciding answer is taken back.
    static func playedTournament(_ count: Int = 1, in defaults: UserDefaults = .standard, now: Date = .now) {
        add(count, to: tournamentsKey, track: .tournament, in: defaults, now: now)
    }

    static func filedInAlbums(in defaults: UserDefaults = .standard) -> Int { defaults.integer(forKey: albumsKey) }
    static func sharedFiles(in defaults: UserDefaults = .standard) -> Int { defaults.integer(forKey: sharedKey) }
    static func tournaments(in defaults: UserDefaults = .standard) -> Int { defaults.integer(forKey: tournamentsKey) }

    private static func add(_ count: Int, to key: String, track: Achievement.Track, in defaults: UserDefaults, now: Date) {
        let before = defaults.integer(forKey: key)
        let after = max(0, before + count)
        defaults.set(after, forKey: key)
        Achievement.date(track, from: before, to: after, in: defaults, now: now)
    }

    // MARK: Before the counters

    private static let seededKey = "activity.seeded"

    /// The first launch with these counters: what can still be told from the past counts too.
    static func seedOnce(
        streak: Int, hiddenInVault: Int, tournaments: Int,
        in defaults: UserDefaults = .standard, shared: UserDefaults = VaultShared.defaults, now: Date = .now
    ) {
        guard !defaults.bool(forKey: seededKey) else { return }
        defaults.set(true, forKey: seededKey)
        if streak > self.streak(in: defaults) { setStreak(streak, in: defaults, now: now) }
        if hiddenInVault > SharedActivity.hiddenInVault(in: shared) {
            SharedActivity.recordHidden(hiddenInVault - SharedActivity.hiddenInVault(in: shared), in: shared)
        }
        if tournaments > 0 { playedTournament(tournaments, in: defaults, now: now) }
    }
}

/// Where every achievement track stands.
nonisolated struct AchievementProgress: Equatable {
    /// What has been reached, for good.
    var values: [Achievement.Track: Int64] = [:]
    /// Days in a row right now, shown on the way to the next streak achievement.
    var currentStreak: Int64 = 0

    static func read(from defaults: UserDefaults = .standard, shared: UserDefaults = VaultShared.defaults) -> AchievementProgress {
        AchievementProgress(
            values: [
                .space: CleanupProgress.freedBytes(in: defaults),
                .streak: Int64(ActivityLog.bestStreak(in: defaults)),
                .modes: Int64(ActivityLog.openedModes(in: defaults)),
                .fromPhotos: Int64(SharedActivity.compressedFromPhotos(in: shared)),
                .albums: Int64(ActivityLog.filedInAlbums(in: defaults)),
                .sharing: Int64(ActivityLog.sharedFiles(in: defaults)),
                .tournament: Int64(ActivityLog.tournaments(in: defaults)),
                .vault: Int64(SharedActivity.hiddenInVault(in: shared)),
            ],
            currentStreak: Int64(ActivityLog.streak(in: defaults))
        )
    }

    func value(_ track: Achievement.Track) -> Int64 { values[track] ?? 0 }

    func isUnlocked(_ achievement: Achievement) -> Bool { value(achievement.track) >= achievement.goal }

    /// How far toward the achievement, never past it.
    func reached(_ achievement: Achievement) -> Int64 {
        let value = achievement.track == .streak && !isUnlocked(achievement) ? currentStreak : value(achievement.track)
        return min(value, achievement.goal)
    }

    /// 0…1.
    func fraction(_ achievement: Achievement) -> Double {
        max(0, Double(reached(achievement)) / Double(achievement.goal))
    }

    /// The closest one still ahead among `achievements` of one track; `nil` once all are earned.
    func next(in track: Achievement.Track) -> Achievement? {
        Achievement.all(in: track).first { !isUnlocked($0) }
    }

    /// The one that takes the least more to earn: the furthest along of every track's next.
    func nearest(among achievements: [Achievement]) -> Achievement? {
        let tracks = Achievement.Track.allCases.filter { track in achievements.contains { $0.track == track } }
        return tracks.compactMap(next(in:)).max { fraction($0) < fraction($1) }
    }
}
