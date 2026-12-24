import Foundation

/// Everything the app has freed so far: what its modes deleted, and what compression saved.
/// Moving media into the vault isn't cleaning and doesn't count.
nonisolated enum CleanupProgress {
    /// Written last by `record`: views that watch it find the rest already up to date.
    static let key = "cleanupProgress.freedBytes"

    private static let cleanupsKey = "cleanupProgress.cleanups"
    private static let firstCleanupKey = "cleanupProgress.firstCleanup"

    static var freedBytes: Int64 { freedBytes(in: .standard) }

    static func freedBytes(in defaults: UserDefaults) -> Int64 {
        Int64(defaults.integer(forKey: key))
    }

    /// Cleanups and compressions that freed something, the onboarding try-out aside.
    static func cleanups(in defaults: UserDefaults) -> Int {
        defaults.integer(forKey: cleanupsKey)
    }

    static func firstCleanup(in defaults: UserDefaults) -> Date? {
        defaults.object(forKey: firstCleanupKey) as? Date
    }

    /// How the space was won: media deleted, or originals swapped for lighter copies.
    enum Source { case deletion, compression }

    static func record(
        _ bytes: Int64,
        files: Int = 0,
        source: Source = .deletion,
        in defaults: UserDefaults = .standard,
        now: Date = .now
    ) {
        guard bytes > 0 else { return }
        let before = freedBytes(in: defaults)
        CleanupStats.record(bytes, files: files, source: source, freedBefore: before, in: defaults, now: now)
        if defaults.bool(forKey: OnboardingView.completedKey) {
            defaults.set(cleanups(in: defaults) + 1, forKey: cleanupsKey)
            if firstCleanup(in: defaults) == nil { defaults.set(now, forKey: firstCleanupKey) }
        }
        defaults.set(Int(before + bytes), forKey: key)
    }
}

/// Home's header: what's still worth freeing and how far the cleanup has come.
struct CleanupStanding: Equatable {
    /// The library estimate — the same figure the onboarding report gave.
    let reclaimable: Int64
    /// `CleanupProgress.freedBytes` when measured.
    let freed: Int64
    /// Home is suggesting a cleanup right below: «Всё чисто» would argue with it.
    var hasSuggestion = false

    /// Nothing left worth a word.
    var isClean: Bool {
        reclaimable < LibraryCleanupEstimate.worthMentioning && !(hasSuggestion && reclaimable > 0)
    }

    /// Share of «freed + still to free» that's already done; full once it's clean.
    var progress: Double {
        if isClean { return 1 }
        let total = reclaimable + freed
        return total > 0 ? Double(freed) / Double(total) : 0
    }

    /// A round figure, since it's an estimate: 338 МБ → «340 МБ», 2,43 ГБ → «2,4 ГБ», 12,6 ГБ → «13 ГБ».
    var reclaimableFormatted: String {
        DS.Format.bytes(Self.rounded(reclaimable))
    }

    /// From 100 МБ to 1 ГБ the formatter gives whole megabytes; those are rounded to tens.
    /// The paywall rounds the same way.
    static func rounded(_ bytes: Int64) -> Int64 {
        guard (100_000_000..<1_000_000_000).contains(bytes) else { return bytes }
        return (bytes + 5_000_000) / 10_000_000 * 10_000_000
    }
    var percent: String { "\(Int((progress * 100).rounded()))%" }
}
