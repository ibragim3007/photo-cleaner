package com.cleanme.feature.swipe

import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.analysis.BestPhotos
import com.cleanme.core.analysis.JunkCategory
import com.cleanme.core.analysis.JunkScanner
import com.cleanme.core.analytics.HomeEvents
import com.cleanme.core.analytics.OnboardingEvents
import com.cleanme.core.analytics.PaywallEvents
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.compress.VideoMode
import com.cleanme.core.compress.VideoPlan
import com.cleanme.core.compress.VideoProbe
import com.cleanme.core.data.album.AlbumChoice
import com.cleanme.core.data.album.AlbumEvent
import com.cleanme.core.data.album.AlbumStore
import com.cleanme.core.data.cleanup.Cleaner
import com.cleanme.core.data.reminders.ReminderScheduler
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.data.swipe.CompressGift
import com.cleanme.core.data.swipe.CompressHandoff
import com.cleanme.core.data.swipe.DailySwipeQuota
import com.cleanme.core.data.swipe.SwipeGestures
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.data.swipe.SwipePeriodCatalog
import com.cleanme.core.data.swipe.SwipePeriodStore
import com.cleanme.core.data.swipe.SwipeQuota
import com.cleanme.core.data.swipe.SwipeStores
import com.cleanme.core.data.swipe.SwipeUpNext
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastState
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.model.SwipeGift
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.album.albumToast
import com.cleanme.core.vault.VaultLibrary
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Instant
import java.time.LocalDateTime
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The period to sort next and a few of its photos, the likeliest junk first. */
data class NextPeriod(val period: SwipePeriod, val remaining: Int, val junkCount: Int, val shots: List<Shot>) {
    data class Shot(val item: MediaItem, val tag: Tag?)
    enum class Tag { Screenshot, Blurry, Dark, Empty }
}

data class SwipeUiState(
    val kind: MediaKind,
    val isLoading: Boolean = true,
    val session: SwipeSession = SwipeSession(),
    val period: SwipePeriod = SwipePeriod.All,
    val catalog: SwipePeriodCatalog? = null,
    val next: NextPeriod? = null,
    val tour: SwipeTour? = null,
    val quota: SwipeQuota,
    val keptCount: Int = 0,
    val isDeleting: Boolean = false,
    /** Space freed on this screen. */
    val freed: Long = 0,
    /** The library has no items of this kind at all. */
    val isLibraryEmpty: Boolean = false,
    val isMuted: Boolean = true,
) {
    /** Only photo swipes are counted, and not in the try-out. */
    val isCounted: Boolean get() = kind == MediaKind.Photo && tour == null

    /** A card is on the table. */
    val hasCard: Boolean get() = session.hasMore && (!isCounted || !quota.isPaused) && tour?.isOver != true

    /** The pile shows no more cards than today's portion has left. */
    val pile: List<MediaItem>
        get() = session.visible(minOf(4, if (isCounted) quota.remaining else Int.MAX_VALUE, tour?.remaining ?: Int.MAX_VALUE))
    val hasProgress: Boolean get() = keptCount > 0 || session.hasQueue || session.canUndo
}

