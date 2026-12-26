package com.cleanme.core.analysis

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.JsonFile
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.model.MediaItem
import java.time.LocalDate
import java.time.ZoneId
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.ceil
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer

/**
 * What the user decided in Similar, by photo: work can stop at any group and pick up there later,
 * even after a rescan regroups the library.
 */
@Serializable
data class SimilarDecisions(
    /** Photos the user chose to keep: a group made only of these is done. */
    val kept: Set<Long> = emptySet(),
    /** Photos in groups the user has looked at. */
    val reviewed: Set<Long> = emptySet(),
    /** Photos the user made the best of their group. */
    val best: Set<Long> = emptySet(),
    /** Checked although the app suggested keeping them. */
    val selected: Set<Long> = emptySet(),
    /** Unchecked although the app suggested deleting them. */
    val unselected: Set<Long> = emptySet(),
) {
    fun isResolved(group: SimilarGroup) = group.photos.all { it.id in kept }
    fun isReviewed(group: SimilarGroup) = group.photos.all { it.id in reviewed }

    /**
     * The app suggests deleting everything but the best, minus what the user kept. [protected] is
     * the best photo of every group: the app must never suggest deleting a photo it suggests
     * keeping elsewhere.
     */
    fun suggestsDeleting(photo: MediaItem, group: SimilarGroup, protected: Set<Long>) =
        photo.id != group.bestId && photo.id !in kept && photo.id !in best && photo.id !in protected

    fun isSelected(photo: MediaItem, group: SimilarGroup, protected: Set<Long>) = when (photo.id) {
        in selected -> true
        in unselected -> false
        else -> suggestsDeleting(photo, group, protected)
    }

    /** Stores the check mark as an override only when it differs from the suggestion. */
    fun withSelected(isOn: Boolean, photo: MediaItem, group: SimilarGroup, protected: Set<Long>): SimilarDecisions {
        val clean = copy(selected = selected - photo.id, unselected = unselected - photo.id)
        return when {
            isOn == clean.suggestsDeleting(photo, group, protected) -> clean
            isOn -> clean.copy(selected = clean.selected + photo.id)
            else -> clean.copy(unselected = clean.unselected + photo.id)
        }
    }

    fun withReviewed(group: SimilarGroup) = copy(reviewed = reviewed + group.photos.map { it.id })
    fun withBest(photo: MediaItem, group: SimilarGroup) =
        copy(best = best - group.photos.mapTo(HashSet()) { it.id } + photo.id)

    /** Keeps [photos] for good; their overrides no longer matter. */
    fun keeping(photos: List<MediaItem>): SimilarDecisions {
        val ids = photos.mapTo(HashSet()) { it.id }
        return copy(kept = kept + ids, reviewed = reviewed + ids, selected = selected - ids, unselected = unselected - ids)
    }

    /** Deleted photos are gone from the library: nothing to remember about them. */
    fun forgetting(ids: Set<Long>) =
        SimilarDecisions(kept - ids, reviewed - ids, best - ids, selected - ids, unselected - ids)
}

@Serializable
internal data class StoredGroup(val duplicate: Boolean, val ids: List<Long>, val best: Long, val reason: BestReason)

@Serializable
internal data class StoredScan(
    val groups: List<StoredGroup>,
    val scope: SimilarScope,
    /** Newest addition the scan saw: with nothing newer, its groups still hold. */
    val newest: Long,
)

/** The last scan's groups and the user's decisions, kept between launches. */
@Singleton
class SimilarStore @Inject internal constructor(
    files: AnalysisFiles,
    private val dispatchers: AppDispatchers,
    @param:ApplicationScope private val scope: CoroutineScope,
) {
    private val scanFile: JsonFile<StoredScan> = files.similarScan
    private val decisionsFile: JsonFile<SimilarDecisions> = files.similarDecisions
    private val writes = Mutex()
    private val revisions = MutableStateFlow(0)

    /** Goes up when a finished scan or a decision is saved. */
    val revision: StateFlow<Int> = revisions.asStateFlow()

    suspend fun save(result: SimilarScanResult, scope: SimilarScope, snapshot: LibrarySnapshot) {
        val stored = StoredScan(
            result.all.map { group ->
                StoredGroup(group.kind == SimilarGroup.Kind.Duplicate, group.photos.map { it.id }, group.bestId, group.reason)
            },
            scope, newest(snapshot),
        )
        withContext(dispatchers.io) { scanFile.write(stored) }
        revisions.value++
    }

    /** The saved groups with photos deleted since dropped; `null` when no scan has finished yet. */
    suspend fun restore(snapshot: LibrarySnapshot): SimilarScanResult? {
        val stored = withContext(dispatchers.io) { scanFile.read() } ?: return null
        val groups = stored.groups.mapNotNull { group ->
            val photos = snapshot.items(group.ids)
            if (photos.size < 2) return@mapNotNull null
            val isBestThere = photos.any { it.id == group.best }
            SimilarGroup(
                if (group.duplicate) SimilarGroup.Kind.Duplicate else SimilarGroup.Kind.Similar,
                photos, if (isBestThere) group.best else photos.first().id,
                if (isBestThere) group.reason else BestReason.FirstShot,
            )
        }
        return SimilarScanResult(
            groups.filter { it.kind == SimilarGroup.Kind.Duplicate }, groups.filter { it.kind == SimilarGroup.Kind.Similar },
        )
    }

    /** No photo was added or edited since the last scan of [scope]. Deletions don't count. */
    suspend fun isCurrent(scope: SimilarScope, snapshot: LibrarySnapshot): Boolean {
        val stored = withContext(dispatchers.io) { scanFile.read() } ?: return false
        return stored.scope == scope && newest(snapshot) <= stored.newest
    }

    suspend fun decisions(): SimilarDecisions = withContext(dispatchers.io) { decisionsFile.read() } ?: SimilarDecisions()

    /** Writes in the background, in the order the decisions were made. */
    fun save(decisions: SimilarDecisions) {
        scope.launch {
            writes.withLock { withContext(dispatchers.io) { decisionsFile.write(decisions) } }
            revisions.value++
        }
    }

    private fun newest(snapshot: LibrarySnapshot) = snapshot.photos.filter { !it.isScreenshot }.maxOfOrNull { it.modifiedAt } ?: 0
}

