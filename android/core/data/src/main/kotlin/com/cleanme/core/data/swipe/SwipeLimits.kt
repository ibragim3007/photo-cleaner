package com.cleanme.core.data.swipe

import android.content.Context
import com.cleanme.core.common.BuildInfo
import com.google.firebase.FirebaseApp
import com.google.firebase.remoteconfig.FirebaseRemoteConfig
import com.google.firebase.remoteconfig.remoteConfigSettings
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * The free swipe economy's numbers. Days in a row grow the daily portion; tiers replace each other:
 *
 * | Day of the streak | Portion            |
 * |-------------------|--------------------|
 * | 1 (or after a gap)| base               |
 * | 2                 | base + day-2 bonus |
 * | 3–6               | base + day-3 bonus |
 * | 7 and on          | base + day-7 bonus |
 *
 * The very first gift adds a welcome bonus on top, which doesn't burn at midnight.
 */
data class SwipeLimits(
    val freeDaily: Int = 100,
    val welcomeBonus: Int = 50,
    val streakBonusDay2: Int = 25,
    val streakBonusDay3: Int = 50,
    val streakBonusDay7: Int = 100,
) {
    fun dailyPortion(streakDay: Int): Int = freeDaily + streakBonus(streakDay)

    fun streakBonus(streakDay: Int): Int = when {
        streakDay <= 1 -> 0
        streakDay == 2 -> streakBonusDay2
        streakDay <= 6 -> streakBonusDay3
        else -> streakBonusDay7
    }

    /** The biggest daily portion: a 7-day streak. */
    val maxDailyPortion: Int get() = dailyPortion(7)

    companion object {
        /** The streak days where the portion steps up: the ladder the gift shows. */
        val TierDays = listOf(1, 2, 3, 7)
    }
}

/** Tunes [SwipeLimits] from Firebase Remote Config without a new build; the defaults hold without it. */
@Singleton
class SwipeLimitsSource @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val build: BuildInfo,
) {
    private val state = MutableStateFlow(SwipeLimits())
    val limits: StateFlow<SwipeLimits> = state.asStateFlow()

    /** Applies the last fetched values right away, then fetches fresh ones. Call once, at launch. */
    fun start() {
        if (FirebaseApp.getApps(context).isEmpty()) return
        val config = FirebaseRemoteConfig.getInstance()
        config.setConfigSettingsAsync(remoteConfigSettings { minimumFetchIntervalInSeconds = if (build.isDebug) 0 else 3600 })
        val defaults = SwipeLimits()
        config.setDefaultsAsync(
            mapOf(
                FREE to defaults.freeDaily, WELCOME to defaults.welcomeBonus, DAY2 to defaults.streakBonusDay2,
                DAY3 to defaults.streakBonusDay3, DAY7 to defaults.streakBonusDay7,
            ),
        ).addOnCompleteListener {
            apply(config)
            config.fetchAndActivate().addOnCompleteListener { apply(config) }
        }
    }

    private fun apply(config: FirebaseRemoteConfig) {
        // Guard against a typo in the console: keep numbers sane, and the tiers climbing.
        fun value(key: String, least: Int) = config.getLong(key).coerceIn(least.toLong(), 10_000).toInt()
        val day2 = value(DAY2, 0)
        val day3 = value(DAY3, day2)
        state.value = SwipeLimits(value(FREE, 5), value(WELCOME, 0), day2, day3, value(DAY7, day3))
    }

    private companion object {
        const val FREE = "swipe_limit_free"
        const val WELCOME = "swipe_welcome_bonus"
        const val DAY2 = "swipe_streak_bonus_day2"
        const val DAY3 = "swipe_streak_bonus_day3"
        const val DAY7 = "swipe_streak_bonus_day7"
    }
}
