package com.cleanme.feature.compress

import android.content.Context
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.compress.CompressError
import com.cleanme.core.compress.CompressException
import com.cleanme.core.compress.CompressedFile
import com.cleanme.core.compress.CompressiblePhoto
import com.cleanme.core.compress.MediaPublisher
import com.cleanme.core.compress.PhotoCompressor
import com.cleanme.core.compress.PhotoSettings
import com.cleanme.core.compress.VideoCompressor
import com.cleanme.core.compress.VideoMode
import com.cleanme.core.compress.VideoPlan
import com.cleanme.core.data.album.AlbumStore
import com.cleanme.core.data.cleanup.Cleaner
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.data.swipe.CompressCredits
import com.cleanme.core.data.swipe.CompressHandoff
import com.cleanme.core.data.swipe.SwipeStores
import com.cleanme.core.jobs.BackgroundJob
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.jobs.HeavyWork
import com.cleanme.core.jobs.JobStatus
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.media.uri
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** One photo or video in a run. */
data class CompressJob(
    val item: MediaItem,
    val state: State = State.Waiting,
    /** The output's size in words (“12 MP”, “1080p”), once it's known. */
    val output: String? = null,
    /** The compressed copy in the library, once it's saved. */
    val copyId: Long? = null,
) {
    sealed interface State {
        data object Waiting : State
        data class Working(val progress: Float = 0f) : State

        /** The copy is ready, the library hasn't changed yet. */
        data class Ready(val bytes: Long) : State

        /** The copy is in the library. */
        data class Done(val bytes: Long) : State

        /** Already efficient: re-encoding wouldn't make it noticeably smaller. */
        data object Skipped : State
        data class Failed(val error: CompressError) : State
        data object Cancelled : State
    }

    val id: Long get() = item.id
    val newBytes: Long? get() = when (state) { is State.Ready -> state.bytes; is State.Done -> state.bytes; else -> null }
    val savedBytes: Long get() = newBytes?.let { (item.bytes - it).coerceAtLeast(0) } ?: 0
    val isActive: Boolean get() = state is State.Working
    val progress: Float get() = when (state) { State.Waiting -> 0f; is State.Working -> state.progress; else -> 1f }
}

data class RunState(
    val phase: Phase = Phase.Idle,
    val jobs: List<CompressJob> = emptyList(),
    val outcome: Outcome = Outcome.Done,
    val isCancelling: Boolean = false,
    /** What the run still waits for, in the genitive. */
    val waitingBehind: String? = null,
    /** The run only drops the motion of motion photos. */
    val removesMotion: Boolean = false,
    /** Videos: the originals are on their way to the trash, or there already. */
    val isDeletingOriginals: Boolean = false,
    val originalsDeleted: Boolean = false,
) {
    enum class Phase {
        Idle, Running,

        /** Photos: the copies are ready and the system asks to confirm the swap. */
        Replacing, Finished
    }

    enum class Outcome { Done, Declined, Failed, Cancelled }

    val savedBytes: Long get() = jobs.sumOf { it.savedBytes }
    val finishedCount: Int get() = jobs.count { it.progress >= 1 }
    val done: List<CompressJob> get() = jobs.filter { it.state is CompressJob.State.Done && it.savedBytes > 0 }
    val ready: List<CompressJob> get() = jobs.filter { it.state is CompressJob.State.Ready }
    val skipped: Int get() = jobs.count { it.state == CompressJob.State.Skipped }
    val failed: Int get() = jobs.count { it.state is CompressJob.State.Failed }
    val cancelled: Int get() = jobs.count { it.state == CompressJob.State.Cancelled }
    val position: Int get() = minOf(finishedCount + 1, jobs.size)

    /** Videos whose before and after can be shown: both files are still in the library. */
    val comparable: List<CompressJob> get() = if (originalsDeleted) emptyList() else done.filter { it.copyId != null }

    /** Long videos weigh more than short ones; photos all weigh the same. */
    val progress: Float
        get() {
            val total = jobs.sumOf { weight(it) }
            return if (total == 0.0) 0f else (jobs.sumOf { it.progress * weight(it) } / total).toFloat()
        }

    private fun weight(job: CompressJob) = maxOf(job.item.durationMs / 1000.0, 1.0)
}

