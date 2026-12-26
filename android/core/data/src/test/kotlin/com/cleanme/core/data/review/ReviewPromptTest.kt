package com.cleanme.core.data.review

import com.cleanme.core.common.AppTime
import com.cleanme.core.common.BuildInfo
import com.cleanme.core.common.InMemoryStore
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.data.settings.OnboardingStore
import java.time.Clock
import java.time.Duration
import java.time.Instant
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReviewPromptTest {
    private var now = Instant.parse("2026-03-01T12:00:00Z")
    private val time = AppTime { Clock.fixed(now, ZoneOffset.UTC) }
    private val store = InMemoryStore()
    private val progress = CleanupProgress(store, OnboardingStore(store).apply { complete() }, ActivityLog(store, time), time)
    private fun launch(version: String = "1.0") = ReviewPrompt(store, progress, BuildInfo(false, false, version, 1, "", "", ""), time, LaunchFlags())
    private fun clean(times: Int = 1) = repeat(times) { progress.record(50_000_000, 5, CleanupProgress.Source.Deletion) }
    private fun pass(days: Long) {
        now += Duration.ofDays(days)
    }

    @Test
    fun `asks right after a cleanup, once the app has proved useful`() {
        val prompt = launch()
        clean(3)
        // On the very first day it's too early.
        assertFalse(prompt.claim())
        pass(2)
        assertTrue(prompt.claim())
        assertFalse(prompt.claim())
        // No cleanup in this run yet.
        assertFalse(launch().claim())
    }

    @Test
    fun `an answer is respected`() {
        clean(3)
        pass(2)
        launch().let { clean(); assertTrue(it.claim()); it.record(ReviewPrompt.Answer.Yes) }
        pass(61)
        launch().let { clean(); assertFalse(it.claim()) }
        pass(60)
        // The same version again isn't worth a question.
        launch().let { clean(); assertFalse(it.claim()) }
        launch("1.1").let { clean(); assertTrue(it.claim()) }
    }

    @Test
    fun `counts cleanups by month and by source`() {
        clean(2)
        pass(40)
        progress.record(500, 1, CleanupProgress.Source.Compression)
        progress.record(0, 9, CleanupProgress.Source.Deletion)
        val stats = progress.stats.value
        assertEquals(listOf(500L, 100_000_000L), stats.months.map { it.bytes })
        assertEquals(Triple(3, 10, 500L), Triple(stats.cleanups, stats.deletedFiles, stats.compressionSaved))
    }
}
