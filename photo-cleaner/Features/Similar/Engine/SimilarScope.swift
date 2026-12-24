import Foundation
import Photos

/// Which photos a «Похожие» scan looks at closely: a recent stretch, everything since
/// a year, or the whole library. Big libraries start small so the phone doesn't spend
/// a quarter of an hour (and a lot of heat) on the first scan.
///
/// The scope only limits the heavy work — thumbnails and Vision. Photos outside it that an
/// earlier scan already fingerprinted still take part in matching, so a new photo finds
/// its old copy for free.
nonisolated enum SimilarScope: Hashable, Codable, Sendable {
    /// A rolling window ending now.
    case recent(months: Int)
    /// From 1 January of `year` to now.
    case since(year: Int)
    case all

    /// What the picker offers.
    static let choices: [SimilarScope] = [.recent(months: 3), .recent(months: 12), .all]

    /// Libraries with more photos than this get the picker before their first scan.
    static let promptThreshold = 3_000

    /// First moment the scope covers; `nil` for the whole library (undated photos too).
    func start(now: Date = .now, calendar: Calendar = .current) -> Date? {
        switch self {
        case .all:
            nil
        case let .recent(months):
            calendar.date(byAdding: .month, value: -months, to: now)
        case let .since(year):
            calendar.date(from: DateComponents(year: year, month: 1, day: 1))
        }
    }
}

@MainActor
extension SimilarScope {
    /// "Последние 3 месяца", "С 2024 года", "Вся медиатека".
    var title: String {
        switch self {
        case .recent(months: 12): String(localized: "Last Year")
        case let .recent(months): String(localized: "Last \(months) Months")
        case let .since(year): String(localized: "Since \(String(year))")
        case .all: String(localized: "Whole Library")
        }
    }

    /// Fits under the navigation title: "3 месяца", "Год", "С 2024", "Все фото".
    var shortTitle: String {
        switch self {
        case .recent(months: 12): String(localized: "Year", comment: "Short scope title")
        case let .recent(months): String(localized: "\(months) months", comment: "Short scope title")
        case let .since(year): String(localized: "From \(String(year))", comment: "Short scope title")
        case .all: String(localized: "All Photos")
        }
    }

    /// Ends a sentence: "…за последние 3 месяца", "…с 2024 года", "" for the whole library.
    var phrase: String {
        switch self {
        case .recent(months: 12): String(localized: "from the last year")
        case let .recent(months): String(localized: "from the last \(months) months")
        case let .since(year): String(localized: "since \(String(year))")
        case .all: ""
        }
    }
}

// MARK: - Choice

/// A scope with what scanning it would cost — for the picker and the «Проверить ещё» card.
nonisolated struct SimilarScopeOption: Identifiable, Hashable, Sendable {
    let scope: SimilarScope
    /// Photos the scope covers.
    let photos: Int
    /// Photos no earlier scan has looked at — what the time estimate is for.
    let newPhotos: Int
    /// For «Проверить ещё»: the stretch it adds to the current scope.
    var added: Stretch?

    /// Photos a wider scope brings in.
    enum Stretch: Hashable, Sendable {
        /// The whole year.
        case year(Int)
        /// January up to and including `through`.
        case months(year: Int, through: Int)
        /// Photos without a date.
        case undated
    }

    var id: SimilarScope { scope }

    /// "≈ 4 мин", "меньше минуты".
    var duration: String { SimilarScanPace.estimate(photos: newPhotos) }
}

@MainActor
extension SimilarScopeOption {
    /// "2024 год", "Январь – август 2026", "Январь 2026", "Фото без даты".
    var addedTitle: String? {
        switch added {
        case nil: nil
        case let .year(year): String(localized: "Year \(String(year))")
        case let .months(year, 1): "\(DS.Format.monthName(1)) \(year)"
        case let .months(year, through): "\(DS.Format.monthName(1)) – \(DS.Format.monthName(through).lowercased()) \(year)"
        case .undated: String(localized: "Undated Photos")
        }
    }
}

// MARK: - Library counts

