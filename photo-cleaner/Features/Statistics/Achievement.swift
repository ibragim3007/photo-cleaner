import SwiftUI

/// Everything there is to earn, track by track: each track counts one thing, and its
/// achievements are steps along it. The badges are SVGs in `Assets.xcassets/Achievements`,
/// named after the case; their shape grows with the rank — circle, hexagon, seal, and a gold
/// star for the two that take the longest.
nonisolated enum Achievement: String, CaseIterable, Identifiable {
    // Freed space, from a feather to outer space: the more is gone, the higher it flies.
    case feather, plane, kite, balloon, mountain, cloud, rocket, moon, planet, infinity
    // Days in a row.
    case spark, week, campfire, sunrise, dumbbell, crown
    // Modes opened, and compressing from the share sheet in Photos.
    case magnifier, compass, mosaic, shortcut
    // Photos put into albums.
    case stack, frame, shelf
    // Photos shared.
    case bubble, circle, megaphone
    // Tournaments played.
    case duel, medal, trophy
    // Photos hidden in the vault.
    case padlock, key, safe

    var id: String { rawValue }

    /// What is counted.
    enum Track: CaseIterable {
        case space, streak, modes, fromPhotos, albums, sharing, tournament, vault
    }

    var track: Track {
        switch self {
        case .feather, .plane, .kite, .balloon, .mountain, .cloud, .rocket, .moon, .planet, .infinity: .space
        case .spark, .week, .campfire, .sunrise, .dumbbell, .crown: .streak
        case .magnifier, .compass, .mosaic: .modes
        case .shortcut: .fromPhotos
        case .stack, .frame, .shelf: .albums
        case .bubble, .circle, .megaphone: .sharing
        case .duel, .medal, .trophy: .tournament
        case .padlock, .key, .safe: .vault
        }
    }

    /// How much of its track it takes: bytes for the space, a count for the rest.
    var goal: Int64 {
        switch self {
        case .feather: 100_000_000
        case .plane: 500_000_000
        case .kite: 1_000_000_000
        case .balloon: 3_000_000_000
        case .mountain: 5_000_000_000
        case .cloud: 10_000_000_000
        case .rocket: 25_000_000_000
        case .moon: 50_000_000_000
        case .planet: 100_000_000_000
        case .infinity: 250_000_000_000

        case .spark: 3
        case .week: 7
        case .campfire: 14
        case .sunrise: 30
        case .dumbbell: 60
        case .crown: 100

        case .magnifier: 3
        case .compass: 5
        // Every `AppMode`; a test keeps them in step.
        case .mosaic: 8
        case .shortcut: 1

        case .stack: 10
        case .frame: 50
        case .shelf: 200

        case .bubble: 1
        case .circle: 10
        case .megaphone: 50

        case .duel: 1
        case .medal: 10
        case .trophy: 30

        case .padlock: 10
        case .key: 50
        case .safe: 200
        }
    }

    static func all(in track: Track) -> [Achievement] {
        allCases.filter { $0.track == track }
    }

    // MARK: Dates

    /// `Achievement.rawValue` → date.
    private static let achievedKey = "cleanupStats.achieved"

    /// Dates whatever the track passed on its way from one value to another.
    static func date(_ track: Track, from before: Int64, to after: Int64, in defaults: UserDefaults, now: Date) {
        let reached = all(in: track).filter { $0.goal > before && $0.goal <= after }
        setDate(now, for: reached, in: defaults)
    }

    static func date(_ track: Track, from before: Int, to after: Int, in defaults: UserDefaults, now: Date) {
        date(track, from: Int64(before), to: Int64(after), in: defaults, now: now)
    }

    /// The share extension only counts; its achievements are dated once the app sees them.
    static func dateShared(_ progress: AchievementProgress, in defaults: UserDefaults = .standard, now: Date = .now) {
        let reached = (all(in: .vault) + all(in: .fromPhotos)).filter {
            progress.isUnlocked($0) && $0.date(in: defaults) == nil
        }
        setDate(now, for: reached, in: defaults)
    }

    private static func setDate(_ date: Date, for reached: [Achievement], in defaults: UserDefaults) {
        guard !reached.isEmpty else { return }
        var dates = defaults.dictionary(forKey: achievedKey) ?? [:]
        for achievement in reached { dates[achievement.rawValue] = date }
        defaults.set(dates, forKey: achievedKey)
    }

    /// `nil` when it was reached before dates were kept.
    func date(in defaults: UserDefaults = .standard) -> Date? {
        defaults.dictionary(forKey: Self.achievedKey)?[rawValue] as? Date
    }

    // MARK: Celebrated

    private static let celebratedKey = "achievements.celebratedIDs"
    /// How many, from when freed space had the only achievements.
    private static let celebratedCountKey = "achievements.celebrated"

    /// What the person has already been congratulated on.
    static func celebrated(in defaults: UserDefaults = .standard) -> Set<Achievement> {
        if let ids = defaults.stringArray(forKey: celebratedKey) {
            return Set(ids.compactMap(Achievement.init(rawValue:)))
        }
        return Set(all(in: .space).prefix(defaults.integer(forKey: celebratedCountKey)))
    }

    static func markCelebrated(_ achievements: Set<Achievement>, in defaults: UserDefaults = .standard) {
        defaults.set(achievements.map(\.rawValue).sorted(), forKey: celebratedKey)
    }
}

