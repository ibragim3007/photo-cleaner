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
    /// Up / down mean something here. Off, a card goes only left or right.
    var allowsVertical = true
    /// Which action each direction carries — standard unless `customized()`.
    /// `left`…`down` are already laid out by it; the deck needs it to talk to the screen.
    var gestures = SwipeGestureMap.standard

    /// Look of the action swiped in `direction` (where the finger goes).
    subscript(direction: SwipeDirection) -> SwipeActionStyle {
        get {
            switch direction {
            case .left: left
            case .right: right
            case .up: up
            case .down: down
            }
        }
        set {
            switch direction {
            case .left: left = newValue
            case .right: right = newValue
            case .up: up = newValue
            case .down: down = newValue
            }
        }
    }

    /// What a swipe in `direction` means, in the screen's terms (`.left` = delete…).
    func intent(of direction: SwipeDirection) -> SwipeDirection {
        gestures.action(for: direction).intent
    }

    /// Where the finger goes for `intent`; nil while that action is off the board.
    func direction(for intent: SwipeDirection) -> SwipeDirection? {
        gestures.direction(for: SwipeAction(intent: intent))
    }

    /// The swipe in `direction` is exactly what the screen hears — not a share that ends as a keep.
    /// Captions (freed space…) belong to those only.
    func speaksIntent(at direction: SwipeDirection) -> Bool {
        let action = gestures.action(for: direction)
        return SwipeAction(intent: action.intent) == action
    }

    /// The same deck with the user's own swipe layout («Настройки → Свайпы»).
    /// Decks that only go left / right keep theirs.
    func customized(_ map: SwipeGestureMap = SwipeGestures.shared.map) -> SwipeDeckStyle {
        guard allowsVertical, !map.isStandard else { return self }
        var style = self
        for direction in SwipeDirection.allCases {
            style[direction] = Self.look(of: map.action(for: direction))
        }
        style.gestures = map
        let parts = SwipeDirection.allCases.map {
            String(localized: "\($0.phrase) to \(map.action(for: $0).phrase)", comment: "Swipe hint part: \"left to delete\"")
        }
        style.cardHint = String(localized: "Swipe \(parts.joined(separator: ", "))", comment: "Swipe hint: \"Swipe left to delete, right to keep\"")
        return style
    }

    /// The photo and video decks' look for each action, wherever it sits.
    static func look(of action: SwipeAction) -> SwipeActionStyle {
        switch action {
        case .delete: delete
        case .keep: keep
        case .moments: moments
        case .share: share
        case .compress: compress
        }
    }

    private static let delete = SwipeActionStyle(
        swatch: .delete, icon: .symbol("xmark"), label: String(localized: "Delete"), accessibilityLabel: String(localized: "Delete")
    )
    private static let keep = SwipeActionStyle(
        swatch: .keep, icon: .symbol("heart.fill"), label: String(localized: "Keep"), accessibilityLabel: String(localized: "Keep")
    )
    /// Opens the album sheet first; the card goes once an album is picked.
    private static let moments = SwipeActionStyle(
        swatch: .gold,
        icon: .symbol("rectangle.stack.fill"),
        label: String(localized: "To Album"),
        accessibilityLabel: String(localized: "Add to Album")
    )
    /// Opens the share sheet first; once sent, the card goes and the photo is kept.
    private static let share = SwipeActionStyle(
        swatch: .sky, icon: .glyph(.share), label: String(localized: "Share"), accessibilityLabel: String(localized: "Share")
    )
    private static let compress = SwipeActionStyle(
        swatch: .grape, icon: .glyph(.squeeze), label: String(localized: "Compress"), accessibilityLabel: String(localized: "Compress")
    )

    /// «Свайп фото»: up keeps the photo and puts it in an album, down shares it.
    /// Compressing waits off the board until the user puts it on a swipe.
    static let photos = SwipeDeckStyle(
        left: delete,
        right: keep,
        up: moments,
        down: share,
        cardHint: String(localized: "Swipe left to delete, right to keep, up to add to an album, down to share"),
        trashHint: .photos
    )

    /// «Свайп видео»: the same actions, for videos.
    static let videos = SwipeDeckStyle(
        left: delete,
        right: keep,
        up: moments,
        down: share,
        cardHint: String(localized: "Swipe left to delete, right to keep, up to add to an album, down to share"),
        // The timeline runs along the bottom edge, under the date.
        captionLift: 18,
        // Compressing is the point of most video swipes, so it gets a button as well —
        // even while no swipe carries it.
        middleButton: .down,
        trashHint: .videos
    )

    /// Swiping through a grid that picks photos to delete («Мусорные», «Похожие»):
    /// left marks the photo for deletion, right keeps it. Nothing else.
    static let review = SwipeDeckStyle(
        left: delete,
        right: keep,
        up: delete,
        down: delete,
        cardHint: String(localized: "Swipe left to delete, right to keep"),
        allowsVertical: false
    )

    /// Swiping through a grid that picks what to compress: right picks it, left passes.
    static func compress(_ swatch: DS.Swatch, media: SwipeMediaKind, captionLift: CGFloat = 0) -> SwipeDeckStyle {
        let pass = SwipeActionStyle(
            swatch: .pass, icon: .symbol("xmark"), label: String(localized: "Skip"), accessibilityLabel: String(localized: "Don't Compress")
        )
        let pick = SwipeActionStyle(
            swatch: swatch, icon: .glyph(.squeeze), label: String(localized: "Compress"), accessibilityLabel: String(localized: "Compress")
        )
        return SwipeDeckStyle(
            left: pass,
            right: pick,
            up: pick,
            down: pick,
            cardHint: media == .photos
                ? String(localized: "Swipe right to compress the photo, left to skip")
                : String(localized: "Swipe right to compress the video, left to skip"),
            captionLift: captionLift,
            allowsVertical: false
        )
    }

    /// Swiping through Live Photos: right drops the motion, left passes.
    static func removeLive(_ swatch: DS.Swatch) -> SwipeDeckStyle {
        let pick = SwipeActionStyle(
            swatch: swatch, icon: .symbol("livephoto.slash"), label: String(localized: "No Live"), accessibilityLabel: String(localized: "Remove Live")
        )
        return SwipeDeckStyle(
            left: SwipeActionStyle(
                swatch: .pass, icon: .symbol("xmark"), label: String(localized: "Keep Live"), accessibilityLabel: String(localized: "Keep Live")
            ),
            right: pick,
            up: pick,
            down: pick,
            cardHint: String(localized: "Swipe right to remove Live, left to keep it"),
            allowsVertical: false
        )
    }
}

