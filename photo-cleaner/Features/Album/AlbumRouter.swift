import SwiftUI

/// Opens an album over whatever screen is showing — the «Открыть» button
/// in the "added to album" banner lands here. `AppRootView` presents it.
@Observable
final class AlbumRouter {
    static let shared = AlbumRouter()

    var presented: PhotoAlbum?

    func open(_ album: PhotoAlbum) {
        presented = album
    }
}

extension PhotoAlbum {
    var isMoments: Bool { title == PhotoManager.momentsAlbumTitle }

    /// Gold star for «Лучшие моменты», green stack for the user's own albums.
    var swatch: DS.Swatch { isMoments ? .gold : .keep }
    var symbol: String { isMoments ? "star.fill" : "rectangle.stack.fill" }
}

extension DSToastMessage {
    enum AlbumEvent {
        case added, alreadyThere, created

        func text(for title: String) -> String {
            switch self {
            case .added: String(localized: "Added to “\(title)”")
            case .alreadyThere: String(localized: "Already in “\(title)”")
            case .created: String(localized: "Created album “\(title)”")
            }
        }
    }

    /// «★ Добавлено в «Лучшие моменты» | Открыть» — one tap to the album.
    /// Keyed by album, so a run of swipes updates one banner instead of flashing new ones.
    static func album(_ album: PhotoAlbum, _ event: AlbumEvent = .added) -> DSToastMessage {
        DSToastMessage(
            symbol: event == .created ? "rectangle.stack.badge.plus" : album.symbol,
            text: event.text(for: album.title),
            swatch: album.swatch,
            action: Action(title: String(localized: "Open")) { AlbumRouter.shared.open(album) },
            key: "album-\(album.id)"
        )
    }
}
