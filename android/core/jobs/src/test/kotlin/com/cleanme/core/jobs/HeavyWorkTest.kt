package com.cleanme.core.jobs

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class HeavyWorkTest {
    private val heavy = HeavyWork()
    private val log = mutableListOf<String>()
    private suspend fun run(name: String, kind: HeavyWork.Kind = HeavyWork.Kind.Job, takes: Long = 100) = heavy.perform(kind, name, name) {
        log += "$name starts"
        delay(takes)
        log += "$name ends"
    }

    @Test
    fun `one job at a time, in order`() = runTest {
        launch { run("a") }
        launch { run("b") }
        runCurrent()
        assertEquals("a", heavy.waitingBehind("b"))
        advanceUntilIdle()
        assertEquals(listOf("a starts", "a ends", "b starts", "b ends"), log)
        assertNull(heavy.waitingBehind("b"))
    }

    @Test
    fun `a refresh steps aside for a job and starts over`() = runTest {
        launch { run("refresh", HeavyWork.Kind.Refresh) }
        advanceTimeBy(50)
        launch { run("job") }
        advanceUntilIdle()
        assertEquals(listOf("refresh starts", "job starts", "job ends", "refresh starts", "refresh ends"), log)
    }

    @Test
    fun `a cancelled job lets the next one in`() = runTest {
        val first = launch { run("a") }
        val second = launch { run("b") }
        launch { run("c") }
        runCurrent()
        second.cancel()
        first.cancel()
        advanceUntilIdle()
        assertEquals(listOf("a starts", "c starts", "c ends"), log)
    }
}
