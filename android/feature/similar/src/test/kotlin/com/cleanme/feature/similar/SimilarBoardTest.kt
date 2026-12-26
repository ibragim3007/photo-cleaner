package com.cleanme.feature.similar

import com.cleanme.core.analysis.BestReason
import com.cleanme.core.analysis.SimilarGroup
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.photo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SimilarBoardTest {
    private fun group(kind: SimilarGroup.Kind, vararg ids: Long) = SimilarGroup(kind, ids.map { photo(it) }, ids.first(), BestReason.FirstShot)
    private val copies = group(SimilarGroup.Kind.Duplicate, 1, 2, 3)
    private val series = group(SimilarGroup.Kind.Similar, 10, 11, 12)
    private val board = SimilarBoard(listOf(copies), listOf(series))
    private fun List<MediaItem>.ids() = map { it.id }

    @Test
    fun `the best one is never suggested for deletion`() {
        val all = board.toggledAll(SimilarTab.Duplicates).toggledAll(SimilarTab.Similar)
        assertFalse(1L in all.selection || 10L in all.selection)
    }

    @Test
    fun `a duplicate group never loses every copy`() {
        val everything = copies.photos.fold(board) { board, photo -> board.marking(photo, isOn = true) }
        assertEquals(listOf(2L, 3L), everything.deletable(listOf(copies)).ids())
    }

    @Test
    fun `similar groups wait for a look`() {
        assertEquals(listOf(copies), board.bulkGroups(SimilarTab.Duplicates))
        assertTrue(board.bulkGroups(SimilarTab.Similar).isEmpty())
        assertEquals(1, board.selectedSuggested(series).bulkGroups(SimilarTab.Similar).size)
    }

    @Test
    fun `another best one moves to the front and the rest get marked`() {
        val next = board.madeBest(series.photos[2], series)
        val group = next.similar.single()
        assertEquals(12L, group.bestId)
        assertEquals(listOf(12L, 10L, 11L), group.photos.ids())
        assertEquals(setOf(10L, 11L), next.marked(group).ids().toSet())
    }

    @Test
    fun `keeping all is a decision for good`() = assertTrue(board.keptAll(series).similar.isEmpty())

    @Test
    fun `a group with one photo left is done`() {
        assertTrue(board.without(setOf(2, 3), decided = listOf(copies)).duplicates.isEmpty())
        // The best one is gone, but two are still alike: another takes its place.
        val left = board.without(setOf(10)).similar.single()
        assertEquals(11L, left.bestId)
    }
}
