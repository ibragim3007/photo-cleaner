package com.cleanme.feature.similar

import com.cleanme.core.analysis.ScanProgress
import com.cleanme.core.analysis.SimilarGroup
import com.cleanme.core.analysis.SimilarScanResult
import com.cleanme.core.analysis.SimilarScanner
import com.cleanme.core.analysis.SimilarScope
import com.cleanme.core.analysis.SimilarScopeOption
import com.cleanme.core.analysis.SimilarScopes
import com.cleanme.core.analysis.SimilarStore
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.data.cleanup.Cleaner
import com.cleanme.core.jobs.BackgroundJob
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.jobs.HeavyWork
import com.cleanme.core.jobs.JobStatus
import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.scan.detail
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class SimilarState(
    val phase: Phase = Phase.Loading,
    val progress: ScanProgress = ScanProgress(),
    /** What the scan still waits for, in the genitive. */
    val waitingBehind: String? = null,
    /** A fresh scan is running behind groups restored from the last one. */
    val isRefreshing: Boolean = false,
    val board: SimilarBoard = SimilarBoard(),
    val tab: SimilarTab = SimilarTab.Duplicates,
    val isDeleting: Boolean = false,
    /** Which photos the scan looks at closely. */
    val scope: SimilarScope = SimilarScope.All,
    val scopeOptions: List<SimilarScopeOption> = emptyList(),
    /** “Check more”: the next stretch back in time, `null` once the scope holds every photo. */
    val nextScope: SimilarScopeOption? = null,
    val libraryCount: Int = 0,
) {
    enum class Phase {
        Loading,

        /** A big library before its first scan: the user picks where to start. */
        ChoosingScope,
        Ready,
    }

    val groups: List<SimilarGroup> get() = board.groups(tab)

    /** Small libraries scan whole and never see the scope at all. */
    val showsScope: Boolean get() = libraryCount > SimilarScope.PROMPT_THRESHOLD || scope != SimilarScope.All

    /** The widest scope with about a few minutes of work. */
    val recommendedScope: SimilarScope
        get() = (scopeOptions.lastOrNull { it.newPhotos <= SimilarScope.PROMPT_THRESHOLD } ?: scopeOptions.firstOrNull())?.scope ?: SimilarScope.Recent(3)
}

/**
 * The search for similar photos. One for the app: a scan keeps going after the screen is left and is
 * there on return. Main thread only.
 */
