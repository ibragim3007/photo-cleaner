package com.cleanme.core.data.cleanup

import com.cleanme.core.common.AppJson
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.settings.OnboardingStore
import java.time.Instant
import java.time.YearMonth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer

/** Everything the app has freed so far, and by what. */
@Serializable
data class CleanupStats(
    val freed: Long = 0,
    /** Cleanups and compressions that freed something, the onboarding try-out aside. */
    val cleanups: Int = 0,
    val firstCleanup: Long? = null,
    val deletedFiles: Int = 0,
    val compressionSaved: Long = 0,
    val compressedFiles: Int = 0,
    val biggest: Long = 0,
    /** `202612` → bytes. */
    val byMonth: Map<Int, Long> = emptyMap(),
) {
    data class Month(val month: YearMonth, val bytes: Long)

    /** Months with anything freed, latest first. */
    val months: List<Month>
        get() = byMonth.entries.sortedByDescending { it.key }.map { Month(YearMonth.of(it.key / 100, it.key % 100), it.value) }
}

/**
 * Counts what was won: media deleted, or originals swapped for lighter copies. Moving media into
 * the vault isn't cleaning and doesn't count.
 */
@Singleton
class CleanupProgress @Inject constructor(
    private val store: KeyValueStore,
    private val onboarding: OnboardingStore,
    private val activity: ActivityLog,
    private val time: AppTime,
) {
    enum class Source { Deletion, Compression }

    private val state = MutableStateFlow(
        store.string(KEY)?.let { runCatching { AppJson.decodeFromString(CleanupStats.serializer(), it) }.getOrNull() } ?: CleanupStats(),
    )
    val stats: StateFlow<CleanupStats> = state.asStateFlow()

    fun record(bytes: Long, files: Int, source: Source) {
        if (bytes <= 0) return
        val now = time.now()
        val month = YearMonth.from(now.atZone(time.zone())).let { it.year * 100 + it.monthValue }
        val old = state.value
        val counts = onboarding.isCompleted
        save(
            old.copy(
                freed = old.freed + bytes,
                cleanups = old.cleanups + if (counts) 1 else 0,
                firstCleanup = old.firstCleanup ?: now.toEpochMilli().takeIf { counts },
                deletedFiles = old.deletedFiles + if (source == Source.Deletion) files else 0,
                compressionSaved = old.compressionSaved + if (source == Source.Compression) bytes else 0,
                compressedFiles = old.compressedFiles + if (source == Source.Compression) files else 0,
                biggest = maxOf(old.biggest, bytes),
                byMonth = old.byMonth + (month to (old.byMonth[month] ?: 0) + bytes),
            ),
        )
        activity.freed(old.freed, old.freed + bytes)
    }

    fun reset() = save(CleanupStats())

    /** Debug: pretend this much was freed. */
    fun replaceForTesting(stats: CleanupStats) = save(stats)

    private fun save(stats: CleanupStats) {
        state.value = stats
        store.put(KEY, AppJson.encodeToString(CleanupStats.serializer(), stats))
    }

    private companion object {
        const val KEY = "cleanup.stats"
    }
}

/** Home's header: what's still worth freeing and how far the cleanup has come. */
data class CleanupStanding(
    /** The library estimate: the same figure the onboarding report gave. */
    val reclaimable: Long,
    val freed: Long,
    /** Home is suggesting a cleanup right below: “All clean” would argue with it. */
    val hasSuggestion: Boolean = false,
) {
    val isClean: Boolean get() = reclaimable < WORTH_MENTIONING && !(hasSuggestion && reclaimable > 0)

    /** Share of “freed + still to free” that's already done; full once it's clean. */
    val progress: Float
        get() = when {
            isClean -> 1f
            reclaimable + freed > 0 -> freed.toFloat() / (reclaimable + freed)
            else -> 0f
        }

    companion object {
        /** Below this the library is already in good shape. */
        const val WORTH_MENTIONING = 50_000_000L

        /** From 100 MB to 1 GB the figure is an estimate in tens: 338 MB → “340 MB”. */
        fun rounded(bytes: Long): Long =
            if (bytes in 100_000_000 until 1_000_000_000) (bytes + 5_000_000) / 10_000_000 * 10_000_000 else bytes
    }
}

/**
 * Deleting only moves items to the trash: the space comes back after 30 days or once the user
 * empties it. The app remembers what it sent there, so a reminder can say how much is waiting.
 */
@Singleton
class TrashLedger @Inject constructor(private val store: KeyValueStore, private val time: AppTime) {
    @Serializable
    private data class Entry(val date: Long, val bytes: Long)

    @Serializable
    private data class State(
        val entries: List<Entry> = emptyList(),
        /** Deletions up to this moment were already covered by a reminder that fired. */
        val remindedUpTo: Long = 0,
        val scheduledFor: Long? = null,
        val scheduledCovers: Long = 0,
    )

    data class Waiting(val bytes: Long, val oldest: Instant, val latest: Instant)

    private val changes = MutableStateFlow(0)
    val revision: StateFlow<Int> = changes.asStateFlow()

    fun record(bytes: Long) {
        if (bytes > 0) update { it.copy(entries = fresh(it) + Entry(time.millis(), bytes)) }
    }

    /** Bytes still sitting in the trash that no reminder has covered yet. */
    fun pending(): Waiting? {
        val state = load()
        val fired = state.scheduledFor?.takeIf { it <= time.millis() }
        if (fired != null) update { it.copy(remindedUpTo = it.scheduledCovers, scheduledFor = null) }
        return waiting(load().let { s -> fresh(s).filter { it.date > s.remindedUpTo } })
    }

    /** A reminder for deletions up to [covers] is set for [fireAt]. */
    fun noteScheduled(covers: Instant, fireAt: Instant) =
        update { it.copy(scheduledCovers = covers.toEpochMilli(), scheduledFor = fireAt.toEpochMilli()) }

    private fun waiting(entries: List<Entry>): Waiting? = if (entries.isEmpty()) null else Waiting(
        entries.sumOf { it.bytes }, Instant.ofEpochMilli(entries.minOf { it.date }), Instant.ofEpochMilli(entries.maxOf { it.date }),
    )

    private fun fresh(state: State) = state.entries.filter { it.date > time.millis() - KEPT_MS }
    private fun load(): State =
        store.string(KEY)?.let { runCatching { AppJson.decodeFromString(State.serializer(), it) }.getOrNull() } ?: State()

    private inline fun update(change: (State) -> State) {
        store.put(KEY, AppJson.encodeToString(State.serializer(), change(load())))
        changes.value++
    }

    companion object {
        const val DAYS = 30
        private const val KEPT_MS = DAYS * 86_400_000L
        private const val KEY = "trash.ledger"
    }
}
