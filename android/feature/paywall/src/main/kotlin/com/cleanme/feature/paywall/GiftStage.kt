package com.cleanme.feature.paywall

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseIn
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.premium.PaywallSchedule
import com.cleanme.core.premium.PremiumPlan
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.gift.ConfettiBurst
import com.cleanme.core.ui.gift.GiftBox
import com.cleanme.core.ui.gift.rememberSeconds
import java.util.Locale
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val BOX = 210
private const val RESTING_OPENNESS = 0.42f
private val Shakes = listOf(-4f, 4f, -6f, 6f, -8f, 8f, -11f, 11f, -14f, 14f, -17f, 17f)

/** Taps rising with the shakes, a heavy thump at the burst, and soft landings as the offer arrives. */
private val Script: List<DSHaptics.Beat> = buildList {
    add(DSHaptics.Beat(0, 0.6f))
    var time = 300
    Shakes.indices.forEach { index ->
        add(DSHaptics.Beat(time, 0.3f + index * 0.055f))
        time += if (index < 6) 100 else 80
    }
    add(DSHaptics.Beat(time, 1f, 380))
    add(DSHaptics.Beat(time + 970, 0.7f))
    add(DSHaptics.Beat(time + 1310, 0.45f))
    add(DSHaptics.Beat(time + 1450, 0.6f))
}

/**
 * The gift month that follows a closed paywall, in two acts. Closed: one box with slowly turning rays
 * behind it and “Open the Gift”. Opening: the box shakes ever harder, bursts in confetti, a gold emblem
 * peeks out, the open box rises to the top and the offer lands under it.
 */
@Composable
internal fun GiftStage(state: PaywallUiState, gift: PremiumPlan, actions: PaywallActions, onOpen: () -> Unit, onRevealed: () -> Unit) {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val scope = rememberCoroutineScope()
    val time = rememberSeconds()
    val scale = remember { Animatable(0.6f) }
    val tilt = remember { Animatable(0f) }
    val openness = remember { Animatable(0f) }
    val glow = remember { Animatable(0f) }
    val emblem = remember { Animatable(0f) }
    /** 0: the box in the middle; 1: docked at the top, over the offer. */
    val dock = remember { Animatable(0f) }
    val landed = remember { List(3) { Animatable(0f) } }
    var isOpening by remember { mutableStateOf(false) }
    var burstAt by remember { mutableStateOf<Float?>(null) }

    LaunchedEffect(Unit) {
        scale.animateTo(1f, DS.Motion.springOf(0.6f, 0.58f))
        delay(1600)
        // Every few seconds the box hops, asking to be opened.
        while (!isOpening && !reduceMotion) {
            for (angle in floatArrayOf(-7f, 7f, -5f, 5f, 0f)) if (!isOpening) tilt.animateTo(angle, tween(82))
            delay(2600)
        }
    }

    fun open() {
        if (isOpening) return
        isOpening = true
        onOpen()
        scope.launch {
            if (reduceMotion) {
                openness.snapTo(RESTING_OPENNESS)
                emblem.snapTo(1f)
                dock.snapTo(1f)
                landed.forEach { it.snapTo(1f) }
                return@launch onRevealed()
            }
            haptics.play(Script)
            launch { glow.animateTo(1f, tween(1450, easing = EaseIn)) }
            scale.animateTo(0.9f, tween(280))
            Shakes.forEachIndexed { index, angle ->
                launch { scale.animateTo(0.94f + index * 0.018f, tween(75)) }
                tilt.animateTo(angle, tween(if (index < 6) 95 else 76))
            }
            burstAt = time.value
            launch { tilt.animateTo(0f, DS.Motion.springOf(0.3f, 0.55f)) }
            launch { openness.animateTo(RESTING_OPENNESS, DS.Motion.springOf(0.5f, 0.5f)) }
            launch { emblem.animateTo(1f, DS.Motion.springOf(0.5f, 0.6f)) }
            launch { glow.animateTo(0f, tween(1400)) }
            delay(850)
            launch { scale.animateTo(1f, DS.Motion.standard()) }
            launch { dock.animateTo(1f, DS.Motion.springOf(0.75f, 0.84f)) }
            onRevealed()
            landed.forEachIndexed { index, part ->
                delay(if (index == 0) 300 else 160)
                launch { part.animateTo(1f, DS.Motion.springOf(0.55f, 0.82f)) }
            }
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val docked = top + 118.dp
        val middle = maxHeight / 2 - 14.dp
        if (dock.value > 0.01f) {
            Column(Modifier.fillMaxSize().statusBarsPadding()) {
                Column(
                    Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen).padding(top = 200.dp, bottom = DS.Space.l), horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Column(Modifier.landing(landed[0]), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
                        DSFittingText(stringResource(R.string.congratulations), DS.Type.display, align = TextAlign.Center)
                        DSText(unlockLine(state, gift), DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
                    }
                    OfferCard(state, gift, Modifier.padding(top = DS.Space.xl).landing(landed[1]))
                }
                Column(Modifier.landing(landed[2]).navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xs), Arrangement.spacedBy(DS.Space.xs)) {
                    NoteText(state.note)
                    PurchaseButton(if (gift.intro == null) stringResource(R.string.claim_for, gift.priceText) else stringResource(R.string.start_for_free), gift, state, actions)
                    if (gift.intro != null) PlanTerms(gift)
                    LegalLinks(actions, showsRestore = false)
                }
            }
        }
        // The box and its light, around the box's middle.
        Box(
            Modifier.align(Alignment.TopCenter).requiredSize(400.dp).graphicsLayer {
                translationY = (middle + (docked - middle) * dock.value - 200.dp).toPx()
                val size = 1 - 0.36f * dock.value
                scaleX = size
                scaleY = size
            },
            Alignment.Center,
        ) {
            Rays(time) { glow.value }
            Box(
                Modifier.size(BOX.dp).graphicsLayer {
                    scaleX = scale.value
                    scaleY = scale.value
                    rotationZ = tilt.value
                    translationY = if (isOpening || reduceMotion) 0f else sin(time.value * 1.9f) * 7.dp.toPx()
                    transformOrigin = TransformOrigin(0.5f, 1f)
                }.clickable(null, null, !isOpening) { open() },
                Alignment.Center,
            ) {
                GiftBox(BOX.dp, paper = Swatch.Ocean) { openness.value }
                Box(
                    Modifier.graphicsLayer {
                        val out = emblem.value
                        translationY = (BOX * (0.19f - 0.41f * out)).dp.toPx()
                        scaleX = 0.45f + 0.55f * out
                        scaleY = scaleX
                        rotationZ = -8 * out
                        alpha = out.coerceIn(0f, 1f)
                    }.background(DS.Palette.background, DS.Shape.of(33.dp)).padding(5.dp).size(96.dp).dsTile(Swatch.Gold),
                    Alignment.Center,
                ) { DSIcon(DSGlyph.Gem, size = 50.dp, color = Swatch.Gold.onFill) }
                // The box's front again, over the emblem's lower edge.
                if (emblem.value > 0) Box(Modifier.drawWithContent { clipRect(top = size.height * 0.46f) { this@drawWithContent.drawContent() } }) { GiftBox(BOX.dp, paper = Swatch.Ocean) { openness.value } }
            }
        }
        ConfettiBurst({ burstAt?.let { time.value - it } }, Modifier.fillMaxSize(), 80)
        AnimatedVisibility(!isOpening, enter = fadeIn(), exit = fadeOut()) {
            Column(
                Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xxxl, bottom = DS.Space.s),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                DSText(stringResource(R.string.a_gift_for_you), DS.Type.display, align = TextAlign.Center)
                DSText(stringResource(R.string.open_it_while_its_here), DS.Type.callout, Modifier.padding(top = DS.Space.xs), DS.Palette.textSecondary, TextAlign.Center)
                Spacer(Modifier.weight(1f))
                DSPrimaryButton(stringResource(R.string.open_the_gift_2), ::open, swatch = Swatch.Gold, icon = DSGlyph.Gift)
            }
        }
    }
}

