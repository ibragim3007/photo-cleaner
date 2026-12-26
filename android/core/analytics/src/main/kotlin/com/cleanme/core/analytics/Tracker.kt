package com.cleanme.core.analytics

/** Where events go. Parameters are strings and whole numbers. */
interface Tracker {
    /** [notForFirebase]: parameters only our own server gets. */
    fun track(name: String, params: Map<String, Any> = emptyMap(), notForFirebase: Set<String> = emptySet())

    /** Counts a swipe. They're many, so they leave together. */
    fun countSwipe(media: String, toDelete: Boolean)
}

/** For tests and previews. */
class RecordingTracker : Tracker {
    val events = mutableListOf<Pair<String, Map<String, Any>>>()

    override fun track(name: String, params: Map<String, Any>, notForFirebase: Set<String>) {
        events += name to params
    }

    override fun countSwipe(media: String, toDelete: Boolean) = Unit
}
