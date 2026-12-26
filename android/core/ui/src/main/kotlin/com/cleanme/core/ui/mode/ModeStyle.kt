package com.cleanme.core.ui.mode

import androidx.annotation.StringRes
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R

@get:StringRes
val AppMode.title: Int
    get() = when (this) {
        AppMode.SwipePhotos -> R.string.swipe_photos
        AppMode.SwipeVideos -> R.string.swipe_videos
        AppMode.CompressPhotos -> R.string.compress_photos_2
        AppMode.CompressVideos -> R.string.compress_videos_2
        AppMode.SimilarPhotos -> R.string.similar_2
        AppMode.JunkPhotos -> R.string.junk_photos_2
        AppMode.LivePhotos -> R.string.live_to_still
        AppMode.Tournament -> R.string.photo_tournament
    }

/** One line for TalkBack. */
@get:StringRes
val AppMode.hint: Int
    get() = when (this) {
        AppMode.SwipePhotos -> R.string.swipe_left_to_delete_a_photo
        AppMode.SwipeVideos -> R.string.swipe_left_to_delete_a_video
        AppMode.CompressPhotos -> R.string.makes_photos_smaller_and_keeps_them
        AppMode.CompressVideos -> R.string.makes_videos_smaller
        AppMode.SimilarPhotos -> R.string.finds_duplicates_and_similar_photos_and
        AppMode.JunkPhotos -> R.string.finds_blurry_dark_and_accidental_shots
        AppMode.LivePhotos -> R.string.turns_motion_photos_into_regular_photos
        AppMode.Tournament -> R.string.shows_two_photos_at_a_time
    }

val AppMode.swatch: Swatch
    get() = when (this) {
        AppMode.SwipePhotos -> Swatch.Ocean
        AppMode.SwipeVideos -> Swatch.Sunset
        AppMode.CompressPhotos -> Swatch.Sky
        AppMode.CompressVideos -> Swatch.Grape
        AppMode.SimilarPhotos -> Swatch.Lagoon
        AppMode.JunkPhotos -> Swatch.Amber
        AppMode.LivePhotos -> Swatch.Gold
        AppMode.Tournament -> Swatch.Sunset
    }

val AppMode.glyph: DSGlyph
    get() = when (this) {
        AppMode.SwipePhotos -> DSGlyph.Cards
        AppMode.SwipeVideos -> DSGlyph.Video
        AppMode.CompressPhotos, AppMode.CompressVideos -> DSGlyph.Squeeze
        AppMode.SimilarPhotos -> DSGlyph.Copies
        AppMode.JunkPhotos -> DSGlyph.Trash
        AppMode.LivePhotos -> DSGlyph.Live
        AppMode.Tournament -> DSGlyph.Trophy
    }