// MARK: - Sections

/// How the achievements are laid out: one card per thing people do.
nonisolated enum AchievementSection: CaseIterable, Identifiable {
    case space, streak, explore, albums, sharing, tournament, vault

    var id: Self { self }

    var tracks: [Achievement.Track] {
        switch self {
        case .space: [.space]
        case .streak: [.streak]
        case .explore: [.modes, .fromPhotos]
        case .albums: [.albums]
        case .sharing: [.sharing]
        case .tournament: [.tournament]
        case .vault: [.vault]
        }
    }

    var achievements: [Achievement] { tracks.flatMap(Achievement.all(in:)) }

    /// A vault hidden from Home isn't given away by its achievements either.
    static func shown(isVaultHidden: Bool) -> [AchievementSection] {
        allCases.filter { $0 != .vault || !isVaultHidden }
    }
}

@MainActor
extension AchievementSection {
    var title: String {
        switch self {
        case .space: String(localized: "Space freed")
        case .streak: String(localized: "Days in a Row")
        case .explore: String(localized: "Exploring the App")
        case .albums: String(localized: "Sorting into Albums")
        case .sharing: String(localized: "Sharing Photos")
        case .tournament: String(localized: "Photo Tournament")
        case .vault: String(localized: "Hiding in the Vault")
        }
    }
}

// MARK: - Words

@MainActor
extension Achievement {
    var title: String {
        switch self {
        case .feather: String(localized: "Light as a Feather")
        case .plane: String(localized: "First Flight")
        case .kite: String(localized: "Fair Wind")
        case .balloon: String(localized: "Up and Away")
        case .mountain: String(localized: "On Top")
        case .cloud: String(localized: "Cloud Nine")
        case .rocket: String(localized: "Liftoff")
        case .moon: String(localized: "Moonwalk")
        case .planet: String(localized: "In Orbit")
        case .infinity: String(localized: "Endless Space")

        case .spark: String(localized: "First Spark")
        case .week: String(localized: "Full Week")
        case .campfire: String(localized: "On Fire")
        case .sunrise: String(localized: "Thirty Sunrises")
        case .dumbbell: String(localized: "Iron Will")
        case .crown: String(localized: "Hundred Club")

        case .magnifier: String(localized: "Curious")
        case .compass: String(localized: "Explorer")
        case .mosaic: String(localized: "Full Set")
        case .shortcut: String(localized: "Shortcut")

        case .stack: String(localized: "Neat Stack")
        case .frame: String(localized: "Curator")
        case .shelf: String(localized: "Archivist")

        case .bubble: String(localized: "Look at This!")
        case .circle: String(localized: "Good Company")
        case .megaphone: String(localized: "To the World")

        case .duel: String(localized: "First Duel")
        case .medal: String(localized: "Contender")
        case .trophy: String(localized: "Champion")

        case .padlock: String(localized: "Secret Keeper")
        case .key: String(localized: "Lock and Key")
        case .safe: String(localized: "Top Secret")
        }
    }

