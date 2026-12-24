import Foundation
import Photos

// MARK: - Library digest

/// What's worth cleaning right now, measured on the user's real library.
nonisolated struct LibraryDigest: @unchecked Sendable {
    /// Videos of 100 MB and up the user hasn't marked as kept.
    var heavyVideoCount = 0
    var heavyVideoBytes: Int64 = 0
    /// Screenshots older than a week that haven't been swiped yet.
    var oldScreenshots = 0
    var oldScreenshotBytes: Int64 = 0
    /// The newest of them — the first cards of that deck.
    var oldScreenshotSamples: [String] = []
    /// Photos (not screenshots) from the last 3 days — a trip or an event.
    var recentPhotos = 0
    /// Filled in on the main actor by the caller (`DeviceStorage` lives there).
    var storage: DeviceStorage?

    static let heavyVideoThreshold: Int64 = 100_000_000

    private var measuredAt = Date.distantPast
    private var expiresAt = Date.distantFuture
    private var heavyVideos: [String: Int64] = [:]
    /// Every old screenshot, newest first, sorted ones included.
    private var screenshots: [(id: String, bytes: Int64)] = []

    func isCurrent(at now: Date) -> Bool {
        measuredAt <= now && now < expiresAt
    }

    /// Apply swipes and Undo to the heavy videos and old screenshots without another PhotoKit pass.
    /// `sortedPhotos` are kept or already waiting to be deleted or compressed.
    func excluding(keptVideos: Set<String>, sortedPhotos: Set<String>) -> LibraryDigest {
        var result = self
        for (id, bytes) in heavyVideos where keptVideos.contains(id) {
            result.heavyVideoCount -= 1
            result.heavyVideoBytes -= bytes
        }
        result.countScreenshots(excluding: sortedPhotos)
        return result
    }

    private mutating func countScreenshots(excluding sorted: Set<String>) {
        let waiting = screenshots.filter { !sorted.contains($0.id) }
        oldScreenshots = waiting.count
        oldScreenshotBytes = waiting.reduce(0) { $0 + $1.bytes }
        oldScreenshotSamples = waiting.prefix(3).map(\.id)
    }

    /// Splits screenshots, newest first, at a week of age: the old ones count, and the oldest
    /// of the fresh ones sets when the digest goes stale.
    mutating func setScreenshots(_ shots: [(id: String, bytes: Int64, date: Date)], now: Date) {
        let cutoff = now.addingTimeInterval(-SwipePeriod.oldScreenshotAge)
        screenshots = shots.filter { $0.date < cutoff }.map { ($0.id, $0.bytes) }
        if let next = shots.last(where: { $0.date >= cutoff }) {
            // Just past the week, so the new pass already counts it as old.
            expiresAt = min(expiresAt, next.date.addingTimeInterval(SwipePeriod.oldScreenshotAge + 1))
        }
        countScreenshots(excluding: [])
    }

    static func make(now: Date = .now) -> LibraryDigest {
        var digest = LibraryDigest()
        digest.measuredAt = now

        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return digest }

        PHAsset.fetchAssets(with: .video, options: nil).enumerateObjects { asset, _, stop in
            if Task.isCancelled { stop.pointee = true; return }
            let bytes = AssetIndex.shared.bytes(of: asset)
            guard bytes >= heavyVideoThreshold else { return }
            digest.heavyVideos[asset.localIdentifier] = bytes
            digest.heavyVideoCount += 1
            digest.heavyVideoBytes += bytes
        }
        guard !Task.isCancelled else { return digest }

        let screenshotSubtype = PHAssetMediaSubtype.photoScreenshot.rawValue
        let shots = PHFetchOptions()
        shots.predicate = NSPredicate(
            format: "mediaType == %d AND (mediaSubtypes & %d) != 0",
            PHAssetMediaType.image.rawValue, screenshotSubtype
        )
        shots.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var screenshots: [(id: String, bytes: Int64, date: Date)] = []
        PHAsset.fetchAssets(with: shots).enumerateObjects { asset, _, stop in
            if Task.isCancelled { stop.pointee = true; return }
            guard let date = asset.creationDate else { return }
            screenshots.append((asset.localIdentifier, AssetIndex.shared.bytes(of: asset), date))
        }
        guard !Task.isCancelled else { return digest }
        digest.setScreenshots(screenshots, now: now)

        let recent = PHFetchOptions()
        recent.predicate = NSPredicate(
            format: "mediaType == %d AND (mediaSubtypes & %d) == 0 AND creationDate > %@",
            PHAssetMediaType.image.rawValue, screenshotSubtype, now.addingTimeInterval(-3 * 86_400) as NSDate
        )
        recent.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let photos = PHAsset.fetchAssets(with: recent)
        digest.recentPhotos = photos.count
        if let oldest = photos.firstObject?.creationDate {
            digest.expiresAt = min(digest.expiresAt, oldest.addingTimeInterval(3 * 86_400))
        }
        AssetIndex.shared.save()
        return digest
    }
}