@Singleton
class SimilarSearch @Inject constructor(
    private val scanner: SimilarScanner,
    private val store: SimilarStore,
    private val scopes: SimilarScopes,
    private val library: MediaLibrary,
    private val cleaner: Cleaner,
    private val heavyWork: HeavyWork,
    private val jobs: BackgroundJobs,
    private val strings: Strings,
    private val dispatchers: AppDispatchers,
    @param:ApplicationScope private val appScope: CoroutineScope,
) : BackgroundJob {
    private val flow = MutableStateFlow(SimilarState())
    val state: StateFlow<SimilarState> = flow.asStateFlow()

    private val jobStatus = MutableStateFlow<JobStatus?>(null)
    override val mode = AppMode.SimilarPhotos
    override val status: StateFlow<JobStatus?> = jobStatus.asStateFlow()

    /** The scan in flight. Owned here, not by the screen, so leaving doesn't stop it. */
    private var run: Job? = null
    private var hasDecisions = false

    init {
        appScope.launch(dispatchers.main) {
            heavyWork.revision.collect { flow.update { it.copy(waitingBehind = heavyWork.waitingBehind(this@SimilarSearch)) } }
        }
        appScope.launch(dispatchers.main) { flow.collect { jobStatus.value = status(it) } }
    }

    suspend fun load() {
        // Back to a scan that kept going without the screen: it's already on show.
        if (run?.isActive == true) return
        // The tournament may have picked new winners meanwhile.
        val decisions = store.decisions()
        if (!hasDecisions || decisions.best != flow.value.board.decisions.best) flow.update { it.copy(board = it.board.copy(decisions = decisions)) }
        hasDecisions = true
        val chosen = scopes.chosen
        flow.update { it.copy(scope = chosen ?: SimilarScope.All) }
        val snapshot = refreshScopes()
        val restored = if (flow.value.board.isEmpty) store.restore(snapshot) else null
        // Before the first scan of a big library, ask where to start.
        if (chosen == null && restored == null && flow.value.board.isEmpty && flow.value.libraryCount > SimilarScope.PROMPT_THRESHOLD) {
            flow.update { it.copy(phase = SimilarState.Phase.ChoosingScope) }
            return
        }
        // Show where the user left off right away; the scan below only refreshes it.
        if (restored != null) {
            show(restored, keepsOrder = false)
            if (!flow.value.board.isEmpty) flow.update { it.copy(phase = SimilarState.Phase.Ready) }
        }
        dropMissing(snapshot)
        if (store.isCurrent(flow.value.scope, snapshot)) {
            flow.update { it.copy(phase = SimilarState.Phase.Ready) }
            return
        }
        scan()
    }

    /** A scan already in flight is joined, not restarted. */
    suspend fun scan() {
        if (flow.value.phase == SimilarState.Phase.ChoosingScope) return
        val current = run?.takeIf { it.isActive } ?: appScope.launch(dispatchers.main) { perform() }.also { run = it }
        current.join()
    }

    private suspend fun perform() {
        val isQuiet = flow.value.phase == SimilarState.Phase.Ready
        val scope = flow.value.scope
        flow.update { it.copy(isRefreshing = isQuiet, progress = ScanProgress()) }
        // The progress screen's scan carries on in the snackbar if the screen is left.
        if (!isQuiet) jobs.track(this)
        try {
            val start = scopes.start(scope)
            val kind = if (isQuiet) HeavyWork.Kind.Refresh else HeavyWork.Kind.Job
            val (result, snapshot) = heavyWork.perform(kind, this, strings.get(R.string.the_similar_photos_search)) {
                // Taken before the scan, so photos added while it runs are picked up next time.
                val before = library.snapshot()
                scanner.scan(start) { progress -> flow.update { it.copy(progress = progress) } } to before
            }
            scopes.markScanned(start)
            store.save(result, scope, snapshot)
            show(result, isQuiet)
            flow.update { it.copy(phase = SimilarState.Phase.Ready, isRefreshing = false) }
            refreshScopes()
        } finally {
            flow.update { it.copy(isRefreshing = false) }
        }
        jobs.finished(this)
    }

    private fun show(result: SimilarScanResult, keepsOrder: Boolean) = flow.update {
        val board = it.board.with(result, keepsOrder)
        // A fresh list opens on the tab with more to clean; a quiet refresh leaves it be.
        it.copy(board = board, tab = if (keepsOrder) it.tab else board.fullerTab)
    }

    private fun dropMissing(snapshot: LibrarySnapshot) {
        val missing = (flow.value.board.duplicates + flow.value.board.similar).flatMap { it.photos }.map { it.id }.filter { it !in snapshot.byId }.toSet()
        if (missing.isNotEmpty()) flow.update { it.copy(board = it.board.without(missing)) }
    }

    /** Picked in the chooser, the menu or “Check more”: a wider scope can take minutes. */
    suspend fun choose(scope: SimilarScope) {
        scopes.chosen = scope
        val old = flow.value
        flow.update { it.copy(scope = scope) }
        if (scope == old.scope && old.phase == SimilarState.Phase.Ready) return
        // A scan of the old scope gives way.
        run?.cancelAndJoin()
        flow.update { it.copy(phase = SimilarState.Phase.Loading, progress = ScanProgress()) }
        scan()
    }

    private suspend fun refreshScopes(): LibrarySnapshot {
        val snapshot = library.snapshot()
        val current = flow.value.scope
        withContext(dispatchers.default) {
            val photos = scopes.photos(snapshot)
            val choices = SimilarScope.Choices.toMutableList().apply { if (current !in this) add(lastIndex, current) }
            Triple(photos.size, choices.map { scopes.option(it, photos) }, scopes.next(current, photos))
        }.let { (count, options, next) -> flow.update { it.copy(libraryCount = count, scopeOptions = options, nextScope = next) } }
        return snapshot
    }

    // Decisions

    fun select(tab: SimilarTab) = flow.update { it.copy(tab = tab) }

    fun change(action: SimilarBoard.() -> SimilarBoard) {
        val board = flow.value.board.action()
        flow.update { it.copy(board = board) }
        store.save(board.decisions)
    }

    /** Deletes what's ticked in [groups]; whatever is left there stays for good. Returns what went. */
    suspend fun delete(groups: List<SimilarGroup>): List<MediaItem> {
        val board = flow.value.board
        val photos = board.deletable(groups)
        if (flow.value.isDeleting || photos.isEmpty()) return emptyList()
        flow.update { it.copy(isDeleting = true) }
        try {
            val gone = cleaner.delete(photos)
            if (gone.isNotEmpty()) change { without(gone.mapTo(HashSet()) { it.id }, groups) }
            return gone
        } finally {
            flow.update { it.copy(isDeleting = false) }
        }
    }

    // Background job

    override fun cancelJob() {
        run?.cancel()
    }

    private fun status(state: SimilarState): JobStatus? {
        val isRunning = run?.isActive == true
        return when {
            state.phase == SimilarState.Phase.Loading && isRunning && state.waitingBehind != null -> JobStatus(
                strings.get(R.string.similar_search_is_queued), strings.get(R.string.starts_after, state.waitingBehind), 0f, isQueued = true,
            )
            state.phase == SimilarState.Phase.Loading && isRunning ->
                JobStatus(strings.get(R.string.looking_for_similar_photos), state.progress.detail(strings), state.progress.overall)
            state.phase != SimilarState.Phase.Ready -> null
            state.board.isEmpty -> JobStatus(strings.get(R.string.no_similar_photos), strings.get(R.string.your_library_is_in_good_shape), null)
            else -> JobStatus(
                strings.plural(R.plurals.found_groups, state.board.count, state.board.count),
                strings.get(R.string.you_can_free_up_2, strings.format.bytes(state.board.reclaimable)), null,
            )
        }
    }
}