/** Comes up into place. */
private fun Modifier.landing(shown: Animatable<Float, *>) = graphicsLayer {
    alpha = shown.value.coerceIn(0f, 1f)
    translationY = 20.dp.toPx() * (1 - shown.value)
}

/** Rays turning slowly behind the box and two flat discs. Brighter and faster while it opens. */
@Composable
private fun Rays(time: State<Float>, glow: () -> Float) {
    val soft = Swatch.Gold.soft
    val reduceMotion = LocalReduceMotion.current
    Box(Modifier.requiredSize(560.dp).drawBehind {
        val center = Offset(size.width / 2, size.height / 2)
        val bright = glow()
        val radius = size.width / 2 * (0.86f + bright * 0.14f)
        val fan = Brush.radialGradient(0.15f to soft, 0.55f to soft.copy(alpha = soft.alpha * 0.5f), 1f to Color.Transparent, center = center, radius = radius)
        rotate(if (reduceMotion) 0f else time.value * 7 + bright * 160, center) {
            repeat(14) { index ->
                drawArc(fan, index * 360f / 14 - 5.4f, 10.8f, true, center - Offset(radius, radius), Size(radius * 2, radius * 2), alpha = 0.75f + bright * 0.25f)
            }
        }
        drawCircle(soft, 150.dp.toPx() * (1 + bright * 0.18f), center)
        drawCircle(soft, 100.dp.toPx() * (1 + bright * 0.3f), center)
    })
}

@Composable
private fun unlockLine(state: PaywallUiState, gift: PremiumPlan): String {
    val saving = saving(state, gift)
    val opened = if (saving >= 0.01) stringResource(R.string.you_unlocked_off_a_month_of, "${(saving * 100).roundToInt()}%") else stringResource(R.string.you_unlocked_a_month_of_premium)
    val promise = if (state.hasFindings) stringResource(R.string.free_up_and_clean_without_limits, dsFormat.bytes(state.reclaimable)) else stringResource(R.string.every_feature_no_limits)
    return "$opened $promise"
}