/**
 * Which photos a scan looks at closely: a recent stretch, everything since a year, or the whole
 * library. Big libraries start small, so the first scan doesn't take a quarter of an hour and a lot
 * of heat. Photos outside the scope that were fingerprinted before still take part in matching.
 */
@Serializable
sealed interface SimilarScope {
    /** A rolling window ending now. */
    @Serializable
    data class Recent(val months: Int) : SimilarScope

    /** From 1 January of [year] to now. */
    @Serializable
    data class Since(val year: Int) : SimilarScope

    @Serializable
    data object All : SimilarScope

    /** First moment the scope covers; `null` for the whole library. */
    fun start(today: LocalDate, zone: ZoneId): Long? = when (this) {
        All -> null
        is Recent -> today.minusMonths(months.toLong())
        is Since -> LocalDate.of(year, 1, 1)
    }?.atStartOfDay(zone)?.toInstant()?.toEpochMilli()

    companion object {
        /** What the picker offers. Made on demand: a list kept here would be filled before `All` exists. */
        val Choices: List<SimilarScope> get() = listOf(Recent(3), Recent(12), All)

        /** Libraries with more photos than this get the picker before their first scan. */
        const val PROMPT_THRESHOLD = 3_000
    }
}

/** A scope with what scanning it would cost. */
data class SimilarScopeOption(
    val scope: SimilarScope,
    /** Photos the scope covers. */
    val photos: Int,
    /** Photos no earlier scan has looked at: what the time estimate is for. */
    val newPhotos: Int,
    /** Rounded up minutes; 0 means under a minute. */
    val minutes: Int,
    /** For “Check more”: the stretch it adds to the current scope. */
    val added: Stretch? = null,
) {
    /** [through] is the last month it adds; 12 for the whole year. */
    data class Stretch(val year: Int, val through: Int)
}

/** The chosen scope, how far back finished scans have reached, and what each scope would take. */
@Singleton
class SimilarScopes @Inject internal constructor(
    private val store: KeyValueStore,
    private val pace: ScanPace,
    private val time: AppTime,
) {
    /** `null` until the user picks one. */
    var chosen: SimilarScope?
        get() = store.string(SCOPE)?.let { text ->
            runCatching { com.cleanme.core.common.AppJson.decodeFromString(SimilarScope.serializer(), text) }.getOrNull()
        }
        set(value) = store.put(SCOPE, value?.let { com.cleanme.core.common.AppJson.encodeToString(SimilarScope.serializer(), it) })

    /** Earliest moment a finished scan reached; 0 once the whole library was scanned. */
    private val covered: Long? get() = store.long(COVERED)

    fun start(scope: SimilarScope): Long? = scope.start(time.today(), time.zone())

    /** A scan that started at [start] finished. */
    fun markScanned(start: Long?) {
        val reached = start ?: 0
        if ((covered ?: Long.MAX_VALUE) > reached) store.put(COVERED, reached)
    }

    fun photos(snapshot: LibrarySnapshot): List<MediaItem> = snapshot.photos.filter { !it.isScreenshot }

    fun option(scope: SimilarScope, photos: List<MediaItem>): SimilarScopeOption {
        val start = start(scope) ?: Long.MIN_VALUE
        val covered = covered ?: Long.MAX_VALUE
        val inside = photos.filter { it.takenAt >= start }
        val fresh = inside.count { it.takenAt < covered }
        return SimilarScopeOption(scope, inside.size, fresh, pace.minutes(fresh))
    }

    /** The next stretch back in time after [scope]; `null` once it already holds every photo. */
    fun next(scope: SimilarScope, photos: List<MediaItem>): SimilarScopeOption? {
        val start = start(scope) ?: return null
        val older = photos.filter { it.takenAt < start }.maxOfOrNull { it.takenAt } ?: return null
        val year = java.time.Instant.ofEpochMilli(older).atZone(time.zone()).year
        val lastDay = java.time.Instant.ofEpochMilli(start - 1).atZone(time.zone())
        val through = if (lastDay.year > year) 12 else lastDay.monthValue
        return option(SimilarScope.Since(year), photos).copy(added = SimilarScopeOption.Stretch(year, through))
    }

    private companion object {
        const val SCOPE = "similar.scope"
        const val COVERED = "similar.coveredSince"
    }
}

/** How fast this phone gets through photos it hasn't seen, measured on real scans. */
@Singleton
class ScanPace @Inject constructor(private val store: KeyValueStore) {
    /** Blends a finished scan into the stored pace. Small scans say little and are skipped. */
    internal fun record(photos: Int, seconds: Double) {
        if (photos < 300 || seconds <= 1) return
        val measured = photos / seconds
        store.put(KEY, store.double(KEY)?.let { (it + measured) / 2 } ?: measured)
    }

    internal fun minutes(photos: Int): Int {
        val seconds = photos / (store.double(KEY) ?: FIRST_GUESS)
        return if (seconds <= 60) 0 else ceil(seconds / 60).toInt()
    }

    private companion object {
        const val KEY = "similar.photosPerSecond"
        const val FIRST_GUESS = 40.0
    }
}
