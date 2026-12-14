import SwiftUI

/// Look and wording of one swipe action.
struct SwipeActionStyle {
    let swatch: DS.Swatch
    let icon: DSGlossyBadge.Icon
    /// Stamp text on the card.
    let label: String
    let accessibilityLabel: String
}

/// What the four swipe directions mean on a given screen.
struct SwipeDeckStyle {
    var left: SwipeActionStyle
    var right: SwipeActionStyle
    var up: SwipeActionStyle
    var down: SwipeActionStyle
    /// VoiceOver hint for the top card.
    var cardHint: String
    /// Extra room under the card's caption, for media controls along the bottom edge.
    var captionLift: CGFloat = 0
    /// A smaller button between delete and keep, for a vertical action worth a tap too.
    var middleButton: SwipeDirection? = nil
    /// Shown once after the first swipe to delete: where deleted items wait, and that undo works.
    var trashHint: SwipeTrashHint? = nil

    subscript(direction: SwipeDirection) -> SwipeActionStyle {
        switch direction {
        case .left: left
        case .right: right
        case .up: up
        case .down: down
        }
    }

    private static let delete = SwipeActionStyle(
        swatch: .delete, icon: .symbol("xmark"), label: "Удалить", accessibilityLabel: "Удалить"
    )
    private static let keep = SwipeActionStyle(
        swatch: .keep, icon: .symbol("heart.fill"), label: "Оставить", accessibilityLabel: "Оставить"
    )
    private static let moments = SwipeActionStyle(
        swatch: .gold,
        icon: .symbol("star.fill"),
        label: "В альбом",
        accessibilityLabel: "В альбом «\(PhotoManager.momentsAlbumTitle)»"
    )
    private static let compress = SwipeActionStyle(
        swatch: .grape, icon: .glyph(.squeeze), label: "Сжать", accessibilityLabel: "Сжать"
    )

    /// «Свайп фото»: up keeps the photo and adds it to «Лучшие моменты», down queues it for compression.
    static let photos = SwipeDeckStyle(
        left: delete,
        right: keep,
        up: moments,
        down: compress,
        cardHint: "Свайп влево — удалить, вправо — оставить, вверх — в альбом, вниз — сжать",
        trashHint: .photos
    )

    /// «Свайп видео»: the same four actions, for videos.
    static let videos = SwipeDeckStyle(
        left: delete,
        right: keep,
        up: moments,
        down: compress,
        cardHint: "Свайп влево — удалить, вправо — оставить, вверх — в альбом, вниз — сжать",
        // The timeline runs along the bottom edge, under the date.
        captionLift: 18,
        // Compressing is the point of most video swipes, so it gets a button as well.
        middleButton: .down,
        trashHint: .videos
    )
}