/** Photo and video swiping: the same moves over different piles. */
@HiltViewModel(assistedFactory = SwipeViewModel.Factory::class)
class SwipeViewModel @AssistedInject constructor(
    @Assisted private val kind: MediaKind,
    @Assisted opening: SwipePeriod?,
    @Assisted isTour: Boolean,
    private val library: MediaLibrary,
    private val stores: SwipeStores,
    private val quota: DailySwipeQuota,
    private val periods: SwipePeriodStore,
    private val upNext: SwipeUpNext,
    private val albums: AlbumStore,
    private val cleaner: Cleaner,
    private val vault: VaultLibrary,
    private val handoff: CompressHandoff,
    private val junk: JunkScanner,
    private val reminders: ReminderScheduler,
    private val homeEvents: HomeEvents,
    private val tourEvents: OnboardingEvents,
    private val paywallEvents: PaywallEvents,
    private val time: AppTime,
    private val dispatchers: AppDispatchers,
    private val store: KeyValueStore,
    private val strings: Strings,
    private val links: AppLinks,
    val gestures: SwipeGestures,
    val compressGift: CompressGift,
) : ViewModel() {
    @AssistedFactory
    interface Factory {
        fun create(kind: MediaKind, period: SwipePeriod?, isTour: Boolean): SwipeViewModel
    }

    private val kept = stores.kept(kind)
    private val saved = stores.progress(kind)
    private val media = if (kind == MediaKind.Photo) HomeEvents.Media.Photos else HomeEvents.Media.Videos

    private val screen = MutableStateFlow(
        SwipeUiState(
            kind, period = opening ?: periods.period, tour = if (isTour) SwipeTour() else null, quota = quota.current,
            isMuted = store.boolean(MUTED) ?: true,
        ),
    )
    val state: StateFlow<SwipeUiState> = combine(screen, quota.state, kept.ids) { screen, quota, kept ->
        screen.copy(quota = quota, keptCount = kept.size)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, screen.value)

    val toast = DSToastState()

    /** Set by the screen: “Open” in an album's banner. */
    var onOpenAlbum: (String) -> Unit = {}
    fun renewsAt(): Instant = quota.renewsAt
    fun openGallery() = links.openGallery()
    private var hasLoggedStart = false
    private var catalogJob: Job? = null

    init {
        load()
        viewModelScope.launch {
            handoff.outcomes.collect { outcome ->
                updateSession { session ->
                    // Undoing a swipe whose item was already compressed would be misleading.
                    session.copy(compressQueue = session.compressQueue.filter { it.id !in outcome.handled }, history = emptyList())
                        .without(outcome.gone)
                }
            }
        }
    }

    // Loading

    private fun load() {
        viewModelScope.launch {
            quota.rollOver()
            val snapshot = library.snapshot()
            val progress = saved.progress.value
            val session = withContext(dispatchers.default) {
                SwipeSession.restore(progress, snapshot.byId::get, keepsHistory = screen.value.tour == null) { fresh(screen.value.period, it) }
            }
            screen.update {
                it.copy(isLoading = false, session = session, isLibraryEmpty = if (kind == MediaKind.Photo) snapshot.photos.isEmpty() else snapshot.videos.isEmpty())
            }
            when {
                screen.value.tour != null -> Unit
                session.hasQueue || session.canUndo ->
                    show(DSGlyph.Refresh, strings.get(R.string.picking_up_where_you_left_off), if (kind == MediaKind.Photo) Swatch.Ocean else Swatch.Sunset)
                kind == MediaKind.Video && session.hasMore -> show(DSGlyph.ArrowDown, strings.get(R.string.largest_videos_first), Swatch.Sunset)
            }
            if (state.value.quota.isExhausted && screen.value.tour == null) compressGift.earn()
            refreshCatalog()
        }
    }

    /** The cards of a period nobody has decided on yet. */
    private fun fresh(period: SwipePeriod, alsoHandled: Set<Long>): List<MediaItem> {
        val snapshot = library.cached() ?: return emptyList()
        if (kind == MediaKind.Video) {
            val handled = stores.handledVideos + alsoHandled
            return snapshot.videos.filter { it.id !in handled }.sortedByDescending { it.bytes }
        }
        val handled = stores.handledPhotos + alsoHandled
        if (period == SwipePeriod.All) {
            // The cards on Home's tile are on top; the rest of the library follows shuffled.
            val first = snapshot.items(upNext.ids(period, handled))
            val firstIds = first.mapTo(HashSet()) { it.id }
            return first + snapshot.photos.filter { it.id !in handled && it.id !in firstIds }.shuffled()
        }
        val interval = period.interval(now(), time.zone())
        return snapshot.photos.filter { it.id !in handled && period.matches(it, interval) }
    }

    /** A locked period for the paywall: photos from all over it, one per shoot, and how many wait there. */
    fun locked(period: SwipePeriod): PaywallSubject {
        val interval = period.interval(now(), time.zone())
        val all = library.cached()?.photos.orEmpty().filter { period.matches(it, interval) }
        val photos = all.filter { !it.isScreenshot }.ifEmpty { all }
        val shoots = BestPhotos.onePerShoot(photos).takeIf { it.size >= 3 } ?: photos
        val remaining = screen.value.catalog?.stats(period)?.remaining ?: 0
        // No more photos than the headline promises.
        val shown = BestPhotos.spread(shoots, PaywallSubject.SHOWN).take(if (remaining > 0) minOf(PaywallSubject.SHOWN, remaining) else PaywallSubject.SHOWN)
        return PaywallSubject(shown.map { it.id }, remaining, period = period.title(strings.resources))
    }

    fun onResume() = quota.rollOver()

    // Swipes

    fun swipe(item: MediaItem, intent: SwipeDirection, choice: AlbumChoice? = null) {
        val before = state.value
        var album: String? = null
        when (intent) {
            SwipeDirection.Left, SwipeDirection.Down -> Unit
            SwipeDirection.Right -> kept.insert(item.id)
            SwipeDirection.Up -> {
                // Up keeps the item too: it won't come back either.
                kept.insert(item.id)
                if (choice != null) {
                    val (filed, event) = albums.file(item.id, choice)
                    if (event != AlbumEvent.AlreadyThere) album = filed.id
                    toast.show(albumToast(strings, filed, event) { onOpenAlbum(filed.id) })
                }
            }
        }
        updateSession { it.swiped(item, intent, album) }
        val tour = before.tour
        if (tour != null) {
            tourEvents.tourSwiped(tour.used + 1, intent)
            screen.update { it.copy(tour = tour.copy(used = tour.used + 1)) }
            return
        }
        if (!hasLoggedStart) homeEvents.swipingStarted(media)
        hasLoggedStart = true
        homeEvents.swiped(media, intent)
        if (kind == MediaKind.Photo) {
            quota.consume()
            val now = quota.current
            if (now.isExhausted && !before.quota.isExhausted) {
                // The bar filled up: the prize at its end is earned.
                compressGift.earn()
                paywallEvents.limitReached(media.id, now.limit, now.isWelcomeDay)
            }
        }
    }

    /** Takes the last swipe back; returns its intent so the card flies back from that side. */
    fun undo(): SwipeDirection? {
        val (session, step) = screen.value.session.undone() ?: return null
        updateSession { session }
        val tour = screen.value.tour
        if (tour != null) screen.update { it.copy(tour = tour.copy(used = maxOf(0, tour.used - 1))) } else if (kind == MediaKind.Photo) quota.refund()
        if (step.direction == SwipeDirection.Right || step.direction == SwipeDirection.Up) kept.remove(step.id)
        step.album?.let { albums.unfile(step.id, it) }
        return step.direction
    }

    /** Moves the item into the vault; it wasn't a swipe, so today's portion doesn't change. */
    suspend fun hide(item: MediaItem): Boolean = when (vault.hide(listOf(item))) {
        VaultLibrary.HideOutcome.Hidden -> {
            updateSession { it.without(setOf(item.id)) }
            show(DSGlyph.Lock, strings.get(if (item.isVideo) R.string.video_is_in_your_vault else R.string.photo_is_in_your_vault), Swatch.Vault)
            true
        }
        VaultLibrary.HideOutcome.Declined -> false
        VaultLibrary.HideOutcome.Failed -> {
            show(DSGlyph.Warning, strings.get(R.string.couldnt_hide_it_the_photo_is), Swatch.Delete)
            false
        }
    }

    fun toggleMute() {
        val isMuted = !screen.value.isMuted
        store.put(MUTED, isMuted)
        screen.update { it.copy(isMuted = isMuted) }
    }

    // The queue

    /** “Keep” among the marked: it stays and won't come back in later sessions. */
    fun keepFromQueue(item: MediaItem) {
        updateSession { s -> s.copy(deleteQueue = s.deleteQueue.filter { it.id != item.id }, compressQueue = s.compressQueue.filter { it.id != item.id }) }
        kept.insert(item.id)
    }

    /** Ticked again after [keepFromQueue]. */
    fun requeue(item: MediaItem) {
        kept.remove(item.id)
        updateSession { s -> if (s.deleteQueue.any { it.id == item.id }) s else s.copy(deleteQueue = s.deleteQueue + item) }
    }

    /** Deletes everything marked with one system prompt. Calls [onDone] with what went. */
    fun clean(onDone: (count: Int, bytes: Long) -> Unit) {
        val queue = screen.value.session.deleteQueue
        if (queue.isEmpty() || screen.value.isDeleting) return
        screen.update { it.copy(isDeleting = true) }
        viewModelScope.launch(CoroutineExceptionHandler { _, _ -> screen.update { it.copy(isDeleting = false) } }) {
            val gone = cleaner.delete(queue)
            val bytes = gone.sumOf { it.bytes }
            updateSession { session -> session.without(gone.mapTo(HashSet()) { it.id }) }
            screen.update { it.copy(isDeleting = false, freed = it.freed + bytes) }
            if (gone.isNotEmpty()) {
                onDone(gone.size, bytes)
                refreshCatalog()
            }
        }
    }

    fun handOverToCompression() = handoff.offer(kind, screen.value.session.compressQueue)

    /** What compressing the video should save, from the library's index alone. */
    fun estimatedSaving(item: MediaItem): Long = savings.getOrPut(item.id) {
        VideoPlan.make(VideoProbe.estimate(item), item.bytes, VideoMode.Reduced(0.5))?.let { item.bytes - it.estimatedBytes }?.coerceAtLeast(0) ?: 0
    }
    private val savings = HashMap<Long, Long>()

    // Periods

    /** Deals a fresh pile. Queues stay as they are; undo starts over. */
    fun select(period: SwipePeriod) {
        if (!periods.isAvailable(period) || period == screen.value.period && screen.value.session.hasMore) return
        periods.period = period
        screen.update { it.copy(period = period, next = null) }
        viewModelScope.launch {
            val items = withContext(dispatchers.default) { fresh(period, emptySet()) }
            updateSession { it.copy(items = items, index = 0, history = emptyList()) }
        }
    }

    fun isAvailable(period: SwipePeriod) = periods.isAvailable(period)

    /** Recounts every period; the previous counts stay up meanwhile. */
    fun refreshCatalog() {
        if (kind == MediaKind.Video || screen.value.tour != null) return
        catalogJob?.cancel()
        catalogJob = viewModelScope.launch {
            val snapshot = library.snapshot()
            val handled = stores.handledPhotos
            val catalog = withContext(dispatchers.default) { SwipePeriodCatalog.build(snapshot, handled, now(), time.zone()) }
            val next = catalog.next(screen.value.period)?.takeIf(periods::isAvailable)?.let { preview(it, handled) }
            screen.update { it.copy(catalog = catalog, next = next) }
        }
    }

    private suspend fun preview(period: SwipePeriod, handled: Set<Long>): NextPeriod? {
        val snapshot = library.snapshot()
        val categories = junk.restore().orEmpty().associate { it.item.id to it.category }
        return withContext(dispatchers.default) {
            val interval = period.interval(now(), time.zone())
            val items = snapshot.photos.filter { it.id !in handled && period.matches(it, interval) }
            val tagged = items.mapNotNull { item ->
                val tag = when (categories[item.id]) {
                    JunkCategory.Blurry -> NextPeriod.Tag.Blurry
                    JunkCategory.Dark -> NextPeriod.Tag.Dark
                    JunkCategory.Empty -> NextPeriod.Tag.Empty
                    null -> if (item.isScreenshot) NextPeriod.Tag.Screenshot else null
                }
                tag?.let { NextPeriod.Shot(item, it) }
            }.sortedBy { it.tag == NextPeriod.Tag.Screenshot }
            val shown = tagged.take(4)
            val ids = shown.mapTo(HashSet()) { it.item.id }
            val rest = items.filter { it.id !in ids }.take(4 - shown.size).map { NextPeriod.Shot(it, null) }
            if (items.isEmpty()) null else NextPeriod(period, items.size, tagged.size, shown + rest)
        }
    }

    // Starting over and gifts

    /** Kept items come back, both queues empty and undo forgets every swipe. Nothing is deleted. */
    fun reset() {
        kept.removeAll()
        saved.clear()
        viewModelScope.launch {
            delay(300)
            val items = withContext(dispatchers.default) { fresh(screen.value.period, emptySet()) }
            updateSession { SwipeSession(items) }
            show(DSGlyph.Restart, strings.get(R.string.starting_over), if (kind == MediaKind.Photo) Swatch.Ocean else Swatch.Sunset)
            refreshCatalog()
        }
    }

    fun openGift(): SwipeGift? = quota.collectGift()?.also { reminders.reschedule() }
    fun giftClosed(starts: Boolean) = homeEvents.giftClosed(starts, HomeEvents.GiftPlace.Swipe)
    fun tourCompleted() = tourEvents.tourCompleted(screen.value.tour?.used ?: 0)

    private fun show(glyph: DSGlyph, text: String, swatch: Swatch) = toast.show(DSToast(glyph, text, swatch))
    private fun now(): LocalDateTime = LocalDateTime.ofInstant(time.now(), time.zone())

    private inline fun updateSession(crossinline change: (SwipeSession) -> SwipeSession) {
        screen.update { it.copy(session = change(it.session)) }
        saved.update(screen.value.session.progress)
    }

    /** “May 14 · 3.4 MB” for photos; videos add their length and resolution. */
    fun subtitle(item: MediaItem): String = listOfNotNull(
        if (item.isVideo) DSFormat.duration(item.durationMs) else null,
        strings.format.bytes(item.bytes),
        if (item.isVideo) DSFormat.resolution(minOf(item.width, item.height)) else null,
    ).joinToString(" · ")

    private companion object {
        const val MUTED = "videoSwipe.isMuted"
    }
}
