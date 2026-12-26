package com.cleanme.core.compress

import com.cleanme.core.resources.R
import androidx.annotation.StringRes

/** Why a file couldn't be compressed, in words for the user. */
enum class CompressError(@param:StringRes val message: Int) {
    PhotoUnavailable(R.string.photo_unavailable),
    VideoUnavailable(R.string.video_unavailable),
    NoVideoTrack(R.string.the_file_has_no_video_track),
    Unsupported(R.string.format_not_supported),
    NotEnoughSpace(R.string.not_enough_space_on_your_device),
    Motion(R.string.couldnt_save_the_motion_photo),
    MotionRemoval(R.string.couldnt_remove_live),
    Unknown(R.string.couldnt_compress),
}

class CompressException(val error: CompressError, cause: Throwable? = null) : Exception(error.name, cause)
