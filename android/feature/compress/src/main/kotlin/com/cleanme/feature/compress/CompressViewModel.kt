package com.cleanme.feature.compress

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.compress.CompressiblePhoto
import com.cleanme.core.compress.PhotoCompressor
import com.cleanme.core.compress.PhotoFormat
import com.cleanme.core.compress.PhotoSettings
import com.cleanme.core.compress.VideoCompressor
import com.cleanme.core.compress.VideoMode
import com.cleanme.core.compress.VideoPlan
import com.cleanme.core.compress.VideoProbe
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.data.swipe.CompressCredits
import com.cleanme.core.data.swipe.CompressHandoff
import com.cleanme.core.data.swipe.DailySwipeQuota
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastState
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.media.MediaPixels
import com.cleanme.core.media.MotionPhotos
import com.cleanme.core.media.uri
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.deck.SwipeReviewSession
import com.cleanme.core.vault.VaultLibrary
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A photo or video that can be made lighter. */
data class CompressItem(val media: MediaItem, val photo: CompressiblePhoto? = null) {
    val id: Long get() = media.id
    val motionBytes: Long get() = photo?.motionBytes ?: 0
}

enum class PhotoPreset { Gentle, Compact, RemoveMotion }

/** The user's choices on the settings step. */
data class CompressSettings(
    val preset: PhotoPreset = PhotoPreset.Gentle,
    /** How hard to squeeze in [PhotoPreset.Compact]. */
    val strength: Float = 0.5f,
    val keepsMotion: Boolean = true,
    val isLossless: Boolean = true,
    /** Share to cut from a video, on top of what lossless saves. */
    val reduction: Float = 0.5f,
) {
    val photo: PhotoSettings
        get() = when (preset) {
            PhotoPreset.RemoveMotion -> PhotoSettings(quality = 100, keepsMotion = false, removesMotionOnly = true)
            PhotoPreset.Gentle -> PhotoSettings(quality = 84, keepsMotion = keepsMotion)
            PhotoPreset.Compact -> {
                val share = (strength - STRENGTH.start) / (STRENGTH.endInclusive - STRENGTH.start)
                val cap = when {
                    strength < 0.35f -> null
                    strength < 0.6f -> 4032 // 12 MP
                    strength < 0.8f -> 3264 // 8 MP
                    else -> 2560 // 5 MP
                }
                PhotoSettings((80 - 26 * share).roundToInt(), cap, keepsMotion)
            }
        }

    val video: VideoMode get() = if (isLossless) VideoMode.Lossless else VideoMode.Reduced(reduction.toDouble())

    companion object {
        val STRENGTH = 0.1f..0.9f
    }
}

/** The selected photo shown before and after, really encoded with the current settings. */
data class Sample(
    val index: Int = 0,
    val original: Bitmap? = null,
    val compressed: Bitmap? = null,
    /** Real size after compression, the kept motion included. */
    val bytes: Long? = null,
    val isRendering: Boolean = false,
)

data class CompressUiState(
    val mode: AppMode,
    val isLoading: Boolean = true,
    val items: List<CompressItem> = emptyList(),
    val showsScreenshots: Boolean = false,
    val selection: Set<Long> = emptySet(),
    /** The settings step is open. */
    val isSetup: Boolean = false,
    /** Picked on another screen: this one starts at the settings. */
    val isHandedOver: Boolean = false,
    val settings: CompressSettings = CompressSettings(),
    val sample: Sample = Sample(),
    /** Corrections learned from real encodes, per source format. */
    val calibration: Map<PhotoFormat, Double> = emptyMap(),
    val probes: Map<Long, VideoProbe> = emptyMap(),
    /** The estimate no longer moves by itself. */
    val isEstimateReady: Boolean = false,
) {
    val isVideo: Boolean get() = mode == AppMode.CompressVideos
    val isMotion: Boolean get() = mode == AppMode.LivePhotos
    val visible: List<CompressItem> get() = if (showsScreenshots) items.filter { it.media.isScreenshot } else items
    val hasScreenshots: Boolean get() = mode == AppMode.CompressPhotos && items.any { it.media.isScreenshot }
    val selected: List<CompressItem> get() = items.filter { it.id in selection }
    val allSelected: Boolean get() = visible.isNotEmpty() && visible.all { it.id in selection }

    /** What a row or a header counts: the whole file, or just the motion to drop. */
    fun figure(item: CompressItem): Long = if (isMotion) item.motionBytes else item.media.bytes
    val totalBytes: Long get() = items.sumOf(::figure)
    val selectedBytes: Long get() = selected.sumOf(::figure)

    // The settings step

    val selectedMotion: Int get() = selected.count { it.motionBytes > 0 }

    /** Photos handed over from the swiper can still drop their motion here: they have no other way to it. */
    val presets: List<PhotoPreset>
        get() = when {
            isMotion -> listOf(PhotoPreset.RemoveMotion)
            isHandedOver && selectedMotion > 0 -> PhotoPreset.entries
            else -> listOf(PhotoPreset.Gentle, PhotoPreset.Compact)
        }

    /** Files the run would touch: what free compressions pay for. */
    val runCount: Int get() = if (settings.preset == PhotoPreset.RemoveMotion && !isVideo) selectedMotion else selection.size

    fun plan(item: MediaItem): VideoPlan? = VideoPlan.make(probes[item.id] ?: VideoProbe.estimate(item), item.bytes, settings.video)

    fun estimate(item: CompressItem): Long {
        val photo = item.photo ?: return plan(item.media)?.estimatedBytes ?: item.media.bytes
        val estimate = settings.photo.estimate(photo, calibration[photo.format] ?: 1.0)
        return if (settings.photo.removesMotionOnly || PhotoSettings.isWorthReplacing(photo.bytes, estimate)) estimate else photo.bytes
    }

    val before: Long get() = selected.sumOf { it.media.bytes }
    val after: Long get() = selected.sumOf(::estimate)
    val skipCount: Int get() = selected.count { estimate(it) == it.media.bytes }
    val sampleItem: CompressItem? get() = selected.let { it.getOrNull(sample.index) ?: it.lastOrNull() }
}