/**
 * A compression that outlives its screen: it goes on behind the snackbar and the notification, and
 * its result waits until it's been seen. Main thread only.
 */
abstract class CompressRun(override val mode: AppMode, protected val tools: CompressTools) : BackgroundJob {
    private val flow = MutableStateFlow(RunState())
    val state: StateFlow<RunState> = flow.asStateFlow()

    private val jobStatus = MutableStateFlow<JobStatus?>(null)
    override val status: StateFlow<JobStatus?> = jobStatus.asStateFlow()
    override val keepsResult = true

    private var task: Job? = null
    protected var folder: File? = null
        private set

    /** Named in the genitive for whoever waits behind it. */
    protected abstract val title: String

    init {
        tools.scope.launch(tools.dispatchers.main) {
            tools.heavyWork.revision.collect { change { copy(waitingBehind = tools.heavyWork.waitingBehind(this@CompressRun)) } }
        }
        tools.scope.launch(tools.dispatchers.main) { flow.collect { jobStatus.value = status(it, tools.strings) } }
    }

    /** What the snackbar and the notification say. */
    protected abstract fun status(state: RunState, strings: Strings): JobStatus?

    protected fun change(action: RunState.() -> RunState) = flow.update(action)
    protected fun change(id: Long, action: CompressJob.() -> CompressJob) =
        change { copy(jobs = jobs.map { if (it.id == id) it.action() else it }) }

    /** Runs [work] over every item in turn, then [finish]. Another heavy job goes first. */
    protected fun launch(items: List<MediaItem>, removesMotion: Boolean, work: suspend (CompressJob, File) -> Unit, finish: suspend () -> Unit) {
        if (state.value.phase == RunState.Phase.Running || state.value.phase == RunState.Phase.Replacing || items.isEmpty()) return
        cleanUp()
        val directory = tools.context.cacheDir.resolve("compress/${UUID.randomUUID()}").apply { mkdirs() }
        folder = directory
        change { RunState(RunState.Phase.Running, items.map { CompressJob(it) }, removesMotion = removesMotion) }
        tools.jobs.track(this)
        task = tools.scope.launch(tools.dispatchers.main) {
            try {
                tools.heavyWork.perform(HeavyWork.Kind.Job, this@CompressRun, title) {
                    for (job in state.value.jobs) {
                        change(job.id) { copy(state = CompressJob.State.Working()) }
                        try {
                            work(job, directory)
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (failure: Exception) {
                            change(job.id) { copy(state = CompressJob.State.Failed((failure as? CompressException)?.error ?: CompressError.Unknown)) }
                        }
                    }
                }
                finish()
            } catch (cancelled: CancellationException) {
                withContext(NonCancellable) { stopped() }
                throw cancelled
            }
        }
    }

    /** Cancelled: whatever hadn't reached the library is dropped. */
    private fun stopped() {
        change {
            copy(
                phase = RunState.Phase.Finished, isCancelling = false, outcome = if (done.isEmpty()) RunState.Outcome.Cancelled else RunState.Outcome.Done,
                jobs = jobs.map { if (it.progress < 1 || it.state is CompressJob.State.Ready) it.copy(state = CompressJob.State.Cancelled) else it },
            )
        }
        spend(state.value.done.size)
        cleanUp()
    }

    /** Free compressions pay only for what really got lighter. */
    protected fun spend(count: Int) {
        if (count > 0) tools.credits.spend(count)
    }

    fun cancel() {
        if (state.value.phase != RunState.Phase.Running) return
        change { copy(isCancelling = true) }
        task?.cancel()
    }

    override fun cancelJob() = cancel()

    /** The result has been seen: back to a clean slate. */
    fun close() {
        tools.jobs.release(this)
        cleanUp()
        change { RunState() }
    }

    protected fun cleanUp() {
        folder?.deleteRecursively()
        folder = null
    }

    protected fun detail(state: RunState, strings: Strings): String = strings.get(R.string.of_2, state.position, state.jobs.size) +
        if (state.savedBytes > 0) " · −${strings.format.bytes(state.savedBytes)}" else ""
}

/** What every run needs. */
class CompressTools @Inject constructor(
    @param:ApplicationContext val context: Context,
    val heavyWork: HeavyWork,
    val jobs: BackgroundJobs,
    val credits: CompressCredits,
    val publisher: MediaPublisher,
    val cleaner: Cleaner,
    val progress: CleanupProgress,
    val albums: AlbumStore,
    val stores: SwipeStores,
    val handoff: CompressHandoff,
    val strings: Strings,
    val dispatchers: AppDispatchers,
    @param:ApplicationScope val scope: CoroutineScope,
) {
    /**
     * Puts the copy next to its original, in the same albums. It was looked at together with the
     * original, so a swipe deck that is done with one doesn't deal the other.
     */
    suspend fun publish(copy: CompressedFile, original: MediaItem): Long {
        val id = publisher.publish(copy, original)
        albums.addCopy(original.id, id)
        val kept = stores.kept(original.kind)
        val handled = if (original.isVideo) stores.handledVideos else stores.handledPhotos
        if (original.id in handled) kept.insert(id)
        return id
    }

    /** Takes copies back that never got to replace anything. */
    suspend fun withdraw(ids: List<Long>, kind: MediaKind) {
        publisher.remove(ids, kind)
        albums.forget(ids)
        ids.forEach(stores.kept(kind)::remove)
    }
}

/** Photos: every copy is made first, then all originals are swapped with one system prompt. */
class PhotoRun(mode: AppMode, tools: CompressTools, private val compressor: PhotoCompressor) : CompressRun(mode, tools) {
    private val copies = HashMap<Long, CompressedFile>()
    override val title: String
        get() = tools.strings.get(if (state.value.removesMotion) R.string.motion_photo_processing else R.string.photo_compression)

