package com.cleanme.core.ui.gift

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.swipe.SwipeLimits
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.SwipeGift
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Opening today's gift, full screen: the box flies in, shakes, pops open over a disc that grows
 * behind it, and the swipes count up in step with the haptics.
 *
 * The gift is already collected when this shows: the animation is the celebration, not the
 * transaction.
 */
@Composable
fun SwipeGiftReveal(gift: SwipeGift, limits: SwipeLimits, onStart: () -> Unit, onClose: () -> Unit) {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val scope = rememberCoroutineScope()
    val box = remember { Animatable(0.3f) }
    val tilt = remember { Animatable(0f) }
    val openness = remember { Animatable(0f) }
    val disc = remember { Animatable(0f) }
    val number = remember { Animatable(0f) }
    val pop = remember { Animatable(1f) }
    var shown by remember { mutableIntStateOf(0) }
    var showsDetails by remember { mutableStateOf(false) }
    var showsLadder by remember { mutableStateOf(false) }
    val details by animateFloatAsState(if (showsDetails) 1f else 0f, DS.Motion.springOf(0.5f, 0.85f), label = "details")
    val swatch = Swatch.Sunset

    LaunchedEffect(Unit) {
        if (reduceMotion) {
            shown = gift.available
            disc.snapTo(1f)
            number.snapTo(1f)
            showsDetails = true
            haptics.play(DSHaptics.Pattern.Save)
            return@LaunchedEffect
        }
        haptics.play(script())
        launch { box.animateTo(1f, DS.Motion.springOf(0.5f, 0.62f)) }
        delay(550)
        // Anticipation: ever harder shakes, the box swelling a little.
        SHAKES.forEachIndexed { index, angle ->
            launch { box.animateTo(1 + index * 0.018f, tween(70)) }
            tilt.animateTo(angle, tween(75))
        }
        launch { openness.animateTo(1f, DS.Motion.springOf(0.55f, 0.7f)) }
        launch { disc.animateTo(1f, DS.Motion.springOf(0.6f, 0.72f)) }
        delay(220)
        launch { box.animateTo(0f, tween(220)) }
        launch { number.animateTo(1f, DS.Motion.springOf(0.45f, 0.7f)) }
        val steps = 36
        for (step in 1..steps) {
            shown = (gift.available * (1 - (1 - step / steps.toFloat()).pow(3))).roundToInt()
            delay(1000L / steps)
        }
        pop.animateTo(1.08f, DS.Motion.springOf(0.25f, 0.45f))
        scope.launch { pop.animateTo(1f, DS.Motion.springOf(0.35f, 0.7f)) }
        showsDetails = true
    }
    DisposableEffect(Unit) { onDispose { haptics.stop() } }

    Box(Modifier.fillMaxSize().background(DS.Palette.background)) {
        Column(
            Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.xl).padding(bottom = DS.Space.l),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.weight(1f))
            // The ladder needs the room on small screens: the disc makes way for it.
            val stage by animateDpAsState(if (showsLadder) 169.dp else 260.dp, DS.Motion.standard(), label = "stage")
            val soft = swatch.soft
            Box(Modifier.height(stage).fillMaxWidth(), Alignment.Center) {
                Canvas(Modifier.size(stage).graphicsLayer { scaleX = 0.3f + 0.7f * disc.value; scaleY = scaleX; alpha = disc.value.coerceIn(0f, 1f) }) {
                    drawCircle(soft)
                }
                if (box.value > 0.01f && number.value < 0.99f) {
                    GiftBox(
                        190.dp,
                        Modifier.graphicsLayer {
                            scaleX = box.value
                            scaleY = box.value
                            rotationZ = tilt.value
                            transformOrigin = TransformOrigin(0.5f, 1f)
                        },
                    ) { openness.value }
                }
                val swipes = pluralStringResource(R.plurals.swipes, gift.available, gift.available)
                Column(
                    Modifier.graphicsLayer {
                        val scale = (0.4f + 0.6f * number.value) * pop.value * (stage / 260.dp)
                        scaleX = scale
                        scaleY = scale
                        alpha = number.value.coerceIn(0f, 1f)
                    }.clearAndSetSemantics { contentDescription = swipes },
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    DSText("$shown", DS.Type.rounded(96, FontWeight.Black, digits = true), color = swatch.ink, maxLines = 1)
                    DSText(DSFormat.unitWord(swipes), DS.Type.rounded(22, FontWeight.ExtraBold))
                }
            }
            Column(
                Modifier.padding(top = DS.Space.l).graphicsLayer { alpha = details; translationY = (1 - details) * 16.dp.toPx() },
                Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally,
            ) {
                DSText(headline(gift), DS.Type.rounded(26, FontWeight.ExtraBold), align = TextAlign.Center)
                DSText(message(gift, limits), DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(DS.Space.xs, Alignment.CenterHorizontally),
                    verticalArrangement = Arrangement.spacedBy(DS.Space.xs),
                ) {
                    Chip(DSGlyph.Cards, stringResource(R.string.per_day, gift.base))
                    if (gift.streakBonus > 0) Chip(DSGlyph.FlameFill, stringResource(R.string.for_your_streak, gift.streakBonus))
                    if (gift.bonus > 0) Chip(DSGlyph.Gift, stringResource(R.string.bonus, gift.bonus))
                }
            }
            Spacer(Modifier.weight(1f))
            AnimatedVisibility(showsLadder, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
                Column(
                    Modifier.padding(bottom = DS.Space.l).fillMaxWidth().dsSurface(DS.Radius.l).padding(DS.Space.m),
                    Arrangement.spacedBy(DS.Space.m),
                ) {
                    SwipeStreakLadder(gift.streakDay, limits)
                    DSText(
                        stringResource(R.string.one_swipe_a_day_keeps_your, limits.freeDaily),
                        DS.Type.caption, Modifier.fillMaxWidth(), DS.Palette.textSecondary, TextAlign.Center,
                    )
                    if (gift.bonus > 0) {
                        DSText(
                            stringResource(R.string.bonus_swipes_never_expire_theyre_used),
                            DS.Type.caption, Modifier.fillMaxWidth(), DS.Palette.textSecondary, TextAlign.Center,
                        )
                    }
                }
            }
            Column(Modifier.graphicsLayer { alpha = details; translationY = (1 - details) * 24.dp.toPx() }) {
                DSPrimaryButton(stringResource(R.string.start_swiping), {
                    haptics.play(DSHaptics.Pattern.Deal)
                    onStart()
                }, swatch = swatch, icon = DSGlyph.Cards, enabled = showsDetails || details > 0)
                DSPlainButton(
                    stringResource(if (showsLadder) R.string.got_it else R.string.how_to_get_more), {
                        haptics.play(DSHaptics.Pattern.Tap)
                        showsLadder = !showsLadder
                    },
                    ink = DS.Palette.textSecondary, enabled = showsDetails || details > 0,
                )
            }
        }
        if (showsDetails) {
            DSIconButton(
                DSGlyph.Cross, stringResource(R.string.close), onClose,
                Modifier.align(Alignment.TopEnd).statusBarsPadding().padding(DS.Space.xs),
                size = 36.dp, ground = DS.Palette.surfaceMuted, ink = DS.Palette.textSecondary,
            )
        }
    }
}

