package com.cleanme.core.data.activity

import com.cleanme.core.common.AppJson
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.model.AppMode
import java.time.Instant
import java.time.temporal.ChronoUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer

/** What people do in the app besides freeing space: the counters behind the achievements. */
@Serializable
data class ActivityRecord(
    val lastVisit: Long? = null,
    /** Days in a row the app was opened, up to the last visit. */
    val streak: Int = 0,
    /** The longest one: what's earned stays earned after a missed day. */
    val bestStreak: Int = 0,
    val modes: Set<String> = emptySet(),
    val albums: Int = 0,
    val shared: Int = 0,
    val tournaments: Int = 0,
    /** Ever put into the vault. Taking things out doesn't lower it. */
    val hidden: Int = 0,
    /** Files made lighter from another app's share sheet. */
    val compressedFromShare: Int = 0,
    /** [Achievement.id] → when it was earned. */
    val dates: Map<String, Long> = emptyMap(),
    /** What the person has already been congratulated on. */
    val celebrated: Set<String> = emptySet(),
) {
    fun progress(freed: Long) = AchievementProgress(
        mapOf(
            AchievementTrack.Space to freed, AchievementTrack.Streak to bestStreak.toLong(), AchievementTrack.Modes to modes.size.toLong(),
            AchievementTrack.FromShare to compressedFromShare.toLong(), AchievementTrack.Albums to albums.toLong(), AchievementTrack.Sharing to shared.toLong(),
            AchievementTrack.Tournament to tournaments.toLong(), AchievementTrack.Vault to hidden.toLong(),
        ),
        streak.toLong(),
    )
}

/** Keeps [Activity]. Each change also dates the achievements it reached. */
@Singleton
class ActivityLog @Inject constructor(private val store: KeyValueStore, private val time: AppTime) {
    private val state = MutableStateFlow(
        store.string(KEY)?.let { runCatching { AppJson.decodeFromString(ActivityRecord.serializer(), it) }.getOrNull() } ?: ActivityRecord(),
    )
    val activity: StateFlow<ActivityRecord> = state.asStateFlow()

    fun install(lifecycle: AppLifecycle) = lifecycle.add(object : AppLifecycle.Listener {
        override fun onForeground() = visited()
    })

    /** The app is in front of the person. The first time in a day adds to the streak. */
    fun visited() {
        val old = state.value
        val now = time.now()
        val days = old.lastVisit?.let { ChronoUnit.DAYS.between(time.dateOf(Instant.ofEpochMilli(it)), time.dateOf(now)) }
        val streak = when {
            days == 0L -> return
            days == 1L -> old.streak + 1
            // The clock went back: a flight west or a changed date. The streak isn't to blame.
            days != null && days < 0 -> old.streak
            else -> 1
        }
        change(AchievementTrack.Streak) { it.copy(lastVisit = now.toEpochMilli(), streak = streak, bestStreak = maxOf(it.bestStreak, streak)) }
    }

    /** A mode was opened; also a visit, for an app left open over midnight. */
    fun opened(mode: AppMode) {
        visited()
        change(AchievementTrack.Modes) { it.copy(modes = it.modes + mode.id) }
    }

    /** Photos and videos put into albums; `-1` when it's undone. */
    fun filed(count: Int = 1) = change(AchievementTrack.Albums) { it.copy(albums = (it.albums + count).coerceAtLeast(0)) }
    fun shared(count: Int = 1) = change(AchievementTrack.Sharing) { it.copy(shared = it.shared + count) }

    /** Series and cups played to the winner; `-1` when the deciding answer is taken back. */
    fun playedTournament(count: Int = 1) = change(AchievementTrack.Tournament) { it.copy(tournaments = (it.tournaments + count).coerceAtLeast(0)) }
    fun hidden(count: Int) = change(AchievementTrack.Vault) { it.copy(hidden = it.hidden + count) }
    fun compressedFromShare(count: Int) = change(AchievementTrack.FromShare) { it.copy(compressedFromShare = it.compressedFromShare + count) }

    /** The space itself is counted by [com.cleanme.core.data.cleanup.CleanupProgress]. */
    internal fun freed(before: Long, after: Long) = save(dated(state.value, AchievementTrack.Space, before, after))

    fun celebrated(achievements: Collection<Achievement>) = save(state.value.let { it.copy(celebrated = it.celebrated + achievements.map(Achievement::id)) })
    fun reset() = save(ActivityRecord())

    private fun change(track: AchievementTrack, update: (ActivityRecord) -> ActivityRecord) {
        val old = state.value
        val new = update(old)
        save(dated(new, track, old.progress(0).value(track), new.progress(0).value(track)))
    }

    /** Dates whatever the track passed on its way from one value to another. */
    private fun dated(activity: ActivityRecord, track: AchievementTrack, before: Long, after: Long): ActivityRecord {
        val reached = Achievement.all(track).filter { it.goal in before + 1..after }
        return if (reached.isEmpty()) activity else activity.copy(dates = activity.dates + reached.associate { it.id to time.millis() })
    }

    private fun save(activity: ActivityRecord) {
        if (activity == state.value) return
        state.value = activity
        store.put(KEY, AppJson.encodeToString(ActivityRecord.serializer(), activity))
    }

    private companion object {
        const val KEY = "activity"
    }
}
