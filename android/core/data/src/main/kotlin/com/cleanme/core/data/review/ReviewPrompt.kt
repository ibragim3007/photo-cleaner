package com.cleanme.core.data.review

import androidx.annotation.StringRes
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.BuildInfo
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.resources.R
import java.time.Duration
import javax.inject.Inject
import javax.inject.Singleton

/**
 * When Home asks “Do you like CleanMe?”: only right after a cleanup of this run, once the app has
 * proved useful, and seldom.
 */
@Singleton
class ReviewPrompt @Inject constructor(
    private val store: KeyValueStore,
    private val progress: CleanupProgress,
    private val build: BuildInfo,
    private val time: AppTime,
    flags: LaunchFlags,
) {
    /** [pauseDays] before asking again. */
    enum class Answer(val id: String, val pauseDays: Long) { Yes("yes", 120), No("no", 180), Later("later", 60) }

    /** Cleanups already behind when the app was launched, or when it last asked. */
    private var handledCleanups = progress.stats.value.cleanups
    private var isForced = "reviewPrompt" in flags

    /** Whether to ask now. A `true` counts as asked, even if the app is closed before an answer. */
    fun claim(): Boolean {
        if (!isForced && !isDue()) return false
        isForced = false
        handledCleanups = progress.stats.value.cleanups
        store.put(ASKS, (store.int(ASKS) ?: 0) + 1)
        store.put(ASKED_AT, time.now())
        store.put(VERSION, build.versionName)
        record(Answer.Later)
        return true
    }

    fun record(answer: Answer) = store.put(ANSWER, answer.id)

    private fun isDue(): Boolean {
        val stats = progress.stats.value
        val first = stats.firstCleanup ?: return false
        if (stats.cleanups == handledCleanups || stats.cleanups < MIN_CLEANUPS || stats.freed < MIN_FREED) return false
        if (time.millis() - first < Duration.ofDays(1).toMillis() || (store.int(ASKS) ?: 0) >= MAX_ASKS) return false
        val askedAt = store.instant(ASKED_AT) ?: return true
        val answer = Answer.entries.firstOrNull { it.id == store.string(ANSWER) } ?: Answer.Later
        if (Duration.between(askedAt, time.now()) < Duration.ofDays(answer.pauseDays)) return false
        // Whoever answered hears it again only about another version.
        return answer == Answer.Later || store.string(VERSION) != build.versionName
    }

    companion object {
        const val MIN_CLEANUPS = 3
        const val MIN_FREED = 100_000_000L
        const val MAX_ASKS = 3
        private const val ASKS = "review.asks"
        private const val ASKED_AT = "review.askedAt"
        private const val ANSWER = "review.answer"
        private const val VERSION = "review.version"
    }
}

/** Why someone doesn't like the app: the chips of the feedback sheet. */
enum class FeedbackReason(
    val id: String,
    @param:StringRes val title: Int,
    /** The input's placeholder once the chip is picked: a question that's easy to answer. */
    @param:StringRes val question: Int,
) {
    Limits("limits", R.string.too_many_limits, R.string.which_limit_gets_in_your_way),
    Price("price", R.string.too_expensive, R.string.what_price_would_feel_fair),
    Confusing("confusing", R.string.hard_to_use, R.string.where_did_you_get_stuck),
    Slow("slow", R.string.slow_or_freezes, R.string.what_were_you_doing_when_it),
    WrongPhotos("wrong_photos", R.string.wrong_photos, R.string.what_did_it_pick_by_mistake),
    LittleSpace("little_space", R.string.freed_too_little, R.string.what_did_you_expect_to_clean),
    Trust("trust", R.string.afraid_to_lose_photos, R.string.what_would_make_you_feel_safe),
    Missing("missing", R.string.missing_a_feature, R.string.what_should_we_add),
}
