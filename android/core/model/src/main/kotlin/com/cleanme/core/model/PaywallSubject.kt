package com.cleanme.core.model

import kotlinx.serialization.Serializable

/**
 * What the user was about to do when the paywall came up: the very photos they picked, how many there
 * are and what they'd give back. The paywall over a locked action leads with it.
 */
@Serializable
data class PaywallSubject(
    /** The first few, to show. */
    val ids: List<Long>,
    val count: Int,
    /** What the action would free, when it frees something. */
    val bytes: Long = 0,
    val isVideo: Boolean = false,
    /** Only the motion goes. */
    val removesMotion: Boolean = false,
    /** The locked period's name: “November 2026”. */
    val period: String? = null,
) {
    /** Too little to boast about: the headline goes without the figure. */
    val isWorthNaming: Boolean get() = bytes >= 1_000_000

    companion object {
        /** As many as the fan holds. */
        const val SHOWN = 5

        fun of(items: List<MediaItem>, bytes: Long = items.sumOf { it.bytes }, removesMotion: Boolean = false) =
            PaywallSubject(items.take(SHOWN).map { it.id }, items.size, bytes, items.firstOrNull()?.isVideo == true, removesMotion)
    }
}
