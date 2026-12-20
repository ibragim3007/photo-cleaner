import Photos

/// One photo inside a duplicate / similar group.
nonisolated struct SimilarPhoto: Identifiable, Hashable, @unchecked Sendable {
    let asset: PHAsset
    /// Storage taken by every resource of the asset — what deleting it frees.
    let bytes: Int64

    var id: String { asset.localIdentifier }
    var pixels: Int { asset.pixelWidth * asset.pixelHeight }
    var megapixels: Double { Double(pixels) / 1_000_000 }
}

/// Why the app picked a photo as the one to keep.
nonisolated enum BestReason: String, Sendable, Hashable {
    case favorite
    case userPick
    case resolution
    case lessCompressed
    case original
    case sharper
    case faces
    case aesthetics
    case firstShot
    case chosenByUser

    var title: String {
        switch self {
        case .favorite: String(localized: "Favorited")
        case .userPick: String(localized: "Your pick")
        case .resolution: String(localized: "Higher resolution")
        case .lessCompressed: String(localized: "Less compressed")
        case .original: String(localized: "Original")
        case .sharper: String(localized: "Sharpest")
        case .faces: String(localized: "Best faces")
        case .aesthetics: String(localized: "Best shot")
        case .firstShot: String(localized: "First shot")
        case .chosenByUser: String(localized: "Your choice")
        }
    }
}

/// A set of photos the user probably needs only one of.
nonisolated struct SimilarGroup: Identifiable, Hashable, Sendable {
    enum Kind: Sendable, Hashable {
        /// Same picture: byte copies, re-saved or resized versions. Safe to delete all but one.
        case duplicate
        /// Same moment: series, bursts, near-identical shots. Worth a look before deleting.
        case similar
    }

    let kind: Kind
    /// Best photo first, the rest by date.
    var photos: [SimilarPhoto]
    var bestID: String
    var reason: BestReason

    /// Stable while the members stay the same — used to remember «Оставить все».
    var id: String {
        let prefix = kind == .duplicate ? "d" : "s"
        return prefix + ":" + photos.map(\.id).sorted().joined(separator: "|")
    }

    var best: SimilarPhoto? { photos.first { $0.id == bestID } }
    var others: [SimilarPhoto] { photos.filter { $0.id != bestID } }
    var date: Date? { photos.compactMap(\.asset.creationDate).min() }
    /// What deleting everything but the best frees.
    var reclaimableBytes: Int64 { others.reduce(0) { $0 + $1.bytes } }
}

nonisolated struct SimilarScanResult: Sendable {
    var duplicates: [SimilarGroup]
    var similar: [SimilarGroup]
}

nonisolated struct SimilarScanProgress: Sendable, Equatable {
    enum Phase: Sendable, Equatable {
        /// Listing the library and reading file sizes.
        case reading
        /// Thumbnails → perceptual hash + Vision feature print.
        case fingerprinting
        /// Matching pairs, verifying duplicates pixel by pixel.
        case comparing
        /// Scoring sharpness, faces and aesthetics inside groups.
        case ranking
    }

    var phase: Phase = .reading
    var done = 0
    var total = 0
    /// The phone is hot and the scan has slowed down to let it cool.
    var isCooling = false

    /// 0…1 across all phases, weighted by how long each usually takes.
    var overall: Double {
        let share = total > 0 ? Double(done) / Double(total) : 0
        switch phase {
        case .reading: return share * 0.1
        case .fingerprinting: return 0.1 + share * 0.5
        case .comparing: return 0.6 + share * 0.2
        case .ranking: return 0.8 + share * 0.2
        }
    }
}

/// Plain union–find for turning matching pairs into groups.
nonisolated struct UnionFind {
    private var parent: [Int]

    init(count: Int) {
        parent = Array(0..<count)
    }

    mutating func find(_ x: Int) -> Int {
        var root = x
        while parent[root] != root { root = parent[root] }
        var node = x
        while parent[node] != root {
            let next = parent[node]
            parent[node] = root
            node = next
        }
        return root
    }

    mutating func union(_ a: Int, _ b: Int) {
        let (ra, rb) = (find(a), find(b))
        if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
    }
}
