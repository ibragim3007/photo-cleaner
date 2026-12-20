import Observation
import SwiftUI

/// The four things a swipe does on «Свайп фото» and «Свайп видео».
enum SwipeAction: String, CaseIterable, Identifiable {
    case delete, keep, moments, compress

    var id: String { rawValue }

    /// The direction the screens speak in: where the action sits by default.
    /// Screens and their undo history only ever see this, whatever the user set.
    var intent: SwipeDirection {
        switch self {
        case .delete: .left
        case .keep: .right
        case .moments: .up
        case .compress: .down
        }
    }

    init(intent: SwipeDirection) {
        switch intent {
        case .left: self = .delete
        case .right: self = .keep
        case .up: self = .moments
        case .down: self = .compress
        }
    }

    /// Badge, colors and stamp — the same look the decks use.
    var style: SwipeActionStyle { SwipeDeckStyle.photos[intent] }

    /// How it reads after «Свайп влево — …».
    var phrase: String {
        switch self {
        case .delete: String(localized: "delete")
        case .keep: String(localized: "keep")
        case .moments: String(localized: "add to\u{00A0}album")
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

/// Which action sits on which direction. Always all four, each once.
struct SwipeGestureMap: Equatable {
    private var actions: [SwipeDirection: SwipeAction]

    static let standard = SwipeGestureMap(actions: Dictionary(
        uniqueKeysWithValues: SwipeAction.allCases.map { ($0.intent, $0) }
    ))

    var isStandard: Bool { self == .standard }

    func action(for direction: SwipeDirection) -> SwipeAction {
        actions[direction] ?? SwipeAction(intent: direction)
    }

    func direction(for action: SwipeAction) -> SwipeDirection {
        actions.first { $0.value == action }?.key ?? action.intent
    }

    /// Puts `action` on `direction`; whatever was there moves to where `action` was.
    mutating func assign(_ action: SwipeAction, to direction: SwipeDirection) {
        let from = self.direction(for: action)
        guard from != direction else { return }
        actions[from] = self.action(for: direction)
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
        guard Set(actions.values).count == SwipeAction.allCases.count else { return nil }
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