    fun start(photos: List<CompressiblePhoto>, settings: PhotoSettings) {
        copies.clear()
        val byId = photos.associateBy { it.id }
        // Plain photos have nothing to drop: they stay out of such a run.
        val items = photos.filter { !settings.removesMotionOnly || it.isMotion }.map { it.item }
        launch(items, settings.removesMotionOnly, { job, folder -> compress(byId.getValue(job.id), settings, folder) }, ::replace)
    }

    private suspend fun compress(photo: CompressiblePhoto, settings: PhotoSettings, folder: File) {
        change(photo.id) { copy(state = CompressJob.State.Working(0.4f)) }
        val copy = compressor.compress(photo, settings, folder.resolve("${photo.id}"))
        // Dropping motion is what was asked for, however little it frees.
        val isWorth = if (settings.removesMotionOnly) copy.bytes in 1 until photo.bytes else PhotoSettings.isWorthReplacing(photo.bytes, copy.bytes)
        if (!isWorth) {
            copy.file.delete()
            change(photo.id) { copy(state = CompressJob.State.Skipped) }
            return
        }
        copies[photo.id] = copy
        change(photo.id) { copy(state = CompressJob.State.Ready(copy.bytes), output = tools.strings.format.megapixels(settings.outputMegapixels(photo))) }
    }

    /** Shows the system prompt again after it was declined. */
    fun retry() {
        if (state.value.outcome != RunState.Outcome.Declined) return
        tools.scope.launch(tools.dispatchers.main) { replace() }
    }

