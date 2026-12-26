package com.cleanme.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SwipeGestureMapTest {
    @Test
    fun `an action already on the board trades places`() {
        val map = SwipeGestureMap.Standard.assigning(SwipeAction.Keep, SwipeDirection.Left)
        assertEquals(SwipeAction.Keep, map.left)
        assertEquals(SwipeAction.Delete, map.right)
        assertTrue(map.isValid)
    }

    @Test
    fun `an action off the board pushes the old one off`() {
        val map = SwipeGestureMap.Standard.assigning(SwipeAction.Compress, SwipeDirection.Up)
        assertEquals(SwipeAction.Compress, map.up)
        assertNull(map.direction(SwipeAction.Share))
        assertTrue(map.isValid)
    }

    @Test
    fun `any order of changes keeps four different actions`() {
        var map = SwipeGestureMap.Standard
        for (action in SwipeAction.entries) for (direction in SwipeDirection.entries) {
            map = map.assigning(action, direction)
            assertEquals(action, map.action(direction))
            assertTrue(map.isValid)
        }
    }
}
