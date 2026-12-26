package com.cleanme.core.data.library

import com.cleanme.core.model.MediaItem
import kotlin.math.roundToInt

/** What the library is made of: how much each kind of media weighs. */
data class LibraryBreakdown(val groups: Map<Kind, LibraryEstimate.Group> = emptyMap()) {
    enum class Kind { Videos, Photos, Motion, Screenshots }

    val bytes: Long = groups.values.sumOf { it.bytes }
    val count: Int = groups.values.sumOf { it.count }

    /** Everything the photo swipes deal: all but the videos. */
    val photoCount: Int get() = count - this[Kind.Videos].count

    operator fun get(kind: Kind): LibraryEstimate.Group = groups[kind] ?: LibraryEstimate.Group()

    /** Kinds that have anything in them, heaviest first. */
    val kinds: List<Kind> get() = Kind.entries.filter { this[it].count > 0 }.sortedByDescending { this[it].bytes }

    /** Share of the whole library: “18%”, “<1%”, “>99%”. */
    fun share(of: Long): String {
        if (bytes <= 0) return "0%"
        val value = of * 100.0 / bytes
        return if (of > 0 && value < 1) "<1%" else if (value > 99 && of < bytes) ">99%" else "${value.roundToInt()}%"
    }

    companion object {
        fun of(items: List<MediaItem>, motion: Set<Long>) = LibraryBreakdown(
            items.groupBy {
                when {
                    it.isVideo -> Kind.Videos
                    it.isScreenshot -> Kind.Screenshots
                    it.id in motion -> Kind.Motion
                    else -> Kind.Photos
                }
            }.mapValues { (_, group) -> LibraryEstimate.Group(group.size, group.sumOf { it.bytes }) },
        )

        /** Goes with [LibraryEstimate.Demo]. */
        val Demo = LibraryBreakdown(
            mapOf(
                Kind.Videos to LibraryEstimate.Group(1_240, 21_400_000_000), Kind.Photos to LibraryEstimate.Group(9_870, 18_200_000_000),
                Kind.Motion to LibraryEstimate.Group(1_630, 6_100_000_000), Kind.Screenshots to LibraryEstimate.Group(740, 1_900_000_000),
            ),
        )
    }
}
