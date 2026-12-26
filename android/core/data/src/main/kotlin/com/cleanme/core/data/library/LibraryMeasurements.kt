package com.cleanme.core.data.library

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.data.swipe.SwipeStores
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.media.MotionPhotos
import java.time.LocalDateTime
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Shares measurements of the library between the screens that show them. */
@Singleton
class LibraryMeasurements @Inject constructor(
    private val library: MediaLibrary,
    private val motion: MotionPhotos,
    private val stores: SwipeStores,
    private val time: AppTime,
    private val dispatchers: AppDispatchers,
    private val flags: LaunchFlags,
) {
    private var estimate: Pair<Int, LibraryEstimate>? = null
    private val turn = Mutex()

    /** Kept until the library changes. */
    suspend fun estimate(): LibraryEstimate = turn.withLock {
        if ("demoLibrary" in flags) return LibraryEstimate.Demo
        val snapshot = library.snapshot()
        estimate?.let { (revision, value) -> if (revision == snapshot.revision) return value }
        val photos = motion.all()
        withContext(dispatchers.default) {
            LibraryEstimate.measure(snapshot, photos, LocalDateTime.ofInstant(time.now(), time.zone()), time.zone())
        }.also { estimate = snapshot.revision to it }
    }

    suspend fun breakdown(): LibraryBreakdown {
        if ("demoLibrary" in flags) return LibraryBreakdown.Demo
        val snapshot = library.snapshot()
        val photos = motion.all()
        return withContext(dispatchers.default) { LibraryBreakdown.of(snapshot.items, photos.mapTo(HashSet()) { it.item.id }) }
    }

    suspend fun digest(): LibraryDigest {
        val snapshot = library.snapshot()
        return withContext(dispatchers.default) {
            LibraryDigest.measure(snapshot, stores.keptVideos.ids.value, stores.handledPhotos, time.millis())
        }
    }
}
