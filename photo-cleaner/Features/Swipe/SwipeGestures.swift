import Observation
import SwiftUI

/// The things a swipe can do on «Свайп фото» and «Свайп видео». Four directions carry
/// four of them; the fifth waits off the board until the user picks it in «Настройки → Свайпы».
enum SwipeAction: String, CaseIterable, Identifiable {
    case delete, keep, moments, share, compress

    var id: String { rawValue }

    /// What the screens hear once the swipe counts: `.left` = delete, `.right` = keep,
    /// `.up` = album, `.down` = compress. Screens and their undo history only ever see this.
    /// Sharing ends as a keep: the photo goes to the share sheet and stays in the library.
    var intent: SwipeDirection {
        switch self {
        case .delete: .left
        case .keep, .share: .right
        case .moments: .up
        case .compress: .down
        }
    }

    /// Where it sits out of the box; nil while it's off the board.
    var standardDirection: SwipeDirection? {
        switch self {
        case .delete: .left
        case .keep: .right
        case .share: .up
        case .moments: .down
        case .compress: nil
        }
    }

    /// The action the screen means by `intent` (never `.share`, which only ends as a keep).
    init(intent: SwipeDirection) {
        switch intent {
        case .left: self = .delete
        case .right: self = .keep
        case .up: self = .moments
        case .down: self = .compress
        }
    }

    /// Badge, colors and stamp — the same look the decks use.
    var style: SwipeActionStyle { SwipeDeckStyle.look(of: self) }

    /// How it reads after «Свайп влево — …».
    var phrase: String {
        switch self {
        case .delete: String(localized: "delete")
        case .keep: String(localized: "keep")
        case .moments: String(localized: "add to\u{00A0}album")
        case .share: String(localized: "share")
        case .compress: String(localized: "compress")
        }
    }
}

extension SwipeDirection {
    /// «влево», «вверх»… — after «Свайп».
    var phrase: String {
        switch self {
        case .left: String(localized: "left")
        case .right: String(localized: "right")
        case .up: String(localized: "up")
        case .down: String(localized: "down")
        }
    }
}

/// Which action sits on which direction: every direction carries one, each a different one,
/// so one action is always off the board.
struct SwipeGestureMap: Equatable {
    private var actions: [SwipeDirection: SwipeAction]

    static let standard = SwipeGestureMap(actions: Dictionary(
        uniqueKeysWithValues: SwipeAction.allCases.compactMap { action in action.standardDirection.map { ($0, action) } }
    ))

    var isStandard: Bool { self == .standard }

    func action(for direction: SwipeDirection) -> SwipeAction {
        actions[direction] ?? SwipeAction(intent: direction)
    }

    /// Nil while `action` is off the board.
    func direction(for action: SwipeAction) -> SwipeDirection? {
        actions.first { $0.value == action }?.key
    }

    /// Puts `action` on `direction`; whatever was there moves to where `action` was —
    /// off the board, if that's where `action` came from.
    mutating func assign(_ action: SwipeAction, to direction: SwipeDirection) {
        let displaced = self.action(for: direction)
        guard displaced != action else { return }
        if let from = self.direction(for: action) {
            actions[from] = displaced
        }
        actions[direction] = action
    }

    // MARK: Storage

    fileprivate var stored: [String: String] {
        Dictionary(uniqueKeysWithValues: actions.map { ($0.key.storageKey, $0.value.rawValue) })
    }

    fileprivate init(actions: [SwipeDirection: SwipeAction]) {
        self.actions = actions
    }

    /// Nil unless it's a full, valid layout.
    fileprivate init?(stored: [String: String]) {
        var actions: [SwipeDirection: SwipeAction] = [:]
        for direction in SwipeDirection.allCases {
            guard let raw = stored[direction.storageKey], let action = SwipeAction(rawValue: raw) else { return nil }
            actions[direction] = action
        }
        guard Set(actions.values).count == SwipeDirection.allCases.count else { return nil }
        self.actions = actions
    }
}

private extension SwipeDirection {
    var storageKey: String {
        switch self {
        case .left: "left"
        case .right: "right"
        case .up: "up"
        case .down: "down"
        }
    }
}

/// The user's swipe layout, set in «Настройки → Свайпы». Shared by the photo and video decks.
@Observable
final class SwipeGestures {
    static let shared = SwipeGestures()

    private(set) var map: SwipeGestureMap {
        didSet { save() }
    }

    private static let key = "swipeGestures"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.dictionary(forKey: Self.key) as? [String: String]
        map = stored.flatMap { SwipeGestureMap(stored: $0) } ?? .standard
    }

    func assign(_ action: SwipeAction, to direction: SwipeDirection) {
        map.assign(action, to: direction)
    }

    func reset() {
        map = .standard
    }

    private func save() {
        if map.isStandard {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(map.stored, forKey: Self.key)
        }
    }
}
