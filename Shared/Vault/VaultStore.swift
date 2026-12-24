import Foundation
import UIKit

/// Encrypted files on disk, in the shared App Group container:
///
///     Vault/
///       items/<id>/meta.bin       — the VaultItem as JSON
///       items/<id>/thumb.bin      — small JPEG for the grid
///       items/<id>/photo.bin …    — the media files
///       staging/<id>/             — an item being written; moved into items/ when complete
///       removals/<id>.bin         — originals the share extension couldn't remove itself
///       albums.bin                — vault albums
///
/// Each item is its own folder, so the app and the share extension never write the same
/// file, and a crash mid-import leaves only a stray staging folder behind.
nonisolated final class VaultStore: Sendable {
    static let shared = VaultStore()

    let root: URL
    private var items: URL { root.appending(path: "items", directoryHint: .isDirectory) }
    private var staging: URL { root.appending(path: "staging", directoryHint: .isDirectory) }
    private var removals: URL { root.appending(path: "removals", directoryHint: .isDirectory) }
    private var albumsFile: URL { root.appending(path: "albums.bin") }

    init(root: URL = VaultShared.containerURL.appending(path: "Vault", directoryHint: .isDirectory)) {
        self.root = root
        createDirectories()
    }

    private func createDirectories() {
        let fm = FileManager.default
        for dir in [root, items, staging, removals] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
            ])
        }
        // Never in iCloud / iTunes backups: the key stays on this device, so a backup copy
        // could never be opened anyway.
        var url = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    // MARK: Reading

    /// Every item, newest capture first.
    func loadItems() -> [VaultItem] {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: items, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        return folders.compactMap { folder -> VaultItem? in
            autoreleasepool {
                guard let sealed = try? Data(contentsOf: folder.appending(path: "meta.bin")),
                      let data = try? VaultCrypto.open(sealed)
                else { return nil }
                return try? decoder.decode(VaultItem.self, from: data)
            }
        }
        .sorted { $0.sortDate > $1.sortDate }
    }

    func thumbnail(for id: UUID) -> UIImage? {
        guard let sealed = try? Data(contentsOf: folder(id).appending(path: "thumb.bin")),
              let data = try? VaultCrypto.open(sealed)
        else { return nil }
        return UIImage(data: data)
    }

    /// The whole plain file in memory — for photos only.
    func data(of item: VaultItem, _ role: VaultItem.File.Role) throws -> Data {
        guard let file = item.file(role) else { throw VaultCrypto.Failure.corrupt }
        return try VaultCrypto.open(Data(contentsOf: folder(item.id).appending(path: file.storedName)))
    }

    /// Decrypts every file of the item into `directory`, named as they were in the library.
    @discardableResult
    func export(_ item: VaultItem, to directory: URL) throws -> [VaultItem.File.Role: URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var urls: [VaultItem.File.Role: URL] = [:]
        for file in item.files {
            let url = directory.appending(path: Self.plainName(for: file, item: item))
            try? FileManager.default.removeItem(at: url)
            try VaultCrypto.openFile(at: folder(item.id).appending(path: file.storedName), to: url)
            urls[file.role] = url
        }
        return urls
    }

    /// "IMG_1234.HEIC" if known, else a neutral name with the right extension.
    static func plainName(for file: VaultItem.File, item: VaultItem) -> String {
        if let name = file.originalFilename, !name.isEmpty {
            return file.role == .pairedVideo ? (name as NSString).deletingPathExtension + ".MOV" : name
        }
        let ext = VaultMedia.fileExtension(for: file.uti)
        let base = "Vault_" + item.id.uuidString.prefix(8)
        return file.role == .pairedVideo ? "\(base)_live.\(ext)" : "\(base).\(ext)"
    }

    // MARK: Writing

    /// Encrypts the draft's files and adds the item. Plain files are left where they were.
    func add(_ draft: VaultDraft) throws -> VaultItem {
        let id = UUID()
        let stage = staging.appending(path: id.uuidString, directoryHint: .isDirectory)
        let fm = FileManager.default
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }

        var files: [VaultItem.File] = []
        for draftFile in draft.files {
            let bytes = (try? draftFile.url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            let file = VaultItem.File(role: draftFile.role, uti: draftFile.uti, originalFilename: draftFile.originalFilename, bytes: bytes)
            try VaultCrypto.sealFile(at: draftFile.url, to: stage.appending(path: file.storedName))
            files.append(file)
        }

        let thumb = draft.thumbnail ?? draft.files.first { $0.role == .photo }.flatMap { VaultMedia.thumbnail(ofPhoto: $0.url) }
        if let thumb {
            try VaultCrypto.seal(thumb).write(to: stage.appending(path: "thumb.bin"))
        }

        let item = VaultItem(
            id: id,
            kind: draft.kind,
            files: files,
            capturedAt: draft.capturedAt,
            addedAt: .now,
            pixelWidth: draft.pixelWidth,
            pixelHeight: draft.pixelHeight,
            duration: draft.duration,
            latitude: draft.latitude,
            longitude: draft.longitude,
            isFavorite: draft.isFavorite,
            albumIDs: []
        )
        try writeMeta(item, in: stage)
        try fm.moveItem(at: stage, to: folder(id))
        return item
    }

    /// Saves changed details (favorite, albums…).
    func update(_ item: VaultItem) throws {
        try writeMeta(item, in: folder(item.id))
    }

    /// Swaps one file for a new plain one (e.g. a compressed copy) and saves the item.
    func replace(_ role: VaultItem.File.Role, of item: VaultItem, with url: URL, uti: String, filename: String?) throws -> VaultItem {
        var item = item
        guard let index = item.files.firstIndex(where: { $0.role == role }) else { return item }
        let target = folder(item.id).appending(path: item.files[index].storedName)
        let temp = folder(item.id).appending(path: role.rawValue + ".new")
        try VaultCrypto.sealFile(at: url, to: temp)
        _ = try FileManager.default.replaceItemAt(target, withItemAt: temp)
        item.files[index].uti = uti
        item.files[index].originalFilename = filename
        item.files[index].bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? item.files[index].bytes
        try update(item)
        return item
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
    }

    /// Removes everything: items, albums, pending removals. The empty folders come back,
    /// so the vault can be set up again right away.
    func wipe() {
        try? FileManager.default.removeItem(at: root)
        createDirectories()
    }

    private func folder(_ id: UUID) -> URL {
        items.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func writeMeta(_ item: VaultItem, in folder: URL) throws {
        let data = try JSONEncoder().encode(item)
        try VaultCrypto.seal(data).write(to: folder.appending(path: "meta.bin"), options: .atomic)
    }

    // MARK: Albums

    func loadAlbums() -> [VaultAlbum] {
        guard let sealed = try? Data(contentsOf: albumsFile),
              let data = try? VaultCrypto.open(sealed),
              let albums = try? JSONDecoder().decode([VaultAlbum].self, from: data)
        else { return [] }
        return albums
    }

    func saveAlbums(_ albums: [VaultAlbum]) {
        guard let data = try? JSONEncoder().encode(albums), let sealed = try? VaultCrypto.seal(data) else { return }
        try? sealed.write(to: albumsFile, options: .atomic)
    }

    // MARK: Originals left in the library

    func addPendingRemoval(_ removal: VaultPendingRemoval) {
        guard let data = try? JSONEncoder().encode(removal), let sealed = try? VaultCrypto.seal(data) else { return }
        try? sealed.write(to: removals.appending(path: removal.id.uuidString + ".bin"), options: .atomic)
    }

    func loadPendingRemovals() -> [VaultPendingRemoval] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: removals, includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap { url in
            guard let sealed = try? Data(contentsOf: url), let data = try? VaultCrypto.open(sealed) else { return nil }
            return try? JSONDecoder().decode(VaultPendingRemoval.self, from: data)
        }
    }

    func clearPendingRemovals(_ ids: Set<UUID>) {
        for id in ids {
            try? FileManager.default.removeItem(at: removals.appending(path: id.uuidString + ".bin"))
        }
    }

    // MARK: Scratch space

    /// A fresh folder for plain files that must not outlive their use (share, play, restore).
    /// Cleared on every launch and whenever the vault locks.
    static func scratchDirectory() -> URL {
        let url = URL.temporaryDirectory
            .appending(path: "VaultScratch", directoryHint: .isDirectory)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [
            .protectionKey: FileProtectionType.complete,
        ])
        return url
    }

    static func clearScratch() {
        try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "VaultScratch"))
    }
}
