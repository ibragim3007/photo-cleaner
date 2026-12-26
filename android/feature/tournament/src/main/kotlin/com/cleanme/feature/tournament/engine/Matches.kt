package com.cleanme.feature.tournament.engine

import kotlinx.coroutines.flow.drop
import kotlinx.serialization.Serializable

/**
 * Similar shots, one against another: the winner stays and meets the next one until a single shot is
 * left. Only the shots and the answers are stored; everything else follows from them, so taking an
 * answer back is just dropping the last one.
 */
@Serializable
data class SeriesMatch(val shots: List<Long>, val answers: List<Answer> = emptyList()) {
    enum class Answer {
        First, Second,

        /** Both are worth keeping: the challenger is spared and the champion plays on. */
        Both
    }

    /** What the answers so far add up to. */
    data class Standing(
        /** The two shots to compare. Each keeps its place while it wins. */
        val pair: List<Long>,
        val waiting: List<Long>,
        val champion: Long? = null,
        /** Duels in a row the champion has won. */
        val wins: Int = 0,
        /** To be deleted, once the user says so. */
        val lost: List<Long> = emptyList(),
        val spared: List<Long> = emptyList(),
        /** The best one, when everybody has played. */
        val winner: Long? = null,
    )

    val total: Int get() = (shots.size - 1).coerceAtLeast(0)
    val played: Int get() = answers.size
    val canUndo: Boolean get() = answers.isNotEmpty()

    val standing: Standing by lazy(LazyThreadSafetyMode.NONE) {
        if (shots.size < 2) Standing(shots, emptyList(), winner = shots.firstOrNull())
        else answers.fold(Standing(shots.take(2), shots.drop(2))) { now, answer -> if (now.winner != null) now else after(now, answer) }
    }

    private fun after(now: Standing, answer: Answer): Standing {
        val stays = when (answer) {
            Answer.First -> 0
            Answer.Second -> 1
            Answer.Both -> now.champion?.let(now.pair::indexOf)?.coerceAtLeast(0) ?: 0
        }
        val staying = now.pair[stays]
        val leaving = now.pair[1 - stays]
        val next = if (answer == Answer.Both) now.copy(spared = now.spared + leaving, champion = staying) else {
            now.copy(lost = now.lost + leaving, wins = if (now.champion == staying) now.wins + 1 else 1, champion = staying)
        }
        val challenger = now.waiting.firstOrNull() ?: return next.copy(winner = staying)
        return next.copy(pair = if (stays == 0) listOf(staying, challenger) else listOf(challenger, staying), waiting = now.waiting.drop(1))
    }

    fun picking(id: Long): SeriesMatch {
        val index = standing.pair.indexOf(id)
        return if (standing.winner != null || index < 0) this else copy(answers = answers + if (index == 0) Answer.First else Answer.Second)
    }

    fun keepingBoth() = if (standing.winner != null) this else copy(answers = answers + Answer.Both)
    fun undone() = copy(answers = answers.dropLast(1))
}

/**
 * A knockout cup of 32, 64 or 128 shots: pairs play, winners go on to the next round. Stored like a
 * series: the draw and the answers.
 */
@Serializable
data class CupMatch(
    /** In the order they were drawn: neighbors play each other. A power of two. */
    val shots: List<Long>,
    /** `true` when the second shot of the pair won. */
    val answers: List<Boolean> = emptyList(),
) {
    data class Standing(
        val pair: List<Long>,
        /** Shots left at the start of the round: 32, 16, 8… 2 is the final. */
        val roundSize: Int,
        val playedInRound: Int = 0,
        /** The next duels, to load their photos ahead. */
        val upNext: List<Long> = emptyList(),
        val winner: Long? = null,
    ) {
        val duelsInRound: Int get() = roundSize / 2
    }

    val size: Int get() = shots.size
    val canUndo: Boolean get() = answers.isNotEmpty()

    val standing: Standing by lazy(LazyThreadSafetyMode.NONE) {
        var round = shots
        var left = answers
        while (round.size > 1) {
            val duels = round.size / 2
            val winners = left.take(duels).mapIndexed { duel, second -> round[duel * 2 + if (second) 1 else 0] }
            if (winners.size < duels) {
                val start = winners.size * 2
                // Past the end of the round, its first winners meet.
                val ahead = round.drop(start + 2).take(2).ifEmpty { winners.take(2) }
                return@lazy Standing(round.subList(start, start + 2), round.size, winners.size, ahead)
            }
            left = left.drop(duels)
            round = winners
        }
        Standing(round, 1, winner = round.firstOrNull())
    }

    fun picking(id: Long): CupMatch {
        val index = standing.pair.indexOf(id)
        return if (standing.winner != null || index < 0) this else copy(answers = answers + (index == 1))
    }

    fun undone() = copy(answers = answers.dropLast(1))

    companion object {
        val Sizes = listOf(32, 64, 128)
    }
}