// MARK: - «Recently Deleted» ledger

/// Deleting through PhotoKit only moves items to «Недавно удалённые»: the space comes back
/// after 30 days or when the user empties that album. We remember what we sent there,
/// so a reminder can say exactly how much is still waiting.
nonisolated enum RecentlyDeletedLedger {
    private struct Entry: Codable {
        let date: Date
        let bytes: Int64
    }

    private static let entriesKey = "recentlyDeleted.entries"
    /// Deletions up to this date were already covered by a reminder that fired.
    private static let remindedKey = "recentlyDeleted.remindedUpTo"
    private static let scheduledKey = "recentlyDeleted.scheduled"

    static func record(bytes: Int64, at date: Date = .now) {
        guard bytes > 0 else { return }
        var entries = load()
        entries.append(Entry(date: date, bytes: bytes))
        save(entries)
    }

    /// Bytes still sitting in «Недавно удалённые» that no reminder has covered yet.
    static func pending(now: Date = .now) -> (bytes: Int64, latest: Date)? {
        settleFiredReminder(now: now)
        let remindedUpTo = UserDefaults.standard.object(forKey: remindedKey) as? Date ?? .distantPast
        let cutoff = now.addingTimeInterval(-30 * 86_400)
        let open = load().filter { $0.date > remindedUpTo && $0.date > cutoff }
        guard let latest = open.map(\.date).max() else { return nil }
        return (open.reduce(0) { $0 + $1.bytes }, latest)
    }

    // MARK: Home notice

    /// The home card was closed (or the person went to clear the album) up to this date.
    private static let noticeHandledKey = "recentlyDeleted.noticeHandledUpTo"

    /// What the home card explains: everything sent to «Недавно удалённые» in the last 30 days
    /// since the card was last closed. `oldest` tells when the system starts emptying it by itself.
    static func waitingForNotice(now: Date = .now) -> (bytes: Int64, oldest: Date)? {
        let handledUpTo = UserDefaults.standard.object(forKey: noticeHandledKey) as? Date ?? .distantPast
        let cutoff = now.addingTimeInterval(-30 * 86_400)
        let open = load().filter { $0.date > handledUpTo && $0.date > cutoff }
        guard let oldest = open.map(\.date).min() else { return nil }
        return (open.reduce(0) { $0 + $1.bytes }, oldest)
    }

    /// Hides the home card until something new is deleted.
    static func markNoticeHandled(now: Date = .now) {
        UserDefaults.standard.set(now, forKey: noticeHandledKey)
    }

    /// A reminder for deletions up to `coversUpTo` is set for `fireDate`.
    static func noteScheduled(coversUpTo: Date, fireDate: Date) {
        UserDefaults.standard.set([coversUpTo, fireDate], forKey: scheduledKey)
    }

    /// Once a scheduled reminder's time has passed, its deletions count as reminded.
    private static func settleFiredReminder(now: Date) {
        guard let pair = UserDefaults.standard.array(forKey: scheduledKey) as? [Date], pair.count == 2,
              pair[1] <= now else { return }
        UserDefaults.standard.set(pair[0], forKey: remindedKey)
        UserDefaults.standard.removeObject(forKey: scheduledKey)
        // Old entries are no longer useful.
        save(load().filter { $0.date > now.addingTimeInterval(-30 * 86_400) })
    }

    private static func load() -> [Entry] {
        guard let data = UserDefaults.standard.data(forKey: entriesKey) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private static func save(_ entries: [Entry]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: entriesKey)
    }
}

