import Photos

/// A compressed photo ready to take the original's place.
nonisolated struct PhotoReplacement: @unchecked Sendable {
    let original: PHAsset
    let stillURL: URL
    /// Kept Live Photo motion, if any.
    let videoURL: URL?
    let filename: String?
}

/// Swaps originals for their compressed copies in one PhotoKit transaction.
///
/// PhotoKit can't overwrite a photo's original file: an edit keeps the original
/// next to the new rendition, so it would take *more* space. Instead each copy is
/// added with the original's capture date, place, favorite / hidden flags and albums —
/// the library sorts by capture date, so the copy lands on the same spot in the grid —
/// and the originals are deleted in the same transaction. One system prompt covers
/// everything; if it's declined, nothing changes.
nonisolated enum PhotoReplacer {
    enum Outcome { case replaced, declined }

    static func replace(_ items: [PhotoReplacement]) async throws -> Outcome {
        guard !items.isEmpty else { return .replaced }

        let albums = items.map { item in
            var result: [PHAssetCollection] = []
            PHAssetCollection.fetchAssetCollectionsContaining(item.original, with: .album, options: nil)
                .enumerateObjects { collection, _, _ in
                    if collection.canPerform(.addContent) { result.append(collection) }
                }
            return result
        }

        // Originals go to «Недавно удалённые»; remember how much space waits there.
        let originalBytes = items.reduce(Int64(0)) { $0 + VideoLibrary.fileSize(of: $1.original) }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                for (item, albums) in zip(items, albums) {
                    let original = item.original
                    let request = PHAssetCreationRequest.forAsset()

                    // Copy, don't move: a declined prompt must leave the files for a retry.
                    let stillOptions = PHAssetResourceCreationOptions()
                    stillOptions.originalFilename = item.filename
                    request.addResource(with: .photo, fileURL: item.stillURL, options: stillOptions)
                    if let videoURL = item.videoURL {
                        request.addResource(with: .pairedVideo, fileURL: videoURL, options: PHAssetResourceCreationOptions())
                    }

                    request.creationDate = original.creationDate
                    request.location = original.location
                    request.isFavorite = original.isFavorite
                    request.isHidden = original.isHidden

                    if let placeholder = request.placeholderForCreatedAsset {
                        for album in albums {
                            PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                        }
                    }
                }
                PHAssetChangeRequest.deleteAssets(items.map(\.original) as NSArray)
            }
            RecentlyDeletedLedger.record(bytes: originalBytes)
            return .replaced
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return .declined
        }
    }

    /// "IMG_1234.JPG" → "IMG_1234.HEIC".
    static func heicFilename(from original: String?) -> String? {
        filename(from: original, extension: "heic")
    }

    /// "IMG_1234.HEIC" + "jpeg" → "IMG_1234.JPEG".
    static func filename(from original: String?, extension ext: String) -> String? {
        guard let original, !original.isEmpty else { return nil }
        let base = (original as NSString).deletingPathExtension
        return base + "." + ext.uppercased()
    }
}
