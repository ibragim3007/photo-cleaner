import Foundation

/// One photo, video or Live Photo kept in the vault.
///
/// Everything here is stored encrypted next to the item's files; nothing about it
/// (not even the capture date) is readable without the vault key.
nonisolated struct VaultItem: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable, Hashable {
        case photo, video, live
    }

    /// One encrypted file of the item.
    struct File: Codable, Hashable, Sendable {
        enum Role: String, Codable, Sendable, Hashable {
            /// The still of a photo or a Live Photo.
            case photo
            /// A regular video.
            case video
            /// The motion part of a Live Photo.
            case pairedVideo
        }

        let role: Role
        /// Uniform type of the plain file, e.g. `public.heic`.
        var uti: String
        /// Name the file had in the library, e.g. "IMG_1234.HEIC".
        var originalFilename: String?
        /// Size of the plain file.
        var bytes: Int64

        /// File name inside the item's folder.
        var storedName: String { role.rawValue + ".bin" }
    }

    let id: UUID
    var kind: Kind
    var files: [File]
    /// When it was taken (from the library or the file's metadata).
    var capturedAt: Date?
    /// When it went into the vault.
    var addedAt: Date
    var pixelWidth: Int
    var pixelHeight: Int
    /// Seconds, for videos.
    var duration: Double?
    var latitude: Double?
    var longitude: Double?
    var isFavorite: Bool
    /// Vault albums it belongs to.
    var albumIDs: Set<UUID>

    var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
    /// Grid order: capture date, or the day it was added when that's unknown.
    var sortDate: Date { capturedAt ?? addedAt }
    var isVideo: Bool { kind == .video }

    func file(_ role: File.Role) -> File? { files.first { $0.role == role } }

    /// The main file: the still of a photo, the movie of a video.
    var primaryFile: File? { file(.photo) ?? file(.video) }
}

/// A user album inside the vault. Lives only here, never in the photo library.
nonisolated struct VaultAlbum: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var createdAt: Date
}

/// A photo the share extension hid while its original stayed in the library.
/// The app finds the original by these clues and offers to remove it.
nonisolated struct VaultPendingRemoval: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var originalFilename: String?
    var capturedAt: Date?
    var pixelWidth: Int
    var pixelHeight: Int
    var isVideo: Bool
    var addedAt: Date
}

/// A plain file ready to go into the vault.
nonisolated struct VaultDraftFile: Sendable {
    let role: VaultItem.File.Role
    let url: URL
    let uti: String
    let originalFilename: String?
}

/// Everything needed to add one item: its plain files and what's known about it.
nonisolated struct VaultDraft: Sendable {
    var kind: VaultItem.Kind
    var files: [VaultDraftFile]
    var capturedAt: Date?
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var duration: Double?
    var latitude: Double?
    var longitude: Double?
    var isFavorite = false
    /// Small JPEG for the grid; made from the files when missing.
    var thumbnail: Data?
}
