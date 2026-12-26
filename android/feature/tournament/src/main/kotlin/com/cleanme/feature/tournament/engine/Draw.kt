package com.cleanme.feature.tournament.engine

import com.cleanme.core.model.MediaItem
import java.time.Instant
import java.time.ZoneId
import kotlin.random.Random
import kotlinx.serialization.Serializable

/** Picks the photos that play: runs that may be series of similar shots, and the draw of a cup. */
object Draw {
    /** Shots of one series are taken at most this far apart. */
    private const val SERIES_GAP_MS = 30_000L

    /** More than this at once is a chore; the rest come as the next series. */
    const val LONGEST_SERIES = 12

    /** Shots closer in time than this are one moment: a cup takes one of them. */
    private const val SAME_MOMENT_MS = 60_000L

    private val MediaItem.isPortrait: Boolean get() = displayHeight > displayWidth

    /**
     * Runs of shots taken one after another the same way up. [photos] are newest first; within a run
     * the oldest shot comes first.
     */
    fun runs(photos: List<MediaItem>, settled: Set<Long>): List<List<MediaItem>> {
        val runs = mutableListOf<List<MediaItem>>()
        var run = mutableListOf<MediaItem>()
        for (photo in photos) {
            if (photo.id in settled) continue
            val last = run.lastOrNull()
            if (last != null && (last.takenAt - photo.takenAt > SERIES_GAP_MS || last.isPortrait != photo.isPortrait)) {
                if (run.size > 1) runs += run.reversed()
                run = mutableListOf()
            }
            run += photo
        }
        if (run.size > 1) runs += run.reversed()
        return runs
    }

    /** Years with enough photos for the smallest cup, newest first. */
    fun years(photos: List<MediaItem>, zone: ZoneId): List<Int> =
        photos.groupingBy { it.year(zone) }.eachCount().filter { it.value >= CupMatch.Sizes.first() }.keys.sortedDescending()

    fun MediaItem.year(zone: ZoneId): Int = Instant.ofEpochMilli(takenAt).atZone(zone).year

    /**
     * [size] random photos. Shots that haven't been in a cup go first, one from each moment; only
     * when those run out come the rest. `null` when there aren't enough photos at all.
     */
    fun cup(size: Int, photos: List<MediaItem>, seen: Set<Long>, random: Random = Random.Default): List<Long>? {
        if (photos.size < size) return null
        val (known, fresh) = photos.shuffled(random).partition { it.id in seen }
        val chosen = mutableListOf<Long>()
        val spare = mutableListOf<Long>()
        val moments = HashSet<Long>()
        for (photo in fresh + known) {
            if (chosen.size == size) break
            // The neighboring slots too, so shots on both sides of a slot's edge don't meet.
            val slot = Math.floorDiv(photo.takenAt, SAME_MOMENT_MS)
            if ((slot - 1..slot + 1).any(moments::contains)) spare += photo.id else {
                moments += slot
                chosen += photo.id
            }
        }
        return (chosen + spare.take(size - chosen.size)).shuffled(random)
    }
}

/** A cup's winner in the hall of the best shots. */
@Serializable
data class HallEntry(
    val id: Long,
    /** How many shots it beat its way through; the biggest cup, if it won several. */
    val cup: Int,
    val date: Long,
)

/** Everything the tournament remembers between matches. */
@Serializable
data class TournamentRecords(
    /** Every shot of a finished series: it doesn't come up again. */
    val settled: Set<Long> = emptySet(),
    /** Losers of finished series, waiting for the user to check and delete them. */
    val marked: List<Long> = emptyList(),
    /** Newest first. */
    val hall: List<HallEntry> = emptyList(),
    /** Shots that have been in a cup: the next draw prefers others. */
    val seen: Set<Long> = emptySet(),
) {
    /** A finished series: losers are marked, nobody plays again. */
    fun settling(match: SeriesMatch): TournamentRecords {
        val result = match.standing
        val winner = result.winner ?: return this
        // The winner and the spared are safe, whatever was marked before.
        val safe = result.spared.toSet() + winner
        return copy(settled = settled + match.shots, marked = (marked.filter { it !in safe } + result.lost).distinct())
    }

    /** A finished cup: the winner goes to the top of the hall and is safe from deletion. */
    fun crowning(id: Long, cup: Int, now: Long): TournamentRecords {
        val best = maxOf(cup, hall.firstOrNull { it.id == id }?.cup ?: 0)
        return copy(hall = listOf(HallEntry(id, best, now)) + hall.filter { it.id != id }, marked = marked - id)
    }

    /** Gone from the library: nothing to remember. */
    fun forgetting(ids: Set<Long>) =
        TournamentRecords(settled - ids, marked.filter { it !in ids }, hall.filter { it.id !in ids }, seen - ids)
}

/** The matches left unfinished, to go on from the same pair. */
@Serializable
data class TournamentMatches(val series: SeriesMatch? = null, val cup: CupMatch? = null)
