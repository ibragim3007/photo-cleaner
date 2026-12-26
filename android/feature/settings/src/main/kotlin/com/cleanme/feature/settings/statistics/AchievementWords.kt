package com.cleanme.feature.settings.statistics

import android.content.res.Resources
import com.cleanme.core.data.activity.Achievement
import com.cleanme.core.data.activity.AchievementProgress
import com.cleanme.core.data.activity.AchievementSection
import com.cleanme.core.data.activity.AchievementTrack
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R

internal val AchievementSection.title: Int
    get() = when (this) {
        AchievementSection.Space -> R.string.space_freed
        AchievementSection.Streak -> R.string.days_in_a_row
        AchievementSection.Explore -> R.string.exploring_the_app
        AchievementSection.Albums -> R.string.sorting_into_albums
        AchievementSection.Sharing -> R.string.sharing_photos
        AchievementSection.Tournament -> R.string.photo_tournament
        AchievementSection.Vault -> R.string.hiding_in_the_vault
    }

/** A badge's name and the words of praise once it's earned. */
internal class AchievementWords(val title: Int, val detail: Int)

internal val Achievement.words: AchievementWords
    get() = when (this) {
        Achievement.Feather -> AchievementWords(R.string.light_as_a_feather, R.string.the_first_clutter_is_gone_and)
        Achievement.Plane -> AchievementWords(R.string.first_flight, R.string.half_a_gigabyte_gone_youre_off)
        Achievement.Kite -> AchievementWords(R.string.fair_wind, R.string.a_whole_gigabyte_now_the_wind)
        Achievement.Balloon -> AchievementWords(R.string.up_and_away, R.string.room_for_a_whole_vacation_in)
        Achievement.Mountain -> AchievementWords(R.string.on_top, R.string.as_much_as_the_entire_free)
        Achievement.Cloud -> AchievementWords(R.string.cloud_nine, R.string.ten_gigabytes_gone_pure_lightness)
        Achievement.Rocket -> AchievementWords(R.string.liftoff, R.string.clutter_cant_keep_up_with_you)
        Achievement.Moon -> AchievementWords(R.string.moonwalk, R.string.one_small_swipe_for_you_one)
        Achievement.Planet -> AchievementWords(R.string.in_orbit, R.string.a_hundred_gigabytes_thats_most_of)
        Achievement.Infinity -> AchievementWords(R.string.endless_space, R.string.a_quarter_of_a_terabyte_theres)
        Achievement.Spark -> AchievementWords(R.string.first_spark, R.string.three_days_in_a_row_the)
        Achievement.Week -> AchievementWords(R.string.full_week, R.string.seven_days_without_a_miss)
        Achievement.Campfire -> AchievementWords(R.string.on_fire, R.string.two_weeks_in_a_row_nothing)
        Achievement.Sunrise -> AchievementWords(R.string.thirty_sunrises, R.string.a_whole_month_every_single_day)
        Achievement.Dumbbell -> AchievementWords(R.string.iron_will, R.string.sixty_days_in_a_row_thats)
        Achievement.Crown -> AchievementWords(R.string.hundred_club, R.string.a_hundred_days_in_a_row)
        Achievement.Magnifier -> AchievementWords(R.string.curious, R.string.three_modes_tried_theres_more_to)
        Achievement.Compass -> AchievementWords(R.string.explorer, R.string.five_modes_behind_you_you_know)
        Achievement.Mosaic -> AchievementWords(R.string.full_set, R.string.youve_tried_every_mode_in_the)
        Achievement.Shortcut -> AchievementWords(R.string.shortcut, R.string.you_compressed_right_from_photos_without)
        Achievement.Stack -> AchievementWords(R.string.neat_stack, R.string.the_first_ten_are_where_they)
        Achievement.Frame -> AchievementWords(R.string.curator, R.string.fifty_photos_sorted_your_library_is)
        Achievement.Shelf -> AchievementWords(R.string.archivist, R.string.two_hundred_photos_sorted_now_you)
        Achievement.Bubble -> AchievementWords(R.string.look_at_this, R.string.good_shots_are_meant_to_be)
        Achievement.Circle -> AchievementWords(R.string.good_company, R.string.ten_photos_shared_your_friends_are)
        Achievement.Megaphone -> AchievementWords(R.string.to_the_world, R.string.fifty_photos_shared_youre_a_media)
        Achievement.Duel -> AchievementWords(R.string.first_duel, R.string.the_first_winner_has_been_chosen)
        Achievement.Medal -> AchievementWords(R.string.contender, R.string.ten_tournaments_you_have_an_eye)
        Achievement.Trophy -> AchievementWords(R.string.champion, R.string.thirty_tournaments_the_best_shots_all)
        Achievement.Padlock -> AchievementWords(R.string.secret_keeper, R.string.the_first_ten_secrets_are_safe)
        Achievement.Key -> AchievementWords(R.string.lock_and_key, R.string.fifty_files_under_lock_and_only)
        Achievement.Safe -> AchievementWords(R.string.top_secret, R.string.two_hundred_files_that_nobody_else)
    }

