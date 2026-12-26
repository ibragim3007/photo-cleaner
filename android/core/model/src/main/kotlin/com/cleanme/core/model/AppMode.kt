package com.cleanme.core.model

/** A cleaning mode on Home. [id] is what analytics and notifications call it, the same as on iOS. */
enum class AppMode(val id: String) {
    SwipePhotos("swipePhotos"),
    SwipeVideos("swipeVideos"),
    CompressVideos("compressVideos"),
    CompressPhotos("compressPhotos"),
    LivePhotos("livePhotos"),
    SimilarPhotos("similarPhotos"),
    JunkPhotos("junkPhotos"),
    Tournament("tournament"),
    ;

    companion object {
        fun of(id: String?): AppMode? = entries.firstOrNull { it.id == id }
    }
}
