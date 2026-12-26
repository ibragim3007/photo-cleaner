import Photos

/// What the user was about to do when the paywall came up: the very photos they picked,
/// how many there are and what they'd give back. `PaywallActionPage` leads with it.
struct PaywallSubject: Equatable {
    typealias Sample = LibraryCleanupEstimate.Sample

    /// The first few, to show.
    var samples: [Sample] = []
    var count = 0
    /// What the action would free, when it frees something.
    var bytes: Int64 = 0
    var isVideo = false
    /// «Убрать Live»: only the motion goes.
    var removesMotion = false
    /// The locked period's name: «Ноябрь 2026».
    var period: String?

    /// As many as the fan holds.
    static let shown = 5

    init(ids: some Sequence<String>, count: Int, bytes: Int64 = 0, isVideo: Bool = false, removesMotion: Bool = false, period: String? = nil) {
        self.samples = ids.prefix(Self.shown).map { Sample(picture: .asset($0)) }
        self.count = count
        self.bytes = bytes
        self.isVideo = isVideo
        self.removesMotion = removesMotion
        self.period = period
    }

    init(photos: [SimilarPhoto]) {
        self.init(ids: photos.lazy.map(\.id), count: photos.count, bytes: photos.reduce(0) { $0 + $1.bytes })
    }

    init(videos: [LibraryVideo]) {
        self.init(ids: videos.lazy.map(\.id), count: videos.count, bytes: videos.reduce(0) { $0 + $1.bytes }, isVideo: true)
    }

    /// Too little to boast about: the headline goes without the figure.
    var isWorthNaming: Bool { bytes >= 1_000_000 }

    /// Photos from all over the period, one per shoot, so the fan isn't five frames of one scene.
    static func period(_ period: SwipePeriod, remaining: Int) -> PaywallSubject {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var predicates = [NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)]
        if let dates = period.interval() {
            predicates.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@", dates.start as NSDate, dates.end as NSDate))
        }
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)

        var photos: [BestPhotoPicker.Shot] = []
        var screenshots: [BestPhotoPicker.Shot] = []
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            let shot = BestPhotoPicker.Shot(id: asset.localIdentifier, date: asset.creationDate ?? .distantPast)
            if asset.mediaSubtypes.contains(.photoScreenshot) { screenshots.append(shot) } else { photos.append(shot) }
        }
        let shoots = BestPhotoPicker.onePerShoot(photos)
        let pool = shoots.count >= BestPhotoPicker.enough ? shoots : photos.isEmpty ? screenshots : photos
        // No more photos than the headline promises.
        let limit = remaining > 0 ? min(shown, remaining) : shown
        return PaywallSubject(ids: BestPhotoPicker.spread(pool, shown).prefix(limit).map(\.id), count: remaining, period: period.title)
    }
}

/// A paywall to present together with what it's about. Handed to `fullScreenCover(item:)` as one
/// value: a subject kept in a `@State` of its own could still be the old one when the cover is built.
struct PaywallRequest: Identifiable {
    let source: PaywallSource
    let subject: PaywallSubject

    var id: String { source.id }
}

#if DEBUG
extension PaywallSubject {
    /// For previews and `-paywallSource`.
    static func demo(for source: PaywallSource) -> PaywallSubject? {
        let samples = LibraryCleanupEstimate.demo.samples
        var subject = PaywallSubject(ids: [], count: 23, bytes: 86_000_000)
        subject.samples = Array(samples.best.prefix(shown))
        switch source {
        case .home, .launch, .onboarding:
            return nil
        case .junkDelete, .tournamentDelete, .similarDelete:
            break
        case .similar:
            subject.count = 340
            subject.bytes = 1_200_000_000
        case .videoDelete:
            subject.samples = Array(samples.videos.prefix(shown))
            subject.count = 4
            subject.bytes = 2_100_000_000
            subject.isVideo = true
        case .videoLimit, .videoDone:
            subject.samples = Array(samples.videos.prefix(shown))
            subject.count = 212
            subject.isVideo = true
        case .dailyLimit, .dailyDone:
            subject.count = 8_340
        case .period:
            subject.count = 312
            subject.period = SwipePeriod.month(year: 2026, month: 11).title
        case .compress:
            subject.samples = Array(samples.videos.prefix(shown))
            subject.count = 12
            subject.bytes = 1_300_000_000
            subject.isVideo = true
        }
        return subject
    }
}
#endif