    /// The words of praise once it's earned.
    var detail: String {
        switch self {
        case .feather: String(localized: "The first clutter is gone, and your iPhone already feels lighter.")
        case .plane: String(localized: "Half a gigabyte gone. You're off the ground!")
        case .kite: String(localized: "A whole gigabyte. Now the wind is at your back.")
        case .balloon: String(localized: "Room for a whole vacation in photos.")
        case .mountain: String(localized: "As much as the entire free iCloud plan.")
        case .cloud: String(localized: "Ten gigabytes gone. Pure lightness.")
        case .rocket: String(localized: "Clutter can't keep up with you anymore.")
        case .moon: String(localized: "One small swipe for you, one giant leap for your storage.")
        case .planet: String(localized: "A hundred gigabytes. That's most of a 128 GB iPhone.")
        case .infinity: String(localized: "A quarter of a terabyte. There's nowhere higher to go.")

        case .spark: String(localized: "Three days in a row. The fire has caught.")
        case .week: String(localized: "Seven days without a miss.")
        case .campfire: String(localized: "Two weeks in a row. Nothing can put you out.")
        case .sunrise: String(localized: "A whole month, every single day.")
        case .dumbbell: String(localized: "Sixty days in a row. That's character.")
        case .crown: String(localized: "A hundred days in a row. Few people get here.")

        case .magnifier: String(localized: "Three modes tried. There's more to see.")
        case .compass: String(localized: "Five modes behind you. You know your way around.")
        case .mosaic: String(localized: "You've tried every mode in the app.")
        case .shortcut: String(localized: "You compressed right from Photos, without opening the app.")

        case .stack: String(localized: "The first ten are where they belong.")
        case .frame: String(localized: "Fifty photos sorted. Your library is turning into a gallery.")
        case .shelf: String(localized: "Two hundred photos sorted. Now you can find anything.")

        case .bubble: String(localized: "Good shots are meant to be seen.")
        case .circle: String(localized: "Ten photos shared. Your friends are in the picture.")
        case .megaphone: String(localized: "Fifty photos shared. You're a media outlet now.")

        case .duel: String(localized: "The first winner has been chosen.")
        case .medal: String(localized: "Ten tournaments. You have an eye for a good shot.")
        case .trophy: String(localized: "Thirty tournaments. The best shots all know you.")

        case .padlock: String(localized: "The first ten secrets are safe.")
        case .key: String(localized: "Fifty files under lock, and only you have the key.")
        case .safe: String(localized: "Two hundred files that nobody else will see.")
        }
    }

    /// The figure under the badge: «500 МБ», «7 дней», «10 фото».
    var goalText: String {
        switch self {
        case .mosaic: String(localized: "All modes")
        case .shortcut: String(localized: "Compress from Photos")
        default: amount
        }
    }

    private var amount: String {
        let count = Int(goal)
        switch track {
        case .space: return bytesText
        case .streak: return String(localized: "\(count)\u{00A0}days")
        case .modes, .fromPhotos: return String(localized: "\(count) modes", comment: "Achievement: how many modes of the app to try")
        case .albums, .sharing: return String(localized: "\(count) photos")
        case .tournament: return String(localized: "\(count) tournaments")
        case .vault: return String(localized: "\(count) files")
        }
    }

    /// What to do to earn it.
    var howTo: String {
        let count = Int(goal)
        switch self {
        case .mosaic: return String(localized: "Open every mode in the app")
        default: break
        }
        switch track {
        case .space: return String(localized: "Free up \(bytesText) to earn it")
        case .streak: return String(localized: "Open the app \(count) days in a row")
        case .modes: return String(localized: "Open \(count) different modes on the Home screen")
        case .fromPhotos: return String(localized: "In the Photos app, tap Share on a photo or video, choose CleanMe and compress it")
        case .albums: return String(localized: "Add \(count) photos or videos to albums while swiping")
        case .sharing: return String(localized: "Share \(count) photos or videos from the app")
        case .tournament: return String(localized: "Finish \(count) photo tournaments: a series or a cup")
        case .vault: return String(localized: "Hide \(count) photos or videos in your vault")
        }
    }

    /// How far it is: «Ещё 320 МБ» for the space, «7 / 10 фото» for the rest.
    func standing(in progress: AchievementProgress) -> String {
        let reached = progress.reached(self)
        return switch track {
        case .space: String(localized: "\(DS.Format.bytes(goal - reached)) to go")
        // Done or not: nothing to count.
        case .fromPhotos: goalText
        default: "\(reached.formatted(.number.locale(DS.Format.locale))) / \(amount)"
        }
    }

    /// A round figure without decimals: «500 МБ», «3 ГБ».
    private var bytesText: String {
        let isGigabytes = goal >= 1_000_000_000
        let number = (goal / (isGigabytes ? 1_000_000_000 : 1_000_000)).formatted(.number.locale(DS.Format.locale))
        return isGigabytes
            ? String(localized: "\(number) GB", comment: "File size in gigabytes")
            : String(localized: "\(number) MB", comment: "File size in megabytes")
    }
}

/// The badge itself: in color once earned, a grey imprint before that.
struct AchievementBadge: View {
    let achievement: Achievement
    let isUnlocked: Bool
    var size: CGFloat = 88

    var body: some View {
        Image("achievement-\(achievement.rawValue)")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .saturation(isUnlocked ? 1 : 0)
            .opacity(isUnlocked ? 1 : 0.35)
            .accessibilityHidden(true)
    }
}