    private suspend fun replace() {
        val ready = state.value.ready
        if (ready.isEmpty()) {
            report()
            change { copy(phase = RunState.Phase.Finished) }
            return
        }
        change { copy(phase = RunState.Phase.Replacing, outcome = RunState.Outcome.Done) }
        // Copies go in first: whatever happens next, no photo is ever without its picture.
        val published = HashMap<Long, Long>()
        for (job in ready) {
            try {
                published[job.id] = tools.publish(copies.getValue(job.id), job.item)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                change(job.id) { copy(state = CompressJob.State.Failed(CompressError.Unknown)) }
            }
        }
        val gone = tools.cleaner.delete(ready.map { it.item }.filter { it.id in published }, countsAsCleanup = false).mapTo(HashSet()) { it.id }
        tools.withdraw(published.filterKeys { it !in gone }.values.toList(), MediaKind.Photo)
        change {
            copy(
                phase = RunState.Phase.Finished,
                outcome = if (gone.isNotEmpty()) RunState.Outcome.Done else if (published.isEmpty()) RunState.Outcome.Failed else RunState.Outcome.Declined,
                jobs = jobs.map { job ->
                    val bytes = (job.state as? CompressJob.State.Ready)?.bytes
                    if (bytes != null && job.id in gone) job.copy(state = CompressJob.State.Done(bytes), copyId = published[job.id]) else job
                },
            )
        }
        val done = state.value.done
        if (done.isNotEmpty()) {
            tools.progress.record(done.sumOf { it.savedBytes }, done.size, CleanupProgress.Source.Compression)
            spend(done.size)
            cleanUp()
        }
        report(gone)
    }

    private fun report(gone: Set<Long> = emptySet()) {
        val handled = state.value.jobs.filter { it.state is CompressJob.State.Done || it.state == CompressJob.State.Skipped }.mapTo(HashSet()) { it.id }
        tools.handoff.report(CompressHandoff.Outcome(handled, gone))
    }

    override fun status(state: RunState, strings: Strings): JobStatus? {
        val motion = state.removesMotion
        return when (state.phase) {
            RunState.Phase.Idle -> null
            RunState.Phase.Running -> if (!state.isCancelling && state.waitingBehind != null) {
                JobStatus(
                    strings.get(if (motion) R.string.removing_live_is_queued else R.string.photo_compression_is_queued), strings.get(R.string.starts_after, state.waitingBehind), 0f,
                    isQueued = true,
                )
            } else {
                JobStatus(
                    strings.get(if (state.isCancelling) R.string.stopping else if (motion) R.string.removing_live else R.string.compressing_photos), detail(state, strings), state.progress,
                    canCancel = !state.isCancelling,
                )
            }
            RunState.Phase.Replacing ->
                JobStatus(strings.get(R.string.confirm_the_replacement), strings.get(R.string.the_originals_will_go_to_trash), state.progress, canCancel = false)
            RunState.Phase.Finished -> when (state.outcome) {
                RunState.Outcome.Cancelled -> null
                RunState.Outcome.Declined -> JobStatus(strings.get(R.string.replacement_not_confirmed), strings.get(R.string.open_to_try_again), null)
                RunState.Outcome.Failed -> JobStatus(strings.get(R.string.couldnt_replace), strings.get(R.string.see_the_details), null)
                RunState.Outcome.Done -> {
                    val saved = state.savedBytes
                    JobStatus(
                        strings.get(if (motion) { if (saved > 0) R.string.live_removed else R.string.done } else if (saved > 0) R.string.photos_compressed else R.string.compression_finished),
                        if (saved > 0) strings.get(R.string.saved_2, strings.format.bytes(saved)) else strings.get(R.string.see_the_result), null,
                    )
                }
            }
        }
    }
}

/** Videos: each copy goes to the library next to its original; the user deletes the originals after a look. */
class VideoRun(tools: CompressTools, private val compressor: VideoCompressor) : CompressRun(AppMode.CompressVideos, tools) {
    override val title: String get() = tools.strings.get(R.string.video_compression)

    fun start(videos: List<MediaItem>, mode: VideoMode) = launch(videos, false, { job, folder -> compress(job.item, mode, folder) }) {
        spend(state.value.done.size)
        change { copy(phase = RunState.Phase.Finished) }
        // Deleting the originals is up to the user, so only skipped ones are settled.
        report(state.value.jobs.filter { it.state == CompressJob.State.Skipped || it.state is CompressJob.State.Done })
        cleanUp()
    }

