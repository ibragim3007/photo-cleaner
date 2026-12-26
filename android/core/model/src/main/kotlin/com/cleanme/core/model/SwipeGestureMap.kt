package com.cleanme.core.model

import kotlinx.serialization.Serializable

/**
 * The things a swipe can do. Four directions carry four of them; the fifth waits off the board
 * until the user picks it in Settings → Swipes.
 */
@Serializable
enum class SwipeAction {
    Delete, Keep, Moments, Share, Compress;

    /**
     * What the screens hear once the swipe counts: left = delete, right = keep, up = album, down =
     * compress. Screens and their undo history only ever see this. Sharing ends as a keep.
     */
    val intent: SwipeDirection
        get() = when (this) {
            Delete -> SwipeDirection.Left
            Keep, Share -> SwipeDirection.Right
            Moments -> SwipeDirection.Up
            Compress -> SwipeDirection.Down
        }

    companion object {
        /** The action a screen means by [intent] (never [Share], which only ends as a keep). */
        fun of(intent: SwipeDirection): SwipeAction = when (intent) {
            SwipeDirection.Left -> Delete
            SwipeDirection.Right -> Keep
            SwipeDirection.Up -> Moments
            SwipeDirection.Down -> Compress
        }
    }
}

/** Which action sits on which direction: each a different one, so one is always off the board. */
@Serializable
data class SwipeGestureMap(val left: SwipeAction, val right: SwipeAction, val up: SwipeAction, val down: SwipeAction) {
    val isStandard: Boolean get() = this == Standard
    val isValid: Boolean get() = setOf(left, right, up, down).size == 4

    fun action(direction: SwipeDirection): SwipeAction = when (direction) {
        SwipeDirection.Left -> left
        SwipeDirection.Right -> right
        SwipeDirection.Up -> up
        SwipeDirection.Down -> down
    }

    /** `null` while [action] is off the board. */
    fun direction(action: SwipeAction): SwipeDirection? = SwipeDirection.entries.firstOrNull { action(it) == action }

    /** Puts [action] on [direction]; whatever was there moves to where [action] was. */
    fun assigning(action: SwipeAction, direction: SwipeDirection): SwipeGestureMap {
        val displaced = action(direction)
        if (displaced == action) return this
        val from = direction(action)
        return (if (from == null) this else with(from, displaced)).with(direction, action)
    }

    private fun with(direction: SwipeDirection, action: SwipeAction) = when (direction) {
        SwipeDirection.Left -> copy(left = action)
        SwipeDirection.Right -> copy(right = action)
        SwipeDirection.Up -> copy(up = action)
        SwipeDirection.Down -> copy(down = action)
    }

    companion object {
        val Standard = SwipeGestureMap(SwipeAction.Delete, SwipeAction.Keep, SwipeAction.Share, SwipeAction.Moments)
    }
}
