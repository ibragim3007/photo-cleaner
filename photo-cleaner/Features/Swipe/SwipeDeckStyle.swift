import SwiftUI

/// Look and wording of one swipe action.
struct SwipeActionStyle {
    let swatch: DS.Swatch
    let icon: DSGlossyBadge.Icon
    /// Stamp text on the card.
    let label: String
    let accessibilityLabel: String
}

/// What the three swipe directions mean on a given screen.
struct SwipeDeckStyle {
    enum UpPlacement {
        /// Up button is the last, smaller one (a bonus action).
        case trailing
        /// Up button sits between delete and keep (a main action).
        case center
    }

    var left: SwipeActionStyle
    var right: SwipeActionStyle
    var up: SwipeActionStyle
    var upPlacement: UpPlacement = .trailing
    /// VoiceOver hint for the top card.
    var cardHint: String

    subscript(direction: SwipeDirection) -> SwipeActionStyle {
        switch direction {
        case .left: left
        case .right: right
        case .up: up
        }
    }

    private static let delete = SwipeActionStyle(
        swatch: .delete, icon: .symbol("xmark"), label: "Удалить", accessibilityLabel: "Удалить"
    )
    private static let keep = SwipeActionStyle(
        swatch: .keep, icon: .symbol("heart.fill"), label: "Оставить", accessibilityLabel: "Оставить"
    )

    /// «Свайп фото»: up keeps the photo and adds it to «Лучшие моменты».
    static let photos = SwipeDeckStyle(
        left: delete,
        right: keep,
        up: SwipeActionStyle(
            swatch: .gold,
            icon: .symbol("star.fill"),
            label: "В альбом",
            accessibilityLabel: "В альбом «\(PhotoManager.momentsAlbumTitle)»"
        ),
        cardHint: "Свайп влево — удалить, вправо — оставить, вверх — в альбом"
    )

    /// «Свайп видео»: up queues the video for compression.
    static let videos = SwipeDeckStyle(
        left: delete,
        right: keep,
        up: SwipeActionStyle(swatch: .grape, icon: .glyph(.squeeze), label: "Сжать", accessibilityLabel: "Сжать"),
        upPlacement: .center,
        cardHint: "Свайп влево — удалить, вправо — оставить, вверх — сжать"
    )
}