    private suspend fun compress(video: MediaItem, mode: VideoMode, folder: File) {
        val probe = compressor.probe(video.uri, video.bytes) ?: throw CompressException(CompressError.Unknown)
        val plan = VideoPlan.make(probe, video.bytes, mode)
        if (plan == null) {
            change(video.id) { copy(state = CompressJob.State.Skipped) }
            return
        }
        val free = DeviceStorage.current()?.free
        if (free != null && free < plan.estimatedBytes * 2 + SPARE_BYTES) throw CompressException(CompressError.NotEnoughSpace)
        change(video.id) { copy(output = DSFormat.resolution(plan.shortSide)) }
        val copy = compressor.compress(video.uri, plan, probe, video.takenAt, folder.resolve("${video.id}.mp4")) { progress ->
            change(video.id) { copy(state = CompressJob.State.Working(progress * 0.97f)) }
        }
        if (copy.bytes <= 0 || copy.bytes >= video.bytes * (1 - VideoPlan.MINIMUM_GAIN / 2)) {
            copy.file.delete()
            change(video.id) { copy(state = CompressJob.State.Skipped) }
            return
        }
        val id = withContext(NonCancellable) { tools.publish(copy, video) }
        copy.file.delete()
        change(video.id) { copy(state = CompressJob.State.Done(copy.bytes), copyId = id) }
    }

    suspend fun deleteOriginals(): Boolean {
        val done = state.value.done
        if (done.isEmpty() || state.value.isDeletingOriginals) return false
        change { copy(isDeletingOriginals = true) }
        try {
            val gone = tools.cleaner.delete(done.map { it.item }, countsAsCleanup = false).mapTo(HashSet()) { it.id }
            if (gone.isEmpty()) return false
            // The originals' full size isn't freed, the copies stay: only the saving is.
            val freed = done.filter { it.id in gone }
            tools.progress.record(freed.sumOf { it.savedBytes }, freed.size, CleanupProgress.Source.Compression)
            tools.handoff.report(CompressHandoff.Outcome(gone, gone))
            change { copy(originalsDeleted = true) }
            return true
        } finally {
            change { copy(isDeletingOriginals = false) }
        }
    }

    private fun report(jobs: List<CompressJob>) = tools.handoff.report(CompressHandoff.Outcome(jobs.mapTo(HashSet()) { it.id }, emptySet()))

    override fun status(state: RunState, strings: Strings): JobStatus? = when (state.phase) {
        RunState.Phase.Idle -> null
        RunState.Phase.Finished -> {
            val saved = state.savedBytes
            JobStatus(
                strings.get(if (saved > 0) R.string.videos_compressed_2 else R.string.compression_finished),
                if (saved > 0) strings.get(R.string.delete_the_originals_to_free_up, strings.format.bytes(saved)) else strings.get(R.string.see_the_result), null,
            )
        }
        else -> if (!state.isCancelling && state.waitingBehind != null) {
            JobStatus(strings.get(R.string.video_compression_is_queued), strings.get(R.string.starts_after, state.waitingBehind), 0f, isQueued = true)
        } else {
            JobStatus(strings.get(if (state.isCancelling) R.string.stopping else R.string.compressing_videos), detail(state, strings), state.progress, canCancel = !state.isCancelling)
        }
    }

    private companion object {
        const val SPARE_BYTES = 300_000_000L
    }
}

/** The app's three runs, one per mode. */
@Singleton
class CompressRuns @Inject constructor(tools: CompressTools, photos: PhotoCompressor, videos: VideoCompressor) {
    val photos = PhotoRun(AppMode.CompressPhotos, tools, photos)
    val motion = PhotoRun(AppMode.LivePhotos, tools, photos)
    val videos = VideoRun(tools, videos)

    fun of(mode: AppMode): CompressRun = when (mode) {
        AppMode.CompressVideos -> videos
        AppMode.LivePhotos -> motion
        else -> photos
    }
}
