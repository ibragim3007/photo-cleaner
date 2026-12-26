package com.cleanme.feature.swipe

import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.model.photo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SwipeSessionTest {
    private val photos = (1L..5).map { photo(it) }
    private val fresh = SwipeSession(photos)
    private fun SwipeSession.swiping(vararg directions: SwipeDirection) = directions.fold(this) { session, direction -> session.swiped(session.items[session.index], direction) }

    @Test
    fun `marks and moves on`() {
        val session = fresh.swiping(SwipeDirection.Left, SwipeDirection.Right, SwipeDirection.Down)
        assertEquals(listOf(1L), session.deleteQueue.map { it.id })
        assertEquals(listOf(3L), session.compressQueue.map { it.id })
        assertEquals(listOf(4L, 5L), session.visible(4).map { it.id })
    }

    @Test
    fun `undo takes back everything the swipe did`() {
        val session = fresh.swiping(SwipeDirection.Left, SwipeDirection.Left)
        val (before, step) = session.undone()!!
        assertEquals(2L, step.id)
        assertEquals(listOf(1L), before.deleteQueue.map { it.id })
        assertEquals(1, before.index)
        assertNull(fresh.undone())
    }

    @Test
    fun `deleted cards leave without moving the pile`() {
        val session = fresh.swiping(SwipeDirection.Left, SwipeDirection.Right, SwipeDirection.Left).without(setOf(1, 3))
        assertEquals(4L, session.visible(1).single().id)
        assertTrue(session.deleteQueue.isEmpty())
        assertEquals(listOf(2L), session.history.map { it.id })
    }

    @Test
    fun `a saved pass comes back without what's gone`() {
        val saved = fresh.swiping(SwipeDirection.Left, SwipeDirection.Right, SwipeDirection.Left).progress
        val left = photos.filter { it.id != 3L }.associateBy { it.id }
        val session = SwipeSession.restore(saved, left::get, keepsHistory = true) { handled -> left.values.filter { it.id !in handled } }
        assertEquals(listOf(1L), session.deleteQueue.map { it.id })
        assertEquals(4L, session.visible(1).single().id)
        // Undo still brings the last swiped card back.
        assertEquals(2L, session.undone()!!.first.visible(1).single().id)
    }

    @Test
    fun `the try-out ends after its cards`() {
        assertTrue(SwipeTour(limit = 2, used = 2).isOver)
        assertEquals(1, SwipeTour(limit = 2, used = 1).remaining)
    }
}
