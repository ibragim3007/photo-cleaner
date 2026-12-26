import Foundation

/// The story behind `CleanupProgress.freedBytes`: when the space was freed and by what. The details are kept since the statistics screen
/// appeared, so on older installs they add up to less than the total.
nonisolated struct CleanupStats: Equatable {
    struct Month: Equatable {
        let year: Int
        /// 1…12.
        let month: Int
        let bytes: Int64
    }

    var freed: Int64 = 0
    var cleanups = 0
    var deletedFiles = 0
    var compressionSaved: Int64 = 0
    var biggest: Int64 = 0
    /// Months with anything freed, latest first.
    var months: [Month] = []

    private static let filesKey = "cleanupStats.files"
    private static let compressionKey = "cleanupStats.compression"
    private static let biggestKey = "cleanupStats.biggest"
    /// "202612" → bytes.
    private static let monthsKey = "cleanupStats.months"

    static func read(from defaults: UserDefaults = .standard) -> CleanupStats {
        CleanupStats(
            freed: CleanupProgress.freedBytes(in: defaults),
            cleanups: CleanupProgress.cleanups(in: defaults),
            deletedFiles: defaults.integer(forKey: filesKey),
            compressionSaved: Int64(defaults.integer(forKey: compressionKey)),
            biggest: Int64(defaults.integer(forKey: biggestKey)),
            months: savedMonths(in: defaults)
                .compactMap { key, bytes in
                    Int(key).map { Month(year: $0 / 100, month: $0 % 100, bytes: Int64(bytes)) }
                }
                .sorted { ($0.year, $0.month) > ($1.year, $1.month) }
        )
    }

    /// Called by `CleanupProgress.record`, never on its own: the total lives there.
    static func record(
        _ bytes: Int64,
        files: Int,
        source: CleanupProgress.Source,
        freedBefore: Int64,
        in defaults: UserDefaults,
        now: Date
    ) {
        switch source {
        case .deletion: defaults.set(defaults.integer(forKey: filesKey) + files, forKey: filesKey)
        case .compression: defaults.set(defaults.integer(forKey: compressionKey) + Int(bytes), forKey: compressionKey)
        }
        defaults.set(max(defaults.integer(forKey: biggestKey), Int(bytes)), forKey: biggestKey)

        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
        var months = savedMonths(in: defaults)
        months["\((parts.year ?? 0) * 100 + (parts.month ?? 0))", default: 0] += Int(bytes)
        defaults.set(months, forKey: monthsKey)

        Achievement.date(.space, from: freedBefore, to: freedBefore + bytes, in: defaults, now: now)
    }

    private static func savedMonths(in defaults: UserDefaults) -> [String: Int] {
        defaults.dictionary(forKey: monthsKey) as? [String: Int] ?? [:]
    }
}
