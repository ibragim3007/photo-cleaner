package com.cleanme.feature.settings.statistics

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.activity.Achievement
import com.cleanme.core.data.activity.AchievementProgress
import com.cleanme.core.data.activity.AchievementSection
import com.cleanme.core.data.activity.AchievementTrack
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.resources.R
import com.cleanme.core.ui.gift.ConfettiBurst
import com.cleanme.core.ui.gift.rememberSeconds
import com.cleanme.core.ui.media.bundledPicture
import com.cleanme.core.ui.scan.detail
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.drop

/** The badge itself: in color once earned, a gray imprint before that. */
@Composable
internal fun AchievementBadge(achievement: Achievement, isUnlocked: Boolean, size: Dp, modifier: Modifier = Modifier) {
    val shown by animateFloatAsState(if (isUnlocked) 1f else 0f, DS.Motion.entrance(), label = "badge")
    Image(
        painterResource(bundledPicture("achievement_${achievement.id}")), null, modifier.size(size), alpha = 0.35f + 0.65f * shown.coerceIn(0f, 1f),
        colorFilter = if (shown >= 1) null else ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(shown.coerceIn(0f, 1f)) }),
    )
}

/** Flat capsule progress toward an achievement. */
@Composable
internal fun AchievementBar(progress: () -> Float, modifier: Modifier = Modifier, fill: Color = DS.Palette.accent, track: Color = DS.Palette.surfaceMuted) {
    Box(modifier.fillMaxWidth().height(8.dp).drawBehind {
        val corner = CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = corner)
        val value = progress().coerceIn(0f, 1f)
        if (value > 0) drawRoundRect(fill, size = Size(maxOf(size.height, size.width * value), size.height), cornerRadius = corner)
    })
}

/** An achievement still ahead, with a bar and what's left. */
@Composable
internal fun AchievementGoal(
    achievement: Achievement,
    progress: AchievementProgress,
    modifier: Modifier = Modifier,
    /** What the bar shows while the figure is still counting up. */
    shown: () -> Float = { progress.fraction(achievement) },
    ink: Color = DS.Palette.textPrimary,
    fill: Color = DS.Palette.accent,
    track: Color = DS.Palette.stroke,
) {
    Row(modifier.fillMaxWidth(), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        AchievementBadge(achievement, isUnlocked = true, 52.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.xs)) {
            FlowRow(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                DSText(stringResource(achievement.words.title), DS.Type.callout, color = ink, maxLines = 1, weight = FontWeight.SemiBold)
                DSText(achievement.standing(progress, LocalResources.current), DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = ink, maxLines = 1)
            }
            AchievementBar(shown, fill = fill, track = track)
        }
    }
}

/** One thing people do and what it earns: the way to the next step first, then the badges. */
@Composable
internal fun AchievementSectionCard(section: AchievementSection, progress: AchievementProgress, /** In color; new ones wait for their celebration. */ revealed: Set<Achievement>, modifier: Modifier, onOpen: (Achievement) -> Unit) {
    val achievements = section.achievements
    val resources = LocalResources.current
    // The space has its bar in the blue card right above.
    val next = if (section == AchievementSection.Space) null else progress.next(section.track)
    Column(modifier.fillMaxWidth().dsSurface().padding(DS.Space.l), Arrangement.spacedBy(DS.Space.l)) {
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                DSText(stringResource(section.title), DS.Type.headline, Modifier.weight(1f).semantics { heading() })
                DSText(stringResource(R.string.of_2, achievements.count(revealed::contains), achievements.size), DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1)
            }
            if (next != null) {
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
                    AchievementBar({ progress.fraction(next) }, Modifier.weight(1f))
                    DSText(next.standing(progress, resources), DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = DS.Palette.textSecondary, maxLines = 1)
                }
            }
        }
        // A lone badge on the last line would look forgotten: it takes the whole line instead.
        val inRows = achievements.size - if (achievements.size % 3 == 1) 1 else 0
        for (row in achievements.take(inRows).chunked(3)) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                for (item in row) {
                    Column(
                        Modifier.weight(1f).dsPressable { onOpen(item) }, Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally,
                    ) {
                        AchievementBadge(item, item in revealed, 76.dp)
                        Words(item, item in revealed, TextAlign.Center)
                    }
                }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
        for (item in achievements.drop(inRows)) {
            Row(Modifier.fillMaxWidth().dsPressable { onOpen(item) }, Arrangement.spacedBy(DS.Space.m), Alignment.CenterVertically) {
                AchievementBadge(item, item in revealed, 76.dp)
                Words(item, item in revealed, TextAlign.Start)
            }
        }
    }
}