/// Cheap PhotoKit counts — no assets are loaded, only `PHFetchResult.count`.
nonisolated enum SimilarLibrary {
    /// Images but screenshots (the scan skips them) taken in `from ..< to`; `nil` bounds are open.
    static func count(from start: Date? = nil, to end: Date? = nil) -> Int {
        var predicates = [NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)]
        if let start { predicates.append(NSPredicate(format: "creationDate >= %@", start as NSDate)) }
        if let end { predicates.append(NSPredicate(format: "creationDate < %@", end as NSDate)) }
        func count(_ predicates: [NSPredicate]) -> Int {
            let options = PHFetchOptions()
            options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
            options.includeAllBurstAssets = true
            return PHAsset.fetchAssets(with: options).count
        }
        // Subtracted, because `(mediaSubtypes & bit) == 0` also drops every photo without a subtype.
        let screenshots = NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        return max(0, count(predicates) - count(predicates + [screenshots]))
    }

    /// Date of the newest image, screenshots aside, taken before `date`.
    static func newestDate(before date: Date) -> Date? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "mediaType == %d AND creationDate < %@", PHAssetMediaType.image.rawValue, date as NSDate
        )
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var newest: Date?
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, stop in
            guard !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            newest = asset.creationDate
            stop.pointee = true
        }
        return newest
    }

    /// Photos `scope` covers that no finished scan has reached yet.
    static func newPhotos(in scope: SimilarScope, covered: Date?) -> Int {
        let start = scope.start()
        guard let covered else { return count(from: start) }
        if covered == .distantPast { return 0 }
        guard let start else { return count(to: covered) }
        return start < covered ? count(from: start, to: covered) : 0
    }

    static func option(for scope: SimilarScope, covered: Date?) -> SimilarScopeOption {
        SimilarScopeOption(
            scope: scope,
            photos: count(from: scope.start()),
            newPhotos: newPhotos(in: scope, covered: covered)
        )
    }

    /// The next stretch back in time after `scope`: the year of the newest photo older than it
    /// (or the undated rest). `nil` once the scope already holds every photo.
    static func next(after scope: SimilarScope, covered: Date?, calendar: Calendar = .current) -> SimilarScopeOption? {
        guard let start = scope.start() else { return nil }
        guard let older = newestDate(before: start) else {
            // Only undated photos are left, if any — the whole library picks them up.
            let rest = count() - count(from: start)
            guard rest > 0 else { return nil }
            var option = self.option(for: .all, covered: covered)
            option.added = .undated
            return option
        }

        let year = calendar.component(.year, from: older)
        let next = SimilarScope.since(year: year)
        let wider = option(for: next, covered: covered)
        // The stretch from 1 January up to where the current scope begins.
        let lastDay = start.addingTimeInterval(-1)
        let lastMonth = calendar.component(.month, from: lastDay)
        let isWholeYear = calendar.component(.year, from: lastDay) > year || lastMonth == 12
        return SimilarScopeOption(
            scope: next,
            photos: wider.photos,
            newPhotos: min(wider.newPhotos, count(from: next.start(), to: start)),
            added: isWholeYear ? .year(year) : .months(year: year, through: lastMonth)
        )
    }
}

// MARK: - Settings

/// The chosen scope and how far back finished scans have reached, in UserDefaults.
nonisolated enum SimilarScopeStore {
    private static let scopeKey = "similar.scope"
    private static let coveredKey = "similar.coveredSince"

    /// `nil` until the user picks one (or a scan of the whole library ran before scopes existed).
    static var scope: SimilarScope? {
        get {
            guard let data = UserDefaults.standard.data(forKey: scopeKey) else { return nil }
            return try? JSONDecoder().decode(SimilarScope.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: scopeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: scopeKey)
            }
        }
    }

    /// Earliest date a finished scan reached; `.distantPast` once the whole library was scanned.
    static var covered: Date? {
        get {
            guard let value = UserDefaults.standard.object(forKey: coveredKey) as? Double else { return nil }
            return Date(timeIntervalSinceReferenceDate: value)
        }
        set {
            UserDefaults.standard.set(newValue?.timeIntervalSinceReferenceDate, forKey: coveredKey)
        }
    }

    /// A scan that started at `start` (`nil` — the whole library) finished.
    static func markScanned(from start: Date?) {
        let reached = start ?? .distantPast
        if let covered, covered <= reached { return }
        covered = reached
    }

    /// Before scopes existed every scan read the whole library: a saved result means it's covered.
    static func migrateIfNeeded() {
        guard scope == nil, covered == nil, SimilarSnapshot.exists else { return }
        scope = .all
        covered = .distantPast
    }
}

// MARK: - Pace

/// How fast this phone gets through photos it hasn't seen — measured on real scans.
nonisolated enum SimilarScanPace {
    private static let key = "similar.photosPerSecond"
    /// A guess for the first scan; replaced by the measured pace after it.
    private static let fallback = 25.0

    static var photosPerSecond: Double {
        let stored = UserDefaults.standard.double(forKey: key)
        return stored > 0 ? stored : fallback
    }

    /// Blends a finished scan into the stored pace. Small scans say little and are skipped.
    static func record(photos: Int, seconds: TimeInterval) {
        guard photos >= 300, seconds > 1 else { return }
        let measured = Double(photos) / seconds
        let stored = UserDefaults.standard.double(forKey: key)
        UserDefaults.standard.set(stored > 0 ? (stored + measured) / 2 : measured, forKey: key)
    }

    /// "меньше минуты", "≈ 4 мин", "≈ 1 ч 20 мин".
    static func estimate(photos: Int) -> String {
        let seconds = Double(photos) / photosPerSecond
        guard seconds > 60 else { return String(localized: "under a minute") }
        let minutes = Int((seconds / 60).rounded(.up))
        let (h, m) = (minutes / 60, minutes % 60)
        switch (h, m) {
        case (0, _): return String(localized: "≈ \(m) min")
        case (_, 0): return String(localized: "≈ \(h) h")
        default: return String(localized: "≈ \(h) h \(m) min")
        }
    }
}