// MARK: - Tips

/// One notification worth sending: real numbers, one clear next step.
struct CleanupTip: Identifiable {
    enum Kind: String {
        case recentlyDeleted, lowStorage, heavyVideos, freshPhotos, screenshots
    }

    let kind: Kind
    let title: String
    let body: String
    /// Screen the tap opens; nil opens the home screen.
    let mode: AppMode?
    let fireDate: Date

    var id: Kind { kind }

    /// Most useful first. At most `limit`, so the user never gets a pile of them.
    static func make(
        from digest: LibraryDigest,
        deleted: (bytes: Int64, latest: Date)?,
        now: Date = .now,
        limit: Int = 2
    ) -> [CleanupTip] {
        var tips: [CleanupTip] = []
        let calendar = Calendar.current

        func at(days: Int, hour: Int, minute: Int = 0, from base: Date = now) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: base) ?? base
            let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
            return date > now ? date : (calendar.date(byAdding: .day, value: 1, to: date) ?? date)
        }

        if let deleted, deleted.bytes >= 50_000_000 {
            tips.append(CleanupTip(
                kind: .recentlyDeleted,
                title: String(localized: "\(DS.Format.bytes(deleted.bytes)) not freed up yet"),
                body: String(localized: "They're waiting in Recently Deleted. Photos → Collections → Recently Deleted → Delete All"),
                mode: nil,
                fireDate: at(days: 1, hour: 20, from: deleted.latest)
            ))
        }

        if let storage = digest.storage, storage.isLow {
            // HEVC 4K at 30 fps is about 170 MB a minute — a number people can feel.
            let minutes = max(1, Int(storage.free / 170_000_000))
            tips.append(CleanupTip(
                kind: .lowStorage,
                title: String(localized: "Only \(storage.freeFormatted) left"),
                body: String(localized: "That's about \(minutes)\u{00A0}min of 4K\u{00A0}video. Free up space before your camera stops recording?"),
                mode: .swipeVideos,
                fireDate: at(days: 1, hour: 10)
            ))
        }

        if digest.heavyVideoBytes >= 300_000_000 {
            let count = digest.heavyVideoCount
            tips.append(CleanupTip(
                kind: .heavyVideos,
                title: String(localized: "You can free up \(DS.Format.bytes(digest.heavyVideoBytes))"),
                body: count == 1
                    ? String(localized: "One video takes up more space than anything else. Do you still need it?")
                    : String(localized: "\(count)\u{00A0}videos take up the most space. Sort them in a minute"),
                mode: .swipeVideos,
                fireDate: at(days: 2, hour: 19, minute: 30)
            ))
        }

        if digest.recentPhotos >= 60 {
            let count = digest.recentPhotos
            tips.append(CleanupTip(
                kind: .freshPhotos,
                title: String(localized: "\(count)\u{00A0}new photos in a couple of days"),
                body: String(localized: "There are probably bursts of similar shots. Keep the best and trash the rest"),
                mode: .similarPhotos,
                fireDate: at(days: 1, hour: 20)
            ))
        }

        if digest.oldScreenshots >= 15 {
            let count = digest.oldScreenshots
            tips.append(CleanupTip(
                kind: .screenshots,
                title: String(localized: "\(count)\u{00A0}old screenshots"),
                body: String(localized: "\(DS.Format.bytes(digest.oldScreenshotBytes)) of stuff you usually need only once. Sort them with swipes"),
                mode: .swipePhotos,
                fireDate: at(days: 3, hour: 11)
            ))
        }

        return Array(tips.prefix(limit))
    }
}
