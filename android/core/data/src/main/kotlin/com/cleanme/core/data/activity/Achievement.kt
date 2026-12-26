package com.cleanme.core.data.activity

import com.cleanme.core.model.AppMode

/** What achievements count. */
enum class AchievementTrack { Space, Streak, Modes, FromShare, Albums, Sharing, Tournament, Vault }

/**
 * Everything there is to earn, track by track: each track counts one thing, and its achievements are
 * steps along it. [goal]: bytes for the space, a count for the rest.
 */
enum class Achievement(val track: AchievementTrack, val goal: Long) {
    // Freed space, from a feather to outer space: the more is gone, the higher it flies.
    Feather(AchievementTrack.Space, 100_000_000), Plane(AchievementTrack.Space, 500_000_000), Kite(AchievementTrack.Space, 1_000_000_000),
    Balloon(AchievementTrack.Space, 3_000_000_000), Mountain(AchievementTrack.Space, 5_000_000_000), Cloud(AchievementTrack.Space, 10_000_000_000),
    Rocket(AchievementTrack.Space, 25_000_000_000), Moon(AchievementTrack.Space, 50_000_000_000), Planet(AchievementTrack.Space, 100_000_000_000),
    Infinity(AchievementTrack.Space, 250_000_000_000),

    // Days in a row.
    Spark(AchievementTrack.Streak, 3), Week(AchievementTrack.Streak, 7), Campfire(AchievementTrack.Streak, 14), Sunrise(AchievementTrack.Streak, 30),
    Dumbbell(AchievementTrack.Streak, 60), Crown(AchievementTrack.Streak, 100),

    // Modes opened, and compressing from another app's share sheet.
    Magnifier(AchievementTrack.Modes, 3), Compass(AchievementTrack.Modes, 5), Mosaic(AchievementTrack.Modes, AppMode.entries.size.toLong()), Shortcut(AchievementTrack.FromShare, 1),

    Stack(AchievementTrack.Albums, 10), Frame(AchievementTrack.Albums, 50), Shelf(AchievementTrack.Albums, 200),
    Bubble(AchievementTrack.Sharing, 1), Circle(AchievementTrack.Sharing, 10), Megaphone(AchievementTrack.Sharing, 50),
    Duel(AchievementTrack.Tournament, 1), Medal(AchievementTrack.Tournament, 10), Trophy(AchievementTrack.Tournament, 30),
    Padlock(AchievementTrack.Vault, 10), Key(AchievementTrack.Vault, 50), Safe(AchievementTrack.Vault, 200);

    val id: String get() = name.lowercase()

    companion object {
        fun all(track: AchievementTrack): List<Achievement> = entries.filter { it.track == track }
        fun of(id: String): Achievement? = entries.firstOrNull { it.id == id }
    }
}

/** How the achievements are laid out: one card per thing people do. */
enum class AchievementSection(vararg tracks: AchievementTrack) {
    Space(AchievementTrack.Space), Streak(AchievementTrack.Streak), Explore(AchievementTrack.Modes, AchievementTrack.FromShare), Albums(AchievementTrack.Albums),
    Sharing(AchievementTrack.Sharing), Tournament(AchievementTrack.Tournament), Vault(AchievementTrack.Vault);

    val track: AchievementTrack = tracks.first()
    val achievements: List<Achievement> = tracks.flatMap(Achievement::all)

    companion object {
        /** A vault hidden from Home isn't given away by its achievements either. */
        fun shown(isVaultHidden: Boolean): List<AchievementSection> = entries.filter { it != Vault || !isVaultHidden }
    }
}

/** Where every achievement track stands. */
data class AchievementProgress(
    /** What has been reached, for good. */
    val values: Map<AchievementTrack, Long> = emptyMap(),
    /** Days in a row right now, shown on the way to the next streak achievement. */
    val currentStreak: Long = 0,
) {
    fun value(track: AchievementTrack): Long = values[track] ?: 0
    fun isUnlocked(achievement: Achievement): Boolean = value(achievement.track) >= achievement.goal

    /** How far toward the achievement, never past it. */
    fun reached(achievement: Achievement): Long =
        minOf(if (achievement.track == AchievementTrack.Streak && !isUnlocked(achievement)) currentStreak else value(achievement.track), achievement.goal)

    fun fraction(achievement: Achievement): Float = (reached(achievement).toDouble() / achievement.goal).coerceAtLeast(0.0).toFloat()

    /** The closest one still ahead; `null` once all of the track are earned. */
    fun next(track: AchievementTrack): Achievement? = Achievement.all(track).firstOrNull { !isUnlocked(it) }

    /** The one that takes the least more to earn. */
    fun nearest(among: List<Achievement>): Achievement? =
        AchievementTrack.entries.filter { track -> among.any { it.track == track } }.mapNotNull(::next).maxByOrNull(::fraction)
}
