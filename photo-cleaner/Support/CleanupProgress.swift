import Foundation

/// Everything the app has freed so far: what its modes deleted, and what compression saved.
/// Moving media into the vault isn't cleaning and doesn't count.
nonisolated enum CleanupProgress {
    private static let key = "cleanupProgress.freedBytes"

    static var freedBytes: Int64 {
        Int64(UserDefaults.standard.integer(forKey: key))
    }

    static func record(_ bytes: Int64) {
        guard bytes > 0 else { return }
        UserDefaults.standard.set(Int(freedBytes + bytes), forKey: key)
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