/** The figure under the badge: “500 MB”, “7 days”, “10 photos”. */
internal fun Achievement.goalText(strings: Resources): String = when (this) {
    Achievement.Mosaic -> strings.getString(R.string.all_modes)
    Achievement.Shortcut -> strings.getString(R.string.compress_from_photos)
    else -> amount(strings)
}

private fun Achievement.amount(strings: Resources): String {
    val count = goal.toInt()
    val words = when (track) {
        AchievementTrack.Space -> return bytesText(strings)
        AchievementTrack.Streak -> R.plurals.days
        AchievementTrack.Modes, AchievementTrack.FromShare -> R.plurals.modes
        AchievementTrack.Albums, AchievementTrack.Sharing -> R.plurals.photos
        AchievementTrack.Tournament -> R.plurals.tournaments
        AchievementTrack.Vault -> R.plurals.files
    }
    return strings.getQuantityString(words, count, count)
}

/** What to do to earn it. */
internal fun Achievement.howTo(strings: Resources): String {
    if (this == Achievement.Mosaic) return strings.getString(R.string.open_every_mode_in_the_app)
    val count = goal.toInt()
    val words = when (track) {
        AchievementTrack.Space -> return strings.getString(R.string.free_up_to_earn_it, bytesText(strings))
        AchievementTrack.FromShare -> return strings.getString(R.string.in_the_photos_app_tap_share)
        AchievementTrack.Streak -> R.plurals.open_the_app_days_in_a
        AchievementTrack.Modes -> R.plurals.open_different_modes_on_the_home
        AchievementTrack.Albums -> R.plurals.add_photos_or_videos_to_albums
        AchievementTrack.Sharing -> R.plurals.share_photos_or_videos_from_the
        AchievementTrack.Tournament -> R.plurals.finish_photo_tournaments_a_series_or
        AchievementTrack.Vault -> R.plurals.hide_photos_or_videos_in_your
    }
    return strings.getQuantityString(words, count, count)
}

/** How far it is: “320 MB to go” for the space, “7 / 10 photos” for the rest. */
internal fun Achievement.standing(progress: AchievementProgress, strings: Resources): String {
    val format = DSFormat(strings)
    val reached = progress.reached(this)
    return when (track) {
        AchievementTrack.Space -> strings.getString(R.string.to_go, format.bytes(goal - reached))
        // Done or not: nothing to count.
        AchievementTrack.FromShare -> goalText(strings)
        else -> "${format.number(reached.toInt())} / ${amount(strings)}"
    }
}

/** A round figure without decimals: “500 MB”, “3 GB”. */
private fun Achievement.bytesText(strings: Resources): String {
    val isGigabytes = goal >= 1_000_000_000
    val number = DSFormat(strings).number((goal / if (isGigabytes) 1_000_000_000 else 1_000_000).toInt())
    return strings.getString(if (isGigabytes) R.string.gb else R.string.mb, number)
}
