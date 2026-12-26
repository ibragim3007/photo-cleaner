package com.cleanme.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class SwipeDirection(val id: String) {
    @SerialName("left") Left("left"),
    @SerialName("right") Right("right"),
    @SerialName("up") Up("up"),
    @SerialName("down") Down("down"),
}

/**
 * What collecting today's gift gives: the day's portion and, the very first time, the welcome
 * bonus on top.
 */
data class SwipeGift(
    /** The base portion every day. */
    val base: Int,
    /** What the streak adds today (0 on day 1). */
    val streakBonus: Int,
    /** The one-time welcome bonus; 0 after the first gift. */
    val welcomeBonus: Int,
    /** Today's day of the streak, from 1. */
    val streakDay: Int,
    /** Bonus swipes already in the reserve: not part of the gift, but there to spend today. */
    val savedBonus: Int = 0,
) {
    /** Today's portion, burns at midnight. */
    val daily: Int get() = base + streakBonus

    /** Everything the gift adds. */
    val total: Int get() = daily + welcomeBonus
    val isWelcome: Boolean get() = welcomeBonus > 0

    /** Every bonus swipe there is, just given or saved from before. */
    val bonus: Int get() = welcomeBonus + savedBonus

    /** What the swipe screen counts from once the gift is open. */
    val available: Int get() = daily + bonus
}