@HiltViewModel(assistedFactory = CompressViewModel.Factory::class)
class CompressViewModel @AssistedInject constructor(
    @Assisted private val mode: AppMode,
    @Assisted isHandedOver: Boolean,
    private val library: MediaLibrary,
    private val motion: MotionPhotos,
    private val photos: PhotoCompressor,
    private val videos: VideoCompressor,
    private val pixels: MediaPixels,
    private val runs: CompressRuns,
    private val handoff: CompressHandoff,
    private val vault: VaultLibrary,
    private val dispatchers: AppDispatchers,
    private val strings: Strings,
    private val links: AppLinks,
    val credits: CompressCredits,
    val jobs: BackgroundJobs,
    private val quota: DailySwipeQuota,
) : ViewModel() {
    @AssistedFactory
    interface Factory {
        fun create(mode: AppMode, isHandedOver: Boolean): CompressViewModel
    }

    private val flow = MutableStateFlow(CompressUiState(mode, isHandedOver = isHandedOver))
    val state: StateFlow<CompressUiState> = flow.asStateFlow()
    val run: CompressRun = runs.of(mode)
    val review = SwipeReviewSession()
    val toast = DSToastState()
    val canSwipePhotos: Boolean get() = !quota.current.isExhausted

    init {
        val picked = if (isHandedOver) handoff.take(if (mode == AppMode.CompressVideos) MediaKind.Video else MediaKind.Photo) else null
        viewModelScope.launch { load(picked) }
        viewModelScope.launch { library.revision.drop(1).collect { if (!isHandedOver) load(null) } }
    }

    private suspend fun load(picked: List<MediaItem>?) {
        val snapshot = library.snapshot()
        val items = if (mode == AppMode.CompressVideos) {
            (picked ?: snapshot.videos).sortedByDescending { it.bytes }.map { CompressItem(it) }
        } else {
            val motion = motion.all().associate { it.item.id to it.videoBytes }
            withContext(dispatchers.default) {
                (picked ?: snapshot.photos).mapNotNull { item -> CompressiblePhoto.of(item, motion[item.id] ?: 0)?.let { CompressItem(item, it) } }
                    // Biggest win first: that's the video here, not the whole photo.
                    .let { all -> if (mode == AppMode.LivePhotos) all.filter { it.motionBytes > 0 }.sortedByDescending { it.motionBytes } else all.sortedByDescending { it.media.bytes } }
            }
        }
        val ids = items.mapTo(HashSet()) { it.id }
        flow.update {
            it.copy(isLoading = false, items = items, selection = if (picked != null) ids else it.selection.filterTo(HashSet()) { id -> id in ids })
        }
        if (picked != null) openSetup(isLossless = false)
    }

    // Picking

    fun select(id: Long, isOn: Boolean) = flow.update { it.copy(selection = if (isOn) it.selection + id else it.selection - id) }
    fun toggle(id: Long) = select(id, id !in flow.value.selection)
    fun toggleAll() = flow.update { state ->
        val ids = state.visible.map { it.id }
        state.copy(selection = if (state.allSelected) state.selection - ids.toSet() else state.selection + ids)
    }

    fun showScreenshots(isOn: Boolean) = flow.update { it.copy(showsScreenshots = isOn) }

    suspend fun hide(item: MediaItem): Boolean = (vault.hide(listOf(item)) == VaultLibrary.HideOutcome.Hidden).also { isHidden ->
        if (isHidden) flow.update { state -> state.copy(items = state.items.filter { it.id != item.id }, selection = state.selection - item.id) }
    }

    // Settings

    fun openSetup(isLossless: Boolean = flow.value.settings.isLossless) {
        flow.update { state ->
            val settings = state.settings.copy(isLossless = isLossless)
            state.copy(
                isSetup = true, sample = Sample(), isEstimateReady = false,
                settings = if (settings.preset in state.presets) settings else settings.copy(preset = state.presets.first()),
            )
        }
        viewModelScope.launch {
            // Don't wait forever for a sample or a probe that takes long.
            delay(4000)
            flow.update { it.copy(isEstimateReady = true) }
        }
        if (mode == AppMode.CompressVideos) viewModelScope.launch { probe() }
    }

    fun closeSetup() = flow.update { it.copy(isSetup = false) }
    fun change(action: CompressSettings.() -> CompressSettings) = flow.update { it.copy(settings = it.settings.action()) }

    fun showSample(by: Int) = flow.update { state ->
        val count = state.selection.size
        if (count < 2) state else state.copy(sample = Sample((state.sample.index + by).mod(count)))
    }

    /** Reads codec and bitrate of the selected videos. Applied at once, so the total doesn't tick. */
    private suspend fun probe() {
        val pending = flow.value.selected.map { it.media }.filter { it.id !in flow.value.probes }
        val found = HashMap<Long, VideoProbe>()
        for (video in pending) videos.probe(video.uri, video.bytes)?.let { found[video.id] = it }
        flow.update { it.copy(probes = it.probes + found, isEstimateReady = true) }
    }

    /**
     * Encodes the sample with the current settings for a true preview and size, then uses the result
     * to correct the estimates for photos of the same format.
     */
    suspend fun renderSample() {
        val item = flow.value.sampleItem ?: return
        val photo = item.photo ?: return
        val settings = flow.value.settings.photo
        fun change(action: Sample.() -> Sample) = flow.update { if (it.sampleItem?.id == item.id) it.copy(sample = it.sample.action()) else it }
        change { copy(isRendering = true) }
        val original = flow.value.sample.original ?: pixels.decode(item.media, PREVIEW_SIDE)?.also { change { copy(original = it) } }
        if (settings.removesMotionOnly) {
            // The still stays as is: “after” is the same picture, only lighter.
            change { copy(compressed = original, bytes = settings.estimate(photo), isRendering = false) }
            flow.update { it.copy(isEstimateReady = true) }
            return
        }
        val encoded = try {
            photos.encodeSample(photo, settings)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
        if (encoded == null) {
            change { copy(isRendering = false) }
            flow.update { it.copy(isEstimateReady = true) }
            return
        }
        val preview = withContext(dispatchers.default) { decode(encoded) }
        val predicted = settings.copy(keepsMotion = false).estimate(photo)
        change { copy(compressed = preview, bytes = encoded.size + if (settings.keepsMotion) photo.motionBytes else 0, isRendering = false) }
        flow.update {
            val ratio = (encoded.size.toDouble() / predicted.coerceAtLeast(1)).coerceIn(0.4, 2.5)
            it.copy(calibration = it.calibration + (photo.format to ratio), isEstimateReady = true)
        }
    }

    private fun decode(data: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
        val sample = Integer.highestOneBit((maxOf(bounds.outWidth, bounds.outHeight) / PREVIEW_SIDE).coerceAtLeast(1))
        return BitmapFactory.decodeByteArray(data, 0, data.size, BitmapFactory.Options().apply { inSampleSize = sample })
    }

    // The run

    fun start() {
        val state = flow.value
        when (run) {
            is VideoRun -> run.start(state.selected.map { it.media }, state.settings.video)
            is PhotoRun -> run.start(state.selected.mapNotNull { it.photo }, state.settings.photo)
        }
    }

    fun deleteOriginals(onDone: () -> Unit) {
        val videos = run as? VideoRun ?: return
        viewModelScope.launch {
            if (!videos.deleteOriginals()) return@launch
            onDone()
            toast.show(DSToast(DSGlyph.Trash, strings.get(R.string.the_originals_are_in_trash), Swatch.Grape))
        }
    }

    fun retry() = (run as? PhotoRun)?.retry()
    fun openGallery() = links.openGallery()

    fun finish() {
        run.close()
        flow.update { it.copy(isSetup = false, selection = emptySet(), sample = Sample()) }
    }

    private companion object {
        const val PREVIEW_SIDE = 2000
    }
}