/** The paywall's shorter plan, to measure the month against. */
private fun reference(state: PaywallUiState, gift: PremiumPlan) = state.offer?.paywallPlans?.firstOrNull { it.period < gift.period }
private fun saving(state: PaywallUiState, gift: PremiumPlan) = reference(state, gift)?.let(gift::saving) ?: 0.0

/** The saving on the corner, the time left, the price: three things, top to bottom. */
@Composable
private fun OfferCard(state: PaywallUiState, gift: PremiumPlan, modifier: Modifier) {
    val locale = dsFormat.locale
    val saving = saving(state, gift)
    // What the same month would cost on the shorter plan, when it's dearer.
    val regular = reference(state, gift)?.takeIf { saving >= 0.01 }?.let { gift.format(it.weeklyMicros * gift.period.days / 7, locale) }
    val hill = DS.Palette.accentSoft
    Box(modifier.fillMaxWidth().dsSurface(DS.Radius.xl).clip(DS.Shape.xl)) {
        Column(
            Modifier.fillMaxWidth().drawBehind { drawOval(hill, Offset(-size.width * 0.4f, size.height * 0.5f), Size(size.width * 1.8f, size.height)) }.padding(horizontal = DS.Space.m, vertical = DS.Space.l),
            Arrangement.spacedBy(DS.Space.m), Alignment.CenterHorizontally,
        ) {
            DSText(stringResource(R.string.special_offer), DS.Type.cardTitle)
            CountdownTiles(state.giftDeadline)
            Column(
                Modifier.padding(top = DS.Space.xxs).background(DS.Palette.textPrimary, DS.Shape.l).padding(horizontal = DS.Space.xl, vertical = DS.Space.s), Arrangement.spacedBy(DS.Space.xxs),
                Alignment.CenterHorizontally,
            ) {
                val ink = DS.Palette.background
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Bottom) {
                    DSText(gift.priceText, DS.Type.rounded(32, FontWeight.ExtraBold, digits = true), color = ink, maxLines = 1)
                    DSText(gift.period.billingSuffix(LocalResources.current), DS.Type.rounded(16), Modifier.padding(bottom = 5.dp), ink, maxLines = 1)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    val quiet = ink.copy(alpha = 0.72f)
                    val style = DS.Type.rounded(14, FontWeight.SemiBold, digits = true)
                    if (regular != null) {
                        DSText(regular, style.copy(textDecoration = TextDecoration.LineThrough), color = quiet, maxLines = 1)
                        DSText("·", style, color = quiet)
                    }
                    DSText(stringResource(R.string.per_week, gift.weeklyPriceText(locale)), style, color = quiet, maxLines = 1)
                }
            }
        }
        if (saving >= 0.01) {
            val ribbon = Swatch.Sunset.fill
            Box(Modifier.size(84.dp).drawBehind { drawPath(Path().apply { lineTo(size.width, 0f); lineTo(0f, size.height); close() }, ribbon) }, Alignment.Center) {
                DSText(DSFormat.reduction(saving), DS.Type.rounded(17, FontWeight.ExtraBold, digits = true), Modifier.offset((-14).dp, (-14).dp).graphicsLayer { rotationZ = -45f }, Color.White, maxLines = 1)
            }
        }
    }
}

/** “59:59” in two big tiles, split like a flip clock. Red in the last minute. */
@Composable
private fun CountdownTiles(deadline: Long?) {
    val now by produceState(System.currentTimeMillis(), deadline) {
        while (true) {
            value = System.currentTimeMillis()
            delay(1000 - System.currentTimeMillis() % 1000)
        }
    }
    val left = ((deadline?.minus(now) ?: PaywallSchedule.GiftLifetime.inWholeMilliseconds) / 1000).coerceAtLeast(0).toInt()
    val isUrgent = left < 60
    val seam = DS.Palette.surface
    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
        listOf(left / 60 to R.string.min_4, left % 60 to R.string.sec).forEachIndexed { index, (value, label) ->
            if (index > 0) Box(Modifier.height(72.dp), Alignment.Center) { DSText(":", DS.Type.rounded(34, FontWeight.ExtraBold), color = DS.Palette.textTertiary) }
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
                Box(
                    Modifier.size(84.dp, 72.dp).background(DS.Palette.surfaceMuted, DS.Shape.m).border(if (isUrgent) 2.dp else 1.dp, if (isUrgent) Swatch.Delete.fill else DS.Palette.hairline, DS.Shape.m)
                        .drawWithContent { drawContent(); drawRect(seam, Offset(0f, size.height / 2 - 1.dp.toPx()), Size(size.width, 2.dp.toPx())) },
                    Alignment.Center,
                ) { DSText("%02d".format(Locale.ROOT, value), DS.Type.rounded(42, FontWeight.ExtraBold, digits = true), color = if (isUrgent) Swatch.Delete.ink else DS.Palette.textPrimary, maxLines = 1) }
                DSText(stringResource(label), DS.Type.caption, color = DS.Palette.textSecondary)
            }
        }
    }
}
