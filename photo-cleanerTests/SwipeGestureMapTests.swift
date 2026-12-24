import Foundation
import Testing
@testable import photo_cleaner

/// Four swipes carry four of the five actions; «Поделиться» takes compress's place by default.
@MainActor
struct SwipeGestureMapTests {
    @Test func standardLayoutSharesUpAndLeavesCompressOff() {
        let map = SwipeGestureMap.standard
        #expect(map.action(for: .left) == .delete)
        #expect(map.action(for: .right) == .keep)
        #expect(map.action(for: .up) == .share)
        #expect(map.action(for: .down) == .moments)
        #expect(map.direction(for: .compress) == nil)
    }

    @Test func puttingTheOffBoardActionOnASwipeTakesTheOldOneOff() {
        var map = SwipeGestureMap.standard
        map.assign(.compress, to: .up)
        #expect(map.action(for: .up) == .compress)
        #expect(map.direction(for: .share) == nil)
        #expect(!map.isStandard)
    }

    @Test func twoActionsOnTheBoardTradePlaces() {
        var map = SwipeGestureMap.standard
        map.assign(.share, to: .left)
        #expect(map.action(for: .left) == .share)
        #expect(map.action(for: .up) == .delete)
        #expect(map.direction(for: .compress) == nil)
    }

    /// The decks write their default look out by hand: it has to say what the map does.
    @Test func defaultDecksLookLikeTheStandardLayout() {
        for deck in [SwipeDeckStyle.photos, .videos] {
            for direction in SwipeDirection.allCases {
                #expect(deck[direction].label == SwipeGestureMap.standard.action(for: direction).style.label)
            }
        }
    }

    @Test func sharingEndsAsAKeep() {
        #expect(SwipeAction.share.intent == .right)
        var map = SwipeGestureMap.standard
        map.assign(.share, to: .left)
        let style = SwipeDeckStyle.photos.customized(map)
        #expect(style.intent(of: .left) == .right)
        #expect(!style.speaksIntent(at: .left))
        // Delete moved up; keep is where it was.
        #expect(style.direction(for: .left) == .up)
        #expect(style.direction(for: .right) == .right)
        // Compress is off the board: its button throws on its own.
        #expect(style.direction(for: .down) == nil)
    }

    @Test func aSavedLayoutFromBeforeSharingStillLoads() {
        let defaults = UserDefaults(suiteName: "SwipeGestureMapTests.\(UUID().uuidString)")!
        defaults.set(["left": "keep", "right": "delete", "up": "moments", "down": "compress"], forKey: "swipeGestures")
        let gestures = SwipeGestures(defaults: defaults)
        #expect(gestures.map.action(for: .left) == .keep)
        #expect(gestures.map.action(for: .down) == .compress)
        #expect(gestures.map.direction(for: .share) == nil)
    }

    @Test func aBrokenSavedLayoutFallsBackToStandard() {
        let defaults = UserDefaults(suiteName: "SwipeGestureMapTests.\(UUID().uuidString)")!
        defaults.set(["left": "keep", "right": "keep", "up": "moments", "down": "compress"], forKey: "swipeGestures")
        #expect(SwipeGestures(defaults: defaults).map == .standard)
    }
}
