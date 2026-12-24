import Foundation
import Photos

/// Which photos the swipe deck deals: the whole library shuffled, only the screenshots,
/// a recent stretch, or one calendar month (all but the first newest first).
nonisolated enum SwipePeriod: Hashable, Codable {
    case all
    case screenshots
    /// Screenshots older than a week: the fresh ones may still be needed.
    /// Not in the menu — Home's suggestion and its reminder open it.
    case oldScreenshots
    case lastWeek
    case lastMonth
    case month(year: Int, month: Int)

    static let quick: [SwipePeriod] = [.all, .screenshots, .lastWeek, .lastMonth]

    /// A screenshot counts as old from this age on.
    static let oldScreenshotAge: TimeInterval = 7 * 86_400

    /// Deals only screenshots.
    var isScreenshots: Bool { self == .screenshots || self == .oldScreenshots }

    /// Dates the period covers; `nil` for the whole library and for screenshots of any date.
    func interval(now: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .all, .screenshots:
            return nil
        case .oldScreenshots:
            return DateInterval(start: .distantPast, end: now.addingTimeInterval(-Self.oldScreenshotAge))
        case .lastWeek:
            let start = calendar.date(byAdding: .day, value: -7, to: now) ?? now
            return DateInterval(start: start, end: now)
        case .lastMonth:
            let start = calendar.date(byAdding: .day, value: -30, to: now) ?? now
            return DateInterval(start: start, end: now)
        case let .month(year, month):
            guard
                let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                let end = calendar.date(byAdding: .month, value: 1, to: start)
            else { return nil }
            return DateInterval(start: start, end: end)
        }
    }

    /// Whole library goes in random order; the rest newest first.
    var isShuffled: Bool { self == .all }
}

@MainActor
extension SwipePeriod {
    /// "Все фото", "Последние 7 дней", "Ноябрь 2026".
    var title: String {
        switch self {
        case .all: String(localized: "All Photos")
        case .screenshots: String(localized: "Screenshots")
        case .oldScreenshots: String(localized: "Old Screenshots")
        case .lastWeek: String(localized: "Last 7 Days")
        case .lastMonth: String(localized: "Last 30 Days")
        case let .month(year, month): "\(DS.Format.monthName(month)) \(year)"
        }
    }

    /// Fits the toolbar pill: "Все фото", "Неделя", "Ноябрь", "Ноябрь ’24".
    var shortTitle: String {
        switch self {
        case .all: String(localized: "All Photos")
        case .screenshots: String(localized: "Screenshots")
        case .oldScreenshots: String(localized: "Old Screenshots")
        case .lastWeek: String(localized: "Week")
        case .lastMonth: String(localized: "Month")
        case let .month(year, month):
            year == Calendar.current.component(.year, from: .now)
                ? DS.Format.monthName(month)
                : "\(DS.Format.monthName(month)) ’\(String(format: "%02d", year % 100))"
        }
    }

    /// Dated periods are a Premium feature; the whole library and screenshots are open to everyone.
    var requiresPremium: Bool {
        switch self {
        case .all, .screenshots, .oldScreenshots: false
        case .lastWeek, .lastMonth, .month: true
        }
    }

    /// Open to this user right now.
    var isAvailable: Bool { !requiresPremium || PremiumAccess.shared.isPremium }

    /// "В «Ноябрь 2026»" doesn't read well in Russian — a neutral phrase per period.
    var finishedMessage: String {
        switch self {
        case .all: String(localized: "You've gone through all your photos")
        case .screenshots: String(localized: "All your screenshots are sorted")
        case .oldScreenshots: String(localized: "All your old screenshots are sorted")
        case .lastWeek: String(localized: "Photos from the last 7 days are sorted")
        case .lastMonth: String(localized: "Photos from the last 30 days are sorted")
        case .month: String(localized: "\(title) is all sorted")
        }
    }
}

// MARK: - Catalog

/// How much of a period is still waiting to be swiped.
nonisolated struct SwipePeriodStats: @unchecked Sendable {
    var total = 0
    /// Not kept and not queued yet.
    var remaining = 0
    /// Newest photo still waiting (or just the newest one) — the period's cover.
    var cover: PHAsset?

    var reviewedShare: Double {
        total == 0 ? 0 : Double(total - remaining) / Double(total)
    }

    var isDone: Bool { total > 0 && remaining == 0 }

    fileprivate mutating func add(_ asset: PHAsset, handled: Bool) {
        total += 1
        if !handled {
            if remaining == 0 { cover = asset }
            remaining += 1
        } else if cover == nil {
            cover = asset
        }
    }
}

