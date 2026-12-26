package com.cleanme.feature.tournament

import android.content.Context
import androidx.compose.ui.semantics.selected
import com.cleanme.core.analysis.SeriesSplitter
import com.cleanme.core.analysis.SimilarStore
import com.cleanme.core.analytics.HomeEvents
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.JsonFile
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.cleanup.Cleaner
import com.cleanme.core.data.settings.Erasable
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.MediaItem
import com.cleanme.feature.tournament.engine.CupMatch
import com.cleanme.feature.tournament.engine.Draw
import com.cleanme.feature.tournament.engine.HallEntry
import com.cleanme.feature.tournament.engine.SeriesMatch
import com.cleanme.feature.tournament.engine.TournamentMatches
import com.cleanme.feature.tournament.engine.TournamentRecords
import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import dagger.multibindings.IntoSet
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.serializer

enum class MatchKind { Series, Cup }

data class TournamentState(
    val isLoading: Boolean = true,
    /** Photos of the library by row, for the shots on the board. */
    val photos: Map<Long, MediaItem> = emptyMap(),
    val records: TournamentRecords = TournamentRecords(),
    val matches: TournamentMatches = TournamentMatches(),
    /** Series checked and waiting, the first one next. */
    val ready: List<List<Long>> = emptyList(),
    val isSearching: Boolean = false,
    val years: List<Int> = emptyList(),
    /** The year a cup is drawn from; `null` for any. */
    val year: Int? = null,
    val chosenCupSize: Int = CupMatch.Sizes.first(),
    /** Cups there are enough photos for, in the chosen year. */
    val cupSizes: List<Int> = emptyList(),
    val isDeleting: Boolean = false,
    /** The records before the last match ended, so its last answer can be taken back. */
    val beforeFinish: TournamentRecords? = null,
) {
    /** The size a new cup will have: the chosen one, or the biggest there are photos for. */
    val cupSize: Int? get() = cupSizes.lastOrNull { it <= chosenCupSize }
    val hall: List<Pair<HallEntry, MediaItem>> get() = records.hall.mapNotNull { entry -> photos[entry.id]?.let { entry to it } }
    val marked: List<MediaItem> get() = records.marked.mapNotNull(photos::get)
    val markedBytes: Long get() = marked.sumOf { it.bytes }

    fun canUndo(kind: MatchKind): Boolean = when (kind) {
        MatchKind.Series -> matches.series?.let { it.canUndo && (it.standing.winner == null || beforeFinish != null) } == true
        MatchKind.Cup -> matches.cup?.let { it.canUndo && (it.standing.winner == null || beforeFinish != null) } == true
    }
}

/**
 * Series of similar shots, where the winner stays and meets the next one, and knockout cups whose
 * winners fill the hall. Every answer is saved as it's given, so a match goes on from the same pair
 * after the app is closed. Nothing is deleted by itself: the losers wait until the user looks through
 * them. Main thread only.
 */
