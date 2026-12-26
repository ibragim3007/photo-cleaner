package com.cleanme.core.common

import java.time.Clock
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

/** The user's wall clock. One door to “now”, so tests can move it. */
class AppTime(private val clock: () -> Clock = Clock::systemDefaultZone) {
    fun now(): Instant = clock().instant()
    fun millis(): Long = clock().millis()
    fun zone(): ZoneId = clock().zone
    fun today(): LocalDate = LocalDate.now(clock())
    fun at(date: LocalDateTime): Instant = date.atZone(zone()).toInstant()
    fun startOf(date: LocalDate): Instant = date.atStartOfDay(zone()).toInstant()
    fun dateOf(instant: Instant): LocalDate = instant.atZone(zone()).toLocalDate()
}