private val SHAKES = listOf(-8f, 8f, -12f, 12f, -16f, 16f, 0f)

/** Shakes rising, a thump at the burst, ticks thinning out as the number climbs, a double tap. */
private fun script(): List<DSHaptics.Beat> = buildList {
    add(DSHaptics.Beat(50, 0.5f))
    SHAKES.indices.forEach { add(DSHaptics.Beat(550 + it * 75, 0.3f + it * 0.07f)) }
    val burst = 550 + SHAKES.size * 75
    add(DSHaptics.Beat(burst, 1f, 60))
    val count = 14
    for (i in 0 until count) add(DSHaptics.Beat(burst + 220 + ((1 - (1 - i / count.toFloat()).pow(1 / 3f)) * 1000).toInt(), 0.35f, 8))
    add(DSHaptics.Beat(burst + 1240, 0.9f, 20))
    add(DSHaptics.Beat(burst + 1340, 0.6f))
}

@Composable
private fun Chip(glyph: DSGlyph, text: String) {
    Row(
        Modifier.background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape).padding(horizontal = DS.Space.s, vertical = 7.dp),
        Arrangement.spacedBy(5.dp), Alignment.CenterVertically,
    ) {
        DSIcon(glyph, size = 14.dp, weight = 0.12f, color = Swatch.Sunset.ink)
        DSText(text, DS.Type.rounded(13, digits = true), maxLines = 1)
    }
}

