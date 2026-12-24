import SwiftUI

/// Ten steps of freed space, from a feather to outer space: the more is gone, the higher it flies.
/// The badges are SVGs in `Assets.xcassets/Achievements`; their shape grows with the rank —
/// circle, hexagon, seal, and a gold star for the last one.
nonisolated enum Achievement: String, CaseIterable, Identifiable {
    case feather, plane, kite, balloon, mountain, cloud, rocket, moon, planet, infinity

    var id: String { rawValue }

    /// Freed space it takes.
    var bytes: Int64 {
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
        }
    }

    static func unlocked(at freed: Int64) -> [Achievement] {
        allCases.filter { $0.bytes <= freed }
    }

    /// The closest one still ahead; `nil` once all are earned.
    static func next(after freed: Int64) -> Achievement? {
        allCases.first { $0.bytes > freed }
    }

    /// 0…1.
    func progress(at freed: Int64) -> Double {
        min(1, max(0, Double(freed) / Double(bytes)))
    }

    // MARK: Celebrated

    /// How many the person has already been congratulated on.
    private static let celebratedKey = "achievements.celebrated"

    static func celebratedCount(in defaults: UserDefaults = .standard) -> Int {
        defaults.integer(forKey: celebratedKey)
    }

    static func markCelebrated(_ count: Int, in defaults: UserDefaults = .standard) {
        defaults.set(count, forKey: celebratedKey)
    }
}

@MainActor
extension Achievement {
    var image: ImageResource {
        switch self {
        case .feather: .achievementFeather
        case .plane: .achievementPlane
        case .kite: .achievementKite
        case .balloon: .achievementBalloon
        case .mountain: .achievementMountain
        case .cloud: .achievementCloud
        case .rocket: .achievementRocket
        case .moon: .achievementMoon
        case .planet: .achievementPlanet
        case .infinity: .achievementInfinity
        }
    }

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
        }
    }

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
        }
    }

    /// A round figure without decimals: «500 МБ», «3 ГБ».
    var bytesText: String {
        let isGigabytes = bytes >= 1_000_000_000
        let number = (bytes / (isGigabytes ? 1_000_000_000 : 1_000_000)).formatted(.number.locale(DS.Format.locale))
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
        Image(achievement.image)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .saturation(isUnlocked ? 1 : 0)
            .opacity(isUnlocked ? 1 : 0.35)
            .accessibilityHidden(true)
    }
}