@Composable
private fun Words(achievement: Achievement, isUnlocked: Boolean, align: TextAlign) {
    val state = stringResource(if (isUnlocked) R.string.unlocked else R.string.locked)
    Column(
        Modifier.semantics(mergeDescendants = true) { stateDescription = state }, Arrangement.spacedBy(2.dp), if (align == TextAlign.Center) Alignment.CenterHorizontally else Alignment.Start,
    ) {
        DSText(stringResource(achievement.words.title), DS.Type.caption, color = if (isUnlocked) DS.Palette.textPrimary else DS.Palette.textSecondary, align = align, weight = FontWeight.SemiBold)
        DSText(achievement.goalText(LocalResources.current), DS.Type.caption, color = DS.Palette.textSecondary, align = align)
    }
}

/** One achievement up close: when it was earned, or how much is left. */
@Composable
internal fun AchievementSheet(achievement: Achievement, progress: AchievementProgress, earnedAt: Long?, onDismiss: () -> Unit) {
    val resources = LocalResources.current
    val format = dsFormat
    val isUnlocked = progress.isUnlocked(achievement)
    DSSheet(onDismiss) {
        Column(Modifier.fillMaxWidth().padding(horizontal = DS.Space.xl).padding(top = DS.Space.s, bottom = DS.Space.xl), Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally) {
            AchievementBadge(achievement, isUnlocked, 148.dp)
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xs), horizontalAlignment = Alignment.CenterHorizontally) {
                DSText(stringResource(achievement.words.title), DS.Type.title, align = TextAlign.Center)
                DSText(if (isUnlocked) stringResource(achievement.words.detail) else achievement.howTo(resources), DS.Type.body, color = DS.Palette.textSecondary, align = TextAlign.Center)
            }
            if (isUnlocked) {
                val goal = achievement.goalText(resources).let { if (achievement.track == AchievementTrack.Space) stringResource(R.string.freed, it) else it }
                val date = earnedAt?.let { format.date(Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()).toLocalDate()) }
                DSText(listOfNotNull(goal, date).joinToString(" · "), DS.Type.caption, color = DS.Palette.textSecondary)
            } else if (achievement.goal > 1) {
                Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xs), horizontalAlignment = Alignment.CenterHorizontally) {
                    AchievementBar({ progress.fraction(achievement) })
                    DSText(achievement.standing(progress, resources), DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = DS.Palette.textSecondary)
                }
            }
        }
    }
}

/** The reward: the new badge pops in under a burst of confetti. The button works from the start. */
@Composable
internal fun AchievementCelebration(achievement: Achievement, others: Int, onDismiss: () -> Unit) {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val seconds = rememberSeconds()
    val shown = remember { Animatable(0f) }
    var burstAt by remember { mutableStateOf<Float?>(null) }
    LaunchedEffect(Unit) {
        // The cover comes up first.
        delay(350)
        haptics.play(DSHaptics.Pattern.Save)
        if (!reduceMotion) burstAt = seconds.value
        shown.animateTo(1f, DS.Motion.springOf(0.5f, 0.6f))
    }
    DSCover(onDismiss) {
        Box(Modifier.dsScreen()) {
            Column(
                Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.xl).padding(bottom = DS.Space.m), horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Spacer(Modifier.weight(1f))
                AchievementBadge(achievement, isUnlocked = true, 208.dp, Modifier.graphicsLayer {
                    if (!reduceMotion) {
                        scaleX = 0.3f + 0.7f * shown.value
                        scaleY = scaleX
                        rotationZ = -25 * (1 - shown.value)
                    }
                    alpha = shown.value.coerceIn(0f, 1f)
                })
                Column(Modifier.padding(top = DS.Space.xxl), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
                    DSText(stringResource(R.string.new_achievement), DS.Type.headline, color = DS.Palette.accentInk)
                    DSText(stringResource(achievement.words.title), DS.Type.display, align = TextAlign.Center)
                    DSText(stringResource(achievement.words.detail), DS.Type.body, color = DS.Palette.textSecondary, align = TextAlign.Center)
                    if (others > 0) DSText(pluralStringResource(R.plurals.and_more_achievements, others, others), DS.Type.caption, Modifier.padding(top = DS.Space.xs), DS.Palette.textSecondary)
                }
                Spacer(Modifier.weight(2f))
                DSPrimaryButton(stringResource(R.string.awesome), onDismiss)
            }
            ConfettiBurst({ burstAt?.let { seconds.value - it } }, Modifier.fillMaxSize(), 90)
        }
    }
}