@Composable
private fun headline(gift: SwipeGift): String = when {
    gift.isWelcome -> pluralStringResource(R.plurals.youve_got_free_swipes, gift.available, gift.available)
    gift.streakDay >= 2 -> pluralStringResource(R.plurals.day_streak_2, gift.streakDay, gift.streakDay)
    else -> stringResource(R.string.todays_swipes)
}

@Composable
private fun message(gift: SwipeGift, limits: SwipeLimits): String {
    val top = limits.maxDailyPortion
    val tomorrow = limits.dailyPortion(gift.streakDay + 1)
    return when {
        gift.isWelcome ->
            stringResource(R.string.for_today_plus_as_a_welcome, gift.daily, gift.welcomeBonus, top)
        gift.streakDay >= 7 -> stringResource(R.string.thats_the_max_a_day_come, top)
        tomorrow > gift.daily -> stringResource(R.string.swipe_at_least_one_photo_and, tomorrow, top)
        else -> stringResource(R.string.keep_your_streak_going_from_day, top)
    }
}

/** Seven days of a streak as a path of coins: how many swipes each day brings, today the biggest. */
@Composable
fun SwipeStreakLadder(today: Int, limits: SwipeLimits, modifier: Modifier = Modifier) {
    val current = today.coerceIn(1, 7)
    val gold = Swatch.Gold.fill
    val muted = DS.Palette.surfaceMuted
    val description = stringResource(R.string.streak_today_is_day, today)
    Column(modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = description }, Arrangement.spacedBy(DS.Space.s)) {
        Box(Modifier.fillMaxWidth().height(58.dp), Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val step = size.width / 7
                val h = 4.dp.toPx()
                val y = (size.height - h) / 2
                drawRect(muted, androidx.compose.ui.geometry.Offset(step / 2, y), androidx.compose.ui.geometry.Size(step * 6, h))
                drawRect(gold, androidx.compose.ui.geometry.Offset(step / 2, y), androidx.compose.ui.geometry.Size(max(0f, step * (current - 1)), h))
            }
            Row {
                for (day in 1..7) Box(Modifier.weight(1f), Alignment.Center) {
                    val isToday = day == current
                    Box(Modifier.size(if (isToday) 46.dp else 34.dp).background(if (day <= current) gold else muted, CircleShape), Alignment.Center) {
                        if (day < current) {
                            DSIcon(DSGlyph.FlameFill, size = 16.dp, color = Swatch.Gold.onFill)
                        } else {
                            DSFittingText(
                                "${limits.dailyPortion(day)}", DS.Type.rounded(if (isToday) 15 else 11, FontWeight.ExtraBold, digits = true),
                                Modifier.padding(horizontal = 3.dp), if (isToday) Swatch.Gold.onFill else DS.Palette.textSecondary,
                            )
                        }
                    }
                }
            }
        }
        Row {
            for (day in 1..7) {
                DSText(
                    if (day == 7) "7+" else "$day", DS.Type.rounded(11, if (day == current) FontWeight.ExtraBold else FontWeight.SemiBold),
                    Modifier.weight(1f), if (day == current) DS.Palette.textPrimary else DS.Palette.textSecondary, TextAlign.Center,
                )
            }
        }
    }
}

/** “🔥 3 days in a row”. */
@Composable
fun SwipeStreakChip(days: Int, modifier: Modifier = Modifier, isCompact: Boolean = false) {
    Row(
        modifier.background(Swatch.Gold.soft, CircleShape).padding(horizontal = DS.Space.s, vertical = 6.dp),
        Arrangement.spacedBy(4.dp), Alignment.CenterVertically,
    ) {
        DSIcon(DSGlyph.FlameFill, size = 14.dp, color = Swatch.Gold.ink)
        DSText(
            if (isCompact) "$days" else pluralStringResource(R.plurals.day_streak_2, days, days).trimEnd('!'),
            DS.Type.rounded(14, digits = true), color = Swatch.Gold.ink, maxLines = 1,
        )
    }
}