@Singleton
class Tournament @Inject constructor(
    @ApplicationContext context: Context,
    private val library: MediaLibrary,
    private val splitter: SeriesSplitter,
    private val similar: SimilarStore,
    private val cleaner: Cleaner,
    private val events: HomeEvents,
    private val activity: ActivityLog,
    private val store: KeyValueStore,
    private val time: AppTime,
    private val dispatchers: AppDispatchers,
    @param:ApplicationScope private val scope: CoroutineScope,
) : Erasable {
    private val recordsFile = JsonFile(context.filesDir.resolve("tournament-records.json"), TournamentRecords.serializer())
    private val matchesFile = JsonFile(context.filesDir.resolve("tournament-matches.json"), TournamentMatches.serializer())
    private val flow = MutableStateFlow(TournamentState(chosenCupSize = store.int(CUP_SIZE)?.takeIf { it in CupMatch.Sizes } ?: CupMatch.Sizes.first()))
    val state: StateFlow<TournamentState> = flow.asStateFlow()

    private var isRead = false
    private var pool: List<MediaItem> = emptyList()
    private var runs: ArrayDeque<List<MediaItem>> = ArrayDeque()
    private var search: Job? = null
    private val writes = Mutex()

    suspend fun load() {
        if (!isRead) {
            val (records, matches) = withContext(dispatchers.io) { (recordsFile.read() ?: TournamentRecords()) to (matchesFile.read() ?: TournamentMatches()) }
            // Closed on the winner's screen: that match is over and counted.
            flow.update {
                it.copy(records = records, matches = TournamentMatches(matches.series?.takeIf { m -> m.standing.winner == null }, matches.cup?.takeIf { m -> m.standing.winner == null }))
            }
            isRead = true
        }
        val snapshot = library.snapshot()
        pool = snapshot.photos.filter { !it.isScreenshot }
        val years = withContext(dispatchers.default) { Draw.years(pool, time.zone()) }
        flow.update { state ->
            state.copy(
                isLoading = false, photos = snapshot.byId, years = years, year = state.year?.takeIf { it in years },
                ready = state.ready.filter { series -> series.all { it in snapshot.byId } },
            )
        }
        dropMissing()
        refreshCupSizes()
        findSeries(afresh = true)
    }

    /** Photos deleted elsewhere leave the unfinished matches. */
    private fun dropMissing() {
        val state = flow.value
        val series = state.matches.series
        if (series != null && series.shots.any { it !in state.photos }) {
            // Played again without the missing ones; it's a dozen shots at most.
            val left = series.shots.filter { it in state.photos }
            save(state.matches.copy(series = if (left.size > 1) SeriesMatch(left) else null))
        }
        skipMissing()
    }

    /** A cup's draw is fixed: whoever meets a missing photo goes through. */
    private fun skipMissing() {
        val state = flow.value
        var cup = state.matches.cup ?: return
        while (true) {
            val now = cup.standing
            val winner = now.winner
            if (winner != null) {
                if (winner !in state.photos) return save(state.matches.copy(cup = null))
                break
            }
            val gone = now.pair.firstOrNull { it !in state.photos } ?: break
            cup = cup.picking(now.pair.firstOrNull { it != gone } ?: gone)
        }
        if (cup != state.matches.cup) save(state.matches.copy(cup = cup))
    }

    // Series

    /** Finds the next few series, newest first. Looks only as far as needed. */
    private fun findSeries(afresh: Boolean = false) {
        if (!afresh && search?.isActive == true) return
        search?.cancel()
        search = scope.launch(dispatchers.main) {
            if (afresh) {
                val state = flow.value
                val taken = state.records.settled + state.records.marked + similar.decisions().kept + state.ready.flatten() + state.matches.series?.shots.orEmpty()
                runs = withContext(dispatchers.default) { ArrayDeque(Draw.runs(pool, taken)) }
            }
            while (flow.value.ready.size < READY_LIMIT) {
                val run = runs.removeFirstOrNull() ?: break
                flow.update { it.copy(isSearching = true) }
                val found = splitter.split(run, Draw.LONGEST_SERIES)
                flow.update { state -> state.copy(ready = state.ready + found.map { series -> series.map { it.id } }) }
            }
            flow.update { it.copy(isSearching = false) }
        }
    }

    /** Goes on with the unfinished series or starts the next one. */
    fun startSeries(): Boolean {
        leave(MatchKind.Series)
        val state = flow.value
        if (state.matches.series == null) {
            val shots = state.ready.firstOrNull() ?: return false
            flow.update { it.copy(ready = it.ready.drop(1)) }
            save(state.matches.copy(series = SeriesMatch(shots)))
            events.tournament(finished = false, cup = null)
        }
        findSeries()
        return true
    }

    // Cup

    fun chooseCupSize(size: Int) {
        store.put(CUP_SIZE, size)
        flow.update { it.copy(chosenCupSize = size) }
    }

    fun chooseYear(year: Int?) {
        flow.update { it.copy(year = year) }
        refreshCupSizes()
    }

    /** Photos a cup may draw from: the chosen year, without the ones to be deleted. */
    private fun cupPool(): List<MediaItem> {
        val state = flow.value
        val marked = state.records.marked.toSet()
        return pool.filter { photo -> photo.id !in marked && (state.year == null || with(Draw) { photo.year(time.zone()) } == state.year) }
    }

    private fun refreshCupSizes() {
        val count = cupPool().size
        flow.update { it.copy(cupSizes = CupMatch.Sizes.filter { size -> size <= count }) }
    }

    /** Draws a new cup in place of the last one. */
    fun startCup(): Boolean {
        val size = flow.value.cupSize ?: return false
        val shots = Draw.cup(size, cupPool(), flow.value.records.seen) ?: return false
        flow.update { it.copy(beforeFinish = null) }
        save(flow.value.matches.copy(cup = CupMatch(shots)))
        save(flow.value.records.copy(seen = flow.value.records.seen + shots))
        events.tournament(finished = false, cup = size)
        return true
    }

    // Playing

    fun pick(id: Long, kind: MatchKind) = when (kind) {
        MatchKind.Series -> playSeries { it.picking(id) }
        MatchKind.Cup -> playCup(id)
    }

    fun keepBoth() = playSeries(SeriesMatch::keepingBoth)

    private fun playSeries(change: (SeriesMatch) -> SeriesMatch) {
        val state = flow.value
        val match = state.matches.series?.takeIf { it.standing.winner == null }?.let(change) ?: return
        save(state.matches.copy(series = match))
        val winner = match.standing.winner ?: return
        flow.update { it.copy(beforeFinish = it.records) }
        save(state.records.settling(match))
        events.tournament(finished = true, cup = null)
        activity.playedTournament()
        // With every shot spared nobody was called the best.
        val lost = match.standing.lost
        if (lost.isNotEmpty()) scope.launch(dispatchers.main) {
            val decisions = similar.decisions()
            similar.save(decisions.copy(best = decisions.best - lost.toSet() + winner, selected = decisions.selected - winner))
        }
    }

    private fun playCup(id: Long) {
        val state = flow.value
        val match = state.matches.cup?.takeIf { it.standing.winner == null } ?: return
        save(state.matches.copy(cup = match.picking(id)))
        skipMissing()
        val winner = flow.value.matches.cup?.standing?.winner ?: return
        flow.update { it.copy(beforeFinish = it.records) }
        save(state.records.crowning(winner, match.size, time.millis()))
        events.tournament(finished = true, cup = match.size)
        activity.playedTournament()
    }

    /** Takes the last answer back, the deciding one too. */
    fun undo(kind: MatchKind) {
        val state = flow.value
        if (!state.canUndo(kind)) return
        state.beforeFinish?.let { before ->
            flow.update { it.copy(beforeFinish = null) }
            save(before)
            activity.playedTournament(-1)
        }
        save(
            when (kind) {
                MatchKind.Series -> state.matches.copy(series = state.matches.series?.undone())
                // Walkovers over deleted photos go back together with the answer before them.
                MatchKind.Cup -> state.matches.copy(
                    cup = generateSequence(state.matches.cup?.undone()) { it.undone() }.firstOrNull { cup -> !cup.canUndo || cup.standing.pair.all { it in state.photos } },
                )
            },
        )
    }

    /** The match's screen is closed: a finished one is over for good. */
    fun leave(kind: MatchKind) {
        val matches = flow.value.matches
        flow.update { it.copy(beforeFinish = null) }
        when (kind) {
            MatchKind.Series -> if (matches.series?.standing?.winner != null) save(matches.copy(series = null))
            MatchKind.Cup -> if (matches.cup?.standing?.winner != null) save(matches.copy(cup = null))
        }
    }

    // Hall and deleting

    fun removeFromHall(id: Long) = save(flow.value.records.let { records -> records.copy(hall = records.hall.filter { it.id != id }) })

    fun mark(id: Long, isOn: Boolean) {
        // The match can't be taken back over a change made since.
        flow.update { it.copy(beforeFinish = null) }
        val records = flow.value.records
        save(records.copy(marked = if (isOn) (records.marked + id).distinct() else records.marked - id))
    }

    /** Deletes exactly the photos on show. Returns what went. */
    suspend fun deleteMarked(): List<MediaItem> {
        val photos = flow.value.marked
        if (flow.value.isDeleting || photos.isEmpty()) return emptyList()
        flow.update { it.copy(isDeleting = true) }
        try {
            val gone = cleaner.delete(photos)
            val ids = gone.mapTo(HashSet()) { it.id }
            if (gone.isNotEmpty()) {
                pool = pool.filter { it.id !in ids }
                flow.update { it.copy(beforeFinish = null, photos = it.photos - ids) }
                save(flow.value.records.forgetting(ids))
                refreshCupSizes()
            }
            return gone
        } finally {
            flow.update { it.copy(isDeleting = false) }
        }
    }

    private fun save(records: TournamentRecords) {
        flow.update { it.copy(records = records) }
        write { recordsFile.write(records) }
    }

    private fun save(matches: TournamentMatches) {
        flow.update { it.copy(matches = matches) }
        write { matchesFile.write(matches) }
    }

    /** One at a time, in the order the answers were given. */
    private fun write(action: () -> Unit) {
        scope.launch(dispatchers.main) { writes.withLock { withContext(dispatchers.io) { action() } } }
    }

    override fun erase() {
        search?.cancel()
        recordsFile.delete()
        matchesFile.delete()
        pool = emptyList()
        runs = ArrayDeque()
        flow.value = TournamentState()
    }

    private companion object {
        const val READY_LIMIT = 3
        const val CUP_SIZE = "tournament.cupSize"
    }
}

@Module
@InstallIn(SingletonComponent::class)
abstract class TournamentModule {
    @Binds
    @IntoSet
    abstract fun erasable(tournament: Tournament): Erasable
}
