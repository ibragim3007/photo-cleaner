package com.cleanme.core.analysis

import com.cleanme.core.model.MediaItem
import kotlinx.serialization.Serializable

/** Why the app picked a photo as the one to keep. */
@Serializable
enum class BestReason {
    Favorite, Resolution, LessCompressed, Original, Sharper, Faces, Aesthetics, FirstShot, ChosenByUser
}

/** A set of photos the user probably needs only one of. */
data class SimilarGroup(
    val kind: Kind,
    /** Best photo first, the rest by date. */
    val photos: List<MediaItem>,
    val bestId: Long,
    val reason: BestReason,
) {
    enum class Kind {
        /** Same picture: byte copies, re-saved or resized versions. Safe to delete all but one. */
        Duplicate,

        /** Same moment: series and near-identical shots. Worth a look before deleting. */
        Similar,
    }

    /** Stable while the members stay the same. */
    val id: String = (if (kind == Kind.Duplicate) "d:" else "s:") + photos.map { it.id }.sorted().joinToString("|")
    val best: MediaItem? get() = photos.firstOrNull { it.id == bestId }
    val others: List<MediaItem> get() = photos.filter { it.id != bestId }
    val takenAt: Long get() = photos.minOf { it.takenAt }

    /** What deleting everything but the best frees. */
    val reclaimableBytes: Long get() = others.sumOf { it.bytes }
}

data class SimilarScanResult(val duplicates: List<SimilarGroup>, val similar: List<SimilarGroup>) {
    val all: List<SimilarGroup> get() = duplicates + similar

    companion object {
        val Empty = SimilarScanResult(emptyList(), emptyList())
    }
}

data class ScanProgress(
    val phase: Phase = Phase.Reading,
    val done: Int = 0,
    val total: Int = 0,
    /** The phone is hot and the scan has slowed down to let it cool. */
    val isCooling: Boolean = false,
) {
    /** [from]…[to]: the share of the whole scan the phase takes. */
    enum class Phase(internal val from: Float, internal val to: Float) {
        // Similar
        Reading(0f, 0.05f),
        Fingerprinting(0.05f, 0.6f),
        Comparing(0.6f, 0.8f),
        Ranking(0.8f, 1f),

        // Junk
        Analyzing(0.05f, 0.85f),
        Checking(0.85f, 1f),
    }

    val overall: Float
        get() = phase.from + (phase.to - phase.from) * if (total > 0) done.toFloat() / total else 0f
}
