import Photos

/// The last scan result, so the screen opens instantly with the groups the user
/// was working on while a fresh scan runs in the background.
nonisolated struct SimilarSnapshot: Codable, Sendable {
    struct Group: Codable, Sendable {
        let duplicate: Bool
        let ids: [String]
        let bytes: [Int64]
        let best: String
        let reason: String
    }

    var duplicates: [Group]
    var similar: [Group]

    init(_ result: SimilarScanResult) {
        func encode(_ group: SimilarGroup) -> Group {
            Group(
                duplicate: group.kind == .duplicate,
                ids: group.photos.map(\.id),
                bytes: group.photos.map(\.bytes),
                best: group.bestID,
                reason: group.reason.rawValue
            )
        }
        duplicates = result.duplicates.map(encode)
        similar = result.similar.map(encode)
    }

    // MARK: Storage

    private static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "similar-snapshot.json")
    }

    /// A scan has finished at least once on this device.
    static var exists: Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }

    /// The saved groups with their photos re-fetched; photos deleted since are dropped.
    static func restore() -> SimilarScanResult? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(SimilarSnapshot.self, from: data)
        else { return nil }

        let ids = (snapshot.duplicates + snapshot.similar).flatMap(\.ids)
        guard !ids.isEmpty else { return nil }
        var assets: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
            assets[asset.localIdentifier] = asset
        }

        func decode(_ group: Group) -> SimilarGroup? {
            let photos = zip(group.ids, group.bytes).compactMap { id, bytes in
                assets[id].map { SimilarPhoto(asset: $0, bytes: bytes) }
            }
            guard photos.count > 1 else { return nil }
            let bestStillThere = photos.contains { $0.id == group.best }
            return SimilarGroup(
                kind: group.duplicate ? .duplicate : .similar,
                photos: photos,
                bestID: bestStillThere ? group.best : photos[0].id,
                reason: bestStillThere ? (BestReason(rawValue: group.reason) ?? .firstShot) : .firstShot
            )
        }
        return SimilarScanResult(
            duplicates: snapshot.duplicates.compactMap(decode),
            similar: snapshot.similar.compactMap(decode)
        )
    }
}
