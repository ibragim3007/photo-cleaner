package com.cleanme.core.ui.deck

import android.content.res.Resources
import androidx.annotation.StringRes
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.SwipeAction
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.model.SwipeGestureMap
import com.cleanme.core.resources.R

/** Horizontal and vertical signs of a direction. */
internal val SwipeDirection.dx: Int get() = when (this) { SwipeDirection.Left -> -1; SwipeDirection.Right -> 1; else -> 0 }
internal val SwipeDirection.dy: Int get() = when (this) { SwipeDirection.Up -> -1; SwipeDirection.Down -> 1; else -> 0 }

/** Look and wording of one swipe action. */
data class SwipeActionStyle(
    val swatch: Swatch,
    val glyph: DSGlyph,
    /** Stamp text on the card. */
    @param:StringRes val label: Int,
    /** For TalkBack. */
    @param:StringRes val description: Int = label,
)

/** The photo and video decks' look for each action, wherever it sits. */
val SwipeAction.style: SwipeActionStyle
    get() = when (this) {
        SwipeAction.Delete -> SwipeActionStyle(Swatch.Delete, DSGlyph.Cross, R.string.delete_2)
        SwipeAction.Keep -> SwipeActionStyle(Swatch.Keep, DSGlyph.HeartFill, R.string.keep_2)
        SwipeAction.Moments -> SwipeActionStyle(Swatch.Gold, DSGlyph.Images, R.string.to_album, R.string.add_to_album_2)
        SwipeAction.Share -> SwipeActionStyle(Swatch.Sky, DSGlyph.Share, R.string.share_2)
        SwipeAction.Compress -> SwipeActionStyle(Swatch.Grape, DSGlyph.Squeeze, R.string.compress_2)
    }

/** How it reads after “Swipe left to …”. */
@get:StringRes
val SwipeAction.phrase: Int
    get() = when (this) {
        SwipeAction.Delete -> R.string.delete
        SwipeAction.Keep -> R.string.keep
        SwipeAction.Moments -> R.string.add_to_album
        SwipeAction.Share -> R.string.share
        SwipeAction.Compress -> R.string.compress
    }

@get:StringRes
val SwipeDirection.phrase: Int
    get() = when (this) {
        SwipeDirection.Left -> R.string.left_4
        SwipeDirection.Right -> R.string.right
        SwipeDirection.Up -> R.string.up
        SwipeDirection.Down -> R.string.down
    }

/** One-time snackbar after the first swipe to delete: nothing is gone yet, and undo works. */
enum class SwipeTrashHint(val key: String, val swatch: Swatch, @param:StringRes val title: Int) {
    Photos("swipeTrashHint.photos", Swatch.Ocean, R.string.the_photo_isnt_deleted_yet),
    Videos("swipeTrashHint.videos", Swatch.Sunset, R.string.the_video_isnt_deleted_yet),
}

/**
 * What the swipe directions mean on a screen.
 *
 * `onSwipe`, `onUndo` and captions speak the screen's intent (left = delete…), not where the finger
 * went: a custom layout from the settings stays inside the deck.
 */
data class SwipeDeckStyle(
    private val looks: Map<SwipeDirection, SwipeActionStyle>,
    @param:StringRes private val hint: Int,
    /** A smaller button between delete and keep, for an action worth a tap too. */
    val middleButton: SwipeDirection? = null,
    val trashHint: SwipeTrashHint? = null,
    /** Up and down mean something here. Off, a card goes only left or right. */
    val allowsVertical: Boolean = true,
    /** A single quiet caption line, trash next to the buttons, no pile peeking out. */
    val isMinimal: Boolean = false,
    val gestures: SwipeGestureMap = SwipeGestureMap.Standard,
) {
    operator fun get(direction: SwipeDirection): SwipeActionStyle = looks.getValue(direction)

    /** What a swipe in [direction] means in the screen's terms. */
    fun intent(direction: SwipeDirection): SwipeDirection = if (allowsVertical) gestures.action(direction).intent else direction

    /** Where the finger goes for [intent]; `null` while that action is off the board. */
    fun direction(intent: SwipeDirection): SwipeDirection? =
        if (allowsVertical) gestures.direction(SwipeAction.of(intent)) else intent

    /** The swipe is exactly what the screen hears, not a share that ends as a keep. */
    fun speaksIntent(direction: SwipeDirection): Boolean {
        if (!allowsVertical) return true
        val action = gestures.action(direction)
        return SwipeAction.of(action.intent) == action
    }

    /** The button's look: its action wherever it sits, even off the board. */
    fun look(intent: SwipeDirection): SwipeActionStyle = direction(intent)?.let(::get) ?: SwipeAction.of(intent).style

    /** The same deck with the user's own layout. Decks that only go left and right keep theirs. */
    fun customized(map: SwipeGestureMap): SwipeDeckStyle = if (!allowsVertical) this else copy(
        looks = SwipeDirection.entries.associateWith { map.action(it).style }, gestures = map,
    )

    fun hint(resources: Resources): String {
        if (!allowsVertical || gestures.isStandard) return resources.getString(hint)
        val parts = SwipeDirection.entries.joinToString(", ") {
            resources.getString(R.string.to, resources.getString(it.phrase), resources.getString(gestures.action(it).phrase))
        }
        return resources.getString(R.string.swipe_2, parts)
    }

    companion object {
        private val standard = SwipeDirection.entries.associateWith { SwipeGestureMap.Standard.action(it).style }

        /** Up shares the photo, down puts it in an album. Compressing waits off the board. */
        val Photos = SwipeDeckStyle(
            standard, R.string.swipe_left_to_delete_right_to_keep_up,
            trashHint = SwipeTrashHint.Photos, isMinimal = true,
        )

        /** Compressing is the point of most video swipes, so it gets a button as well. */
        val Videos = Photos.copy(middleButton = SwipeDirection.Down, trashHint = SwipeTrashHint.Videos)

        /** Going through a grid that picks photos to delete: left marks, right keeps. */
        val Review = twoWay(SwipeAction.Delete.style, SwipeAction.Keep.style, R.string.swipe_left_to_delete_right_to)

        /** Going through a grid that picks what to compress: right picks, left passes. */
        fun compress(swatch: Swatch, media: MediaKind) = twoWay(
            SwipeActionStyle(Swatch.Neutral, DSGlyph.Cross, R.string.skip, R.string.dont_compress),
            SwipeActionStyle(swatch, DSGlyph.Squeeze, R.string.compress_2),
            if (media == MediaKind.Photo) R.string.swipe_right_to_compress_the_photo else R.string.swipe_right_to_compress_the_video,
        )

        /** Going through motion photos: right drops the motion, left passes. */
        fun removeMotion(swatch: Swatch) = twoWay(
            SwipeActionStyle(Swatch.Neutral, DSGlyph.Cross, R.string.keep_live),
            SwipeActionStyle(swatch, DSGlyph.Live, R.string.no_live, R.string.remove_live),
            R.string.swipe_right_to_remove_live_left,
        )

        private fun twoWay(left: SwipeActionStyle, right: SwipeActionStyle, @StringRes hint: Int) = SwipeDeckStyle(
            SwipeDirection.entries.associateWith { if (it == SwipeDirection.Left) left else right }, hint, allowsVertical = false,
        )
    }
}