extension DS.Swatch {
    /// Soft slate — "leave as it is", a no that isn't a delete.
    static let pass = DS.Swatch.neutral
}

/// Flat round badge for a swipe action: the stamp on a card, the deck's buttons, the guide.
/// `fill` 1 is a solid swatch circle with an `onFill` icon; 0 is a neutral surface circle
/// with the icon in the swatch's `ink`. In between it cross-fades (buttons light up as a
/// card is dragged toward them). Flat colors only: cheap to redraw at every scale.
struct SwipeActionBadge: View {
    let icon: DSGlossyBadge.Icon
    let swatch: DS.Swatch
    var size: CGFloat
    var fill: CGFloat = 1

    var body: some View {
        ZStack {
            Circle().fill(DS.Palette.surface)
            Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1)
            glyph(color: swatch.ink)
            if fill > 0.001 {
                ZStack {
                    Circle().fill(swatch.fill)
                    glyph(color: swatch.onFill)
                }
                .opacity(Double(min(1, fill)))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func glyph(color: Color) -> some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size * 0.4, weight: .heavy, design: .rounded))
                .foregroundStyle(color)
        case .glyph(let glyph):
            DSGlyphView(glyph: glyph, size: size * 0.46, weight: 0.13, color: color)
        }
    }
}

/// What a deck holds, for sentences that name it.
enum SwipeMediaKind {
    case photos, videos
}
