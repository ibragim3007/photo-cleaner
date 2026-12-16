import CoreLocation
import Photos
import UIKit
import UniformTypeIdentifiers

/// One shared photo or video, copied out of the share sheet into our own scratch folder.
struct SharedMedia: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let filename: String?
    let isVideo: Bool
    let bytes: Int64
    let thumbnail: UIImage?
    let draft: VaultDraft

    var clue: LibraryMatcher.Clue {
        LibraryMatcher.Clue(
            filename: filename,
            capturedAt: draft.capturedAt,
            pixelWidth: draft.pixelWidth,
            pixelHeight: draft.pixelHeight,
            isVideo: isVideo
        )
    }
}

enum SharedMediaLoader {
    /// Copies every image / movie attachment; others are skipped.
    static func load(_ providers: [NSItemProvider]) async -> [SharedMedia] {
        let directory = VaultStore.scratchDirectory()
        var result: [SharedMedia] = []
        for provider in providers {
            if let media = await load(provider, into: directory) { result.append(media) }
        }
        return result
    }

    private static func load(_ provider: NSItemProvider, into directory: URL) async -> SharedMedia? {
        let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
        let type: UTType = isVideo ? .movie : .image
        guard provider.hasItemConformingToTypeIdentifier(type.identifier) else { return nil }

        var url = await copyFile(provider, type: type, into: directory)
        if url == nil, !isVideo {
            url = await imageData(provider, into: directory)
        }
        guard let url else { return nil }

        let name = provider.suggestedName.map { name -> String in
            (name as NSString).pathExtension.isEmpty ? name + "." + url.pathExtension : name
        } ?? url.lastPathComponent
        let draft = await VaultMedia.draft(forFile: url, originalFilename: name)
        let thumbnail = draft.thumbnail.flatMap(UIImage.init(data:))
        return SharedMedia(url: url, filename: name, isVideo: isVideo, bytes: MediaShrinker.fileSize(url), thumbnail: thumbnail, draft: draft)
    }

    /// The file the share sheet hands over is gone after the callback: copy it right there.
    private static func copyFile(_ provider: NSItemProvider, type: UTType, into directory: URL) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { source, _, _ in
                guard let source else {
                    continuation.resume(returning: nil)
                    return
                }
                let target = directory.appending(path: UUID().uuidString + "-" + source.lastPathComponent)
                do {
                    try FileManager.default.copyItem(at: source, to: target)
                    continuation.resume(returning: target)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Images that only come as data (e.g. a screenshot right after taking it).
    private static func imageData(_ provider: NSItemProvider, into directory: URL) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .image) { data, _ in
                guard let data else {
                    continuation.resume(returning: nil)
                    return
                }
                let isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
                let target = directory.appending(path: UUID().uuidString + (isPNG ? ".png" : ".jpg"))
                continuation.resume(returning: (try? data.write(to: target)) == nil ? target : nil)
            }
        }
    }
}

// MARK: - Library

/// What the extension can do with the photo library, if Photo Cleaner has access to it.
enum ShareLibrary {
    /// Removes the originals of hidden files. Nil when they couldn't be found (or no access).
    static func removeOriginals(of media: [SharedMedia]) async -> RemovalOutcome {
        guard LibraryMatcher.canRead else { return .notFound }
        let found = LibraryMatcher.find(media.map(\.clue)).compactMap { $0 }
        guard !found.isEmpty else { return .notFound }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(found as NSArray)
            }
            return found.count == media.count ? .removed : .partly(found.count)
        } catch {
            return .declined
        }
    }

    enum RemovalOutcome: Equatable {
        case removed
        case partly(Int)
        case declined
        case notFound
    }

    /// Compressed copies into the library. With access, each takes its original's place
    /// (same date, place, albums are the library's job) and the originals go — one prompt.
    static func save(_ results: [(SharedMedia, MediaShrinker.Result)], replacing: Bool) async -> Bool {
        let originals = replacing && LibraryMatcher.canRead ? LibraryMatcher.find(results.map(\.0.clue)) : results.map { _ in nil }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                var toDelete: [PHAsset] = []
                for ((media, result), original) in zip(results, originals) {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = media.filename.map {
                        ($0 as NSString).deletingPathExtension + "." + VaultMedia.fileExtension(for: result.uti).uppercased()
                    }
                    request.addResource(with: media.isVideo ? .video : .photo, fileURL: result.url, options: options)
                    request.creationDate = original?.creationDate ?? media.draft.capturedAt
                    request.location = original?.location
                    if let original {
                        request.isFavorite = original.isFavorite
                        toDelete.append(original)
                    }
                }
                if !toDelete.isEmpty { PHAssetChangeRequest.deleteAssets(toDelete as NSArray) }
            }
            return true
        } catch {
            return false
        }
    }

    static func requestAccess() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .authorized || status == .limited { return true }
        guard status == .notDetermined else { return false }
        let granted = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return granted == .authorized || granted == .limited
    }
}
