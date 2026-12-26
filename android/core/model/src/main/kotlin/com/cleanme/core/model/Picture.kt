package com.cleanme.core.model

/** A picture to show: the user's own, or a bundled one in demos. */
sealed interface Picture {
    data class Library(val item: MediaItem) : Picture

    /** [name] of a drawable shipped with the app, e.g. `story_pug`. */
    data class Bundled(val name: String) : Picture
}
