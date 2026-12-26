package com.cleanme.feature.similar

import com.cleanme.core.analysis.BestReason
import com.cleanme.core.analysis.SimilarDecisions
import com.cleanme.core.analysis.SimilarGroup
import com.cleanme.core.analysis.SimilarScanResult
import com.cleanme.core.model.MediaItem

/** Duplicates (the same picture) and similar shots (the same moment). */
enum class SimilarTab { Duplicates, Similar }

/**
 * The groups still waiting for a decision, and what the user decided so far. Immutable: every action
 * gives a new board, so the last one is undone by going back to the board before it.
 */
data class SimilarBoard(
    val duplicates: List<SimilarGroup> = emptyList(),
    val similar: List<SimilarGroup> = emptyList(),
    val decisions: SimilarDecisions = SimilarDecisions(),
    /** Deleted this session: a scan that started earlier may still list them. */
    private val gone: Set<Long> = emptySet(),
) {
    val isEmpty: Boolean get() = duplicates.isEmpty() && similar.isEmpty()
    val count: Int get() = duplicates.size + similar.size
    val reclaimable: Long get() = (duplicates + similar).sumOf { it.reclaimableBytes }

    /** The best photo of every group in both tabs: never suggested for deletion anywhere. */
    private val protected: Set<Long> = (duplicates + similar).mapTo(HashSet()) { it.bestId }

    /** Photos marked for deletion, across both tabs. */
    val selection: Set<Long> = (duplicates + similar).flatMapTo(HashSet()) { group ->
        group.photos.filter { decisions.isSelected(it, group, protected) }.map { it.id }
    }

    fun groups(tab: SimilarTab) = if (tab == SimilarTab.Duplicates) duplicates else similar
    fun isReviewed(group: SimilarGroup) = decisions.isReviewed(group)
    fun marked(group: SimilarGroup): List<MediaItem> = group.photos.filter { it.id in selection }
    fun group(id: String): SimilarGroup? = duplicates.firstOrNull { it.id == id } ?: similar.firstOrNull { it.id == id }

    /**
     * Groups the bottom button works on: every duplicate group (copies are safe to delete), but only
     * similar groups the user has looked at.
     */
    fun bulkGroups(tab: SimilarTab) = groups(tab).filter { tab == SimilarTab.Duplicates || isReviewed(it) }

    /**
     * What deleting from [groups] would take. The last line of defence: a duplicate group never
     * loses every copy, whatever ended up ticked.
     */
    fun deletable(groups: List<SimilarGroup>): List<MediaItem> = groups.flatMap { group ->
        val marked = marked(group)
        if (group.kind == SimilarGroup.Kind.Duplicate && marked.size == group.photos.size) marked.filter { it.id != group.bestId } else marked
    }.distinctBy { it.id }

    fun allSuggested(tab: SimilarTab): Boolean {
        val suggested = groups(tab).flatMap(::suggested)
        return suggested.isNotEmpty() && suggested.all { it.id in selection }
    }

    private fun suggested(group: SimilarGroup) = group.photos.filter { decisions.suggestsDeleting(it, group, protected) }
    private fun deciding(change: SimilarDecisions.() -> SimilarDecisions) = copy(decisions = decisions.change())

    fun toggled(photo: MediaItem, group: SimilarGroup) =
        deciding { withSelected(photo.id !in selection, photo, group, protected).withReviewed(group) }

    fun marking(photo: MediaItem, isOn: Boolean): SimilarBoard {
        val group = (duplicates + similar).firstOrNull { group -> group.photos.any { it.id == photo.id } } ?: return this
        return deciding { withSelected(isOn, photo, group, protected) }
    }

    /** “Select” on a group: ticks what the app suggests deleting. */
    fun selectedSuggested(group: SimilarGroup) = deciding {
        suggested(group).fold(this) { all, photo -> all.withSelected(true, photo, group, protected) }.withReviewed(group)
    }

    /** “Select all” trusts the suggestions (and counts as a look at each group), “Deselect all” clears them. */
    fun toggledAll(tab: SimilarTab): SimilarBoard {
        val selects = !allSuggested(tab)
        return deciding {
            groups(tab).fold(this) { all, group ->
                val ticked = group.photos.fold(all) { some, photo ->
                    some.withSelected(selects && (photo.id in selection || suggestsDeleting(photo, group, protected)), photo, group, protected)
                }
                if (selects) ticked.withReviewed(group) else ticked
            }
        }
    }

    /** Makes [photo] the keeper: it moves to the front and the rest get ticked. */
    fun madeBest(photo: MediaItem, group: SimilarGroup): SimilarBoard {
        val updated = group.copy(photos = listOf(photo) + group.photos.filter { it.id != photo.id }, bestId = photo.id, reason = BestReason.ChosenByUser)
        val board = replacing(group.id, updated).deciding { withBest(photo, group) }
        return board.deciding {
            updated.photos.fold(this) { all, other -> all.withSelected(suggestsDeleting(other, updated, board.protected), other, updated, board.protected) }.withReviewed(updated)
        }
    }

    /** “Keep all”: nothing from this group gets deleted, now or after a rescan. */
    fun keptAll(group: SimilarGroup) = replacing(group.id, null).deciding { keeping(group.photos) }

    private fun replacing(id: String, group: SimilarGroup?): SimilarBoard {
        fun List<SimilarGroup>.swap() = mapNotNull { if (it.id == id) group else it }
        return copy(duplicates = duplicates.swap(), similar = similar.swap())
    }

    /** Photos gone from the library; a group the user deleted from ([decided]) is done. */
    fun without(ids: Set<Long>, decided: List<SimilarGroup> = emptyList()): SimilarBoard {
        val kept = decided.filter { group -> group.photos.any { it.id in ids } }.flatMap { group -> group.photos.filter { it.id !in ids } }
        val board = copy(decisions = decisions.keeping(kept).forgetting(ids), gone = gone + ids)
        return board.copy(duplicates = duplicates.mapNotNull(board::prepared), similar = similar.mapNotNull(board::prepared))
    }

    /** Drops deleted photos and finished groups, applies the user's choice of best. */
    private fun prepared(group: SimilarGroup): SimilarGroup? {
        val photos = group.photos.filter { it.id !in gone }
        if (photos.size < 2) return null
        val chosen = photos.firstOrNull { it.id in decisions.best }
        val best = chosen ?: photos.firstOrNull { it.id == group.bestId } ?: photos.first()
        val reason = when {
            best.id == group.bestId -> group.reason
            chosen != null -> BestReason.ChosenByUser
            else -> BestReason.FirstShot
        }
        return group.copy(photos = listOf(best) + photos.filter { it.id != best.id }, bestId = best.id, reason = reason).takeUnless(decisions::isResolved)
    }

    /**
     * The groups of a finished scan. [keepsOrder] leaves known groups where they were, so a quiet
     * rescan doesn't shuffle the list under the user's finger.
     */
    fun with(result: SimilarScanResult, keepsOrder: Boolean): SimilarBoard {
        val rank = HashMap<Long, Int>()
        if (keepsOrder) (duplicates + similar).forEachIndexed { index, group -> group.photos.forEach { rank[it.id] = index } }
        fun arrange(groups: List<SimilarGroup>): List<SimilarGroup> {
            val ready = groups.mapNotNull(::prepared)
            // Fresh start: groups nobody has looked at come first.
            if (rank.isEmpty()) return ready.sortedBy(decisions::isReviewed)
            return ready.sortedBy { group -> group.photos.minOf { rank[it.id] ?: Int.MAX_VALUE } }
        }
        return copy(duplicates = arrange(result.duplicates), similar = arrange(result.similar))
    }

    /** The tab with more photos to clean. Duplicates win a tie: they're the safer place to start. */
    val fullerTab: SimilarTab
        get() {
            fun extra(groups: List<SimilarGroup>) = groups.sumOf { it.photos.size - 1 }
            return if (extra(similar) > extra(duplicates)) SimilarTab.Similar else SimilarTab.Duplicates
        }
}