/// Photo counts for the quick periods and every month that has photos.
nonisolated struct SwipePeriodCatalog: @unchecked Sendable {
    struct Month: Identifiable {
        let year: Int
        let month: Int
        let stats: SwipePeriodStats

        var period: SwipePeriod { .month(year: year, month: month) }
        var id: Int { year * 100 + month }
    }

    var all = SwipePeriodStats()
    var screenshots = SwipePeriodStats()
    var oldScreenshots = SwipePeriodStats()
    var lastWeek = SwipePeriodStats()
    var lastMonth = SwipePeriodStats()
    /// Newest month first.
    var months: [Month] = []

    func stats(for period: SwipePeriod) -> SwipePeriodStats? {
        switch period {
        case .all: all
        case .screenshots: screenshots
        case .oldScreenshots: oldScreenshots
        case .lastWeek: lastWeek
        case .lastMonth: lastMonth
        case let .month(year, month): months.first { $0.year == year && $0.month == month }?.stats
        }
    }

    /// What to offer once `period` is sorted: the next month on the calendar that still
    /// has photos waiting (an older one if every later month is done). After a recent
    /// stretch — the latest 30 days, then the newest unfinished month. `nil` when the
    /// whole library is done or there's nothing left to offer.
    func next(after period: SwipePeriod) -> SwipePeriod? {
        let open = months.filter { $0.stats.remaining > 0 && $0.period != period }
        switch period {
        case .all:
            return nil
        case .lastWeek:
            if lastMonth.remaining > 0 { return .lastMonth }
            return open.first?.period
        case .screenshots, .oldScreenshots, .lastMonth:
            return open.first?.period
        case let .month(year, month):
            let id = year * 100 + month
            // `months` is newest first: the closest later month is the last one above `id`.
            if let later = open.last(where: { $0.id > id }) { return later.period }
            return open.first { $0.id < id }?.period
        }
    }

    /// Months grouped by year, newest year first.
    var years: [(year: Int, months: [Month])] {
        var result: [(year: Int, months: [Month])] = []
        for month in months {
            if result.last?.year == month.year {
                result[result.count - 1].months.append(month)
            } else {
                result.append((month.year, [month]))
            }
        }
        return result
    }

    /// One pass over the library, newest first. `handled` are photos already kept or queued.
    /// Heavy for big libraries — call off the main thread.
    static func build(handled: Set<String>, now: Date = .now) -> SwipePeriodCatalog? {
        guard !Task.isCancelled else { return nil }
        let calendar = Calendar.current
        let weekStart = SwipePeriod.lastWeek.interval(now: now, calendar: calendar)?.start ?? now
        let monthStart = SwipePeriod.lastMonth.interval(now: now, calendar: calendar)?.start ?? now
        let oldScreenshotsEnd = SwipePeriod.oldScreenshots.interval(now: now, calendar: calendar)?.end ?? now

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: options)

        var catalog = SwipePeriodCatalog()
        var current: (year: Int, month: Int, start: Date, stats: SwipePeriodStats)?

        result.enumerateObjects { asset, _, stop in
            if Task.isCancelled {
                stop.pointee = true
                return
            }
            let isHandled = handled.contains(asset.localIdentifier)
            catalog.all.add(asset, handled: isHandled)
            if asset.mediaSubtypes.contains(.photoScreenshot) { catalog.screenshots.add(asset, handled: isHandled) }
            guard let date = asset.creationDate else { return }
            if date < oldScreenshotsEnd, asset.mediaSubtypes.contains(.photoScreenshot) {
                catalog.oldScreenshots.add(asset, handled: isHandled)
            }

            if date >= weekStart, date <= now { catalog.lastWeek.add(asset, handled: isHandled) }
            if date >= monthStart, date <= now { catalog.lastMonth.add(asset, handled: isHandled) }

            // Sorted newest first: a new month starts once a date drops below the current one.
            if current == nil || date < current!.start {
                if let done = current {
                    catalog.months.append(Month(year: done.year, month: done.month, stats: done.stats))
                }
                let parts = calendar.dateComponents([.year, .month], from: date)
                let start = calendar.date(from: parts) ?? date
                current = (parts.year ?? 0, parts.month ?? 0, start, SwipePeriodStats())
            }
            current?.stats.add(asset, handled: isHandled)
        }
        guard !Task.isCancelled else { return nil }
        if let done = current {
            catalog.months.append(Month(year: done.year, month: done.month, stats: done.stats))
        }
        return catalog
    }
}
