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
        LibraryMeasurements.savedAnalysisChanged()
    }

    /// The saved groups with their photos re-fetched; photos deleted since are dropped,
    /// and so are screenshots a scan from an older app version put in.
    static func restore() -> SimilarScanResult? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(SimilarSnapshot.self, from: data)
        else { return nil }

        let ids = (snapshot.duplicates + snapshot.similar).flatMap(\.ids)
        // A clean library is a result too — «Всё чисто» without a rescan.
        guard !ids.isEmpty else { return SimilarScanResult(duplicates: [], similar: []) }
        var assets: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
            guard !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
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

// MARK: - Stamp

/// Where the library stood when the last finished scan started, and which scope it covered —
/// so opening the screen again doesn't rescan a library nobody has touched.
nonisolated enum SimilarScanStamp {
    private static let tokenKey = "similar.stamp.token"
    private static let scopeKey = "similar.stamp.scope"

    static func save(_ token: PHPersistentChangeToken, scope: SimilarScope) {
        guard let tokenData = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true),
              let scopeData = try? JSONEncoder().encode(scope)
        else { return }
        UserDefaults.standard.set(tokenData, forKey: tokenKey)
        UserDefaults.standard.set(scopeData, forKey: scopeKey)
    }

    /// No photo was added or edited since the last scan of `scope`, so its groups still hold.
    /// Deletions don't count: restoring the snapshot drops deleted photos by itself.
    /// Any doubt (expired token, unreadable history) means «scan».
    static func isCurrent(for scope: SimilarScope) -> Bool {
        guard let tokenData = UserDefaults.standard.data(forKey: tokenKey),
              let scopeData = UserDefaults.standard.data(forKey: scopeKey),
              let saved = try? JSONDecoder().decode(SimilarScope.self, from: scopeData), saved == scope,
              let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: tokenData),
              let changes = try? PHPhotoLibrary.shared().fetchPersistentChanges(since: token)
        else { return false }

        for change in changes {
            guard let details = try? change.changeDetails(for: .asset) else { return false }
            if !details.insertedLocalIdentifiers.isEmpty || !details.updatedLocalIdentifiers.isEmpty {
                return false
            }
        }
        return true
    }
}
