package com.cleanme.feature.onboarding.library

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.library.LibraryEstimate
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.feature.onboarding.PageFooter
import com.cleanme.feature.onboarding.intro.smoothstep
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.sin

/** Beats of the reveal, in seconds from its start. */
private object Script {
    const val COUNT_START = 0.45f
    const val COUNT = 2.1f
    const val LANDING = COUNT_START + COUNT
    const val PHOTOS = LANDING + 0.3f
    const val PHOTOS_COUNT = 0.8f
    const val FOOTER = PHOTOS + 0.75f
    const val END = LANDING + 1.6f

    /** Ticks that slow down with the number, a thud as it lands, a light patter with the photos. */
    val haptics: List<DSHaptics.Beat> = buildList {
        for (i in 1 until 16) {
            val p = i / 16f
            add(DSHaptics.Beat(((COUNT_START + COUNT * (1 - (1 - p).pow(0.25f))) * 1000).toInt(), 0.22f + 0.3f * p))
        }
        add(DSHaptics.Beat((LANDING * 1000).toInt(), 1f, 220))
        repeat(4) { add(DSHaptics.Beat(((PHOTOS + 0.08f + it * 0.12f) * 1000).toInt(), 0.3f)) }
    }
}

private fun fade(t: Float, from: Float, over: Float) = smoothstep(from, from + over, t)

/**
 * The moment between the look-through and the report: the gigabytes run up from zero, slow down and
 * land with a thud, and right under them the same space in new photos. A tap jumps to the end.
 */
@Composable
internal fun SavingsReveal(bytes: Long, share: String, onContinue: () -> Unit) {
    val haptics = LocalHaptics.current
    val format = dsFormat
    val photos = LibraryEstimate.photosWorth(bytes)
    val time = remember { mutableFloatStateOf(0f) }
    val isStill = LocalReduceMotion.current
    LaunchedEffect(Unit) {
        if (isStill) {
            time.floatValue = Script.END
            return@LaunchedEffect
        }
        haptics.play(Script.haptics)
        var last = withFrameNanos { it }
        while (time.floatValue < Script.END) withFrameNanos { now ->
            time.floatValue += (now - last) / 1e9f
            last = now
        }
    }
    DisposableEffect(Unit) { onDispose { haptics.stop() } }
    val t = time.floatValue
    Column(
        Modifier.fillMaxSize().clickable(null, null, t < Script.FOOTER) {
            haptics.stop()
            haptics.play(DSHaptics.Pattern.Keep)
            time.floatValue = Script.END
        },
    ) {
        Column(Modifier.weight(1f).fillMaxWidth().padding(horizontal = DS.Space.screen), Arrangement.spacedBy(DS.Space.l, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            DSText(stringResource(R.string.you_can_free_up), DS.Type.display, Modifier.graphicsLayer { alpha = fade(time.floatValue, 0f, 0.5f); translationY = 14.dp.toPx() * (1 - alpha) }, align = TextAlign.Center)
            // Counts in the final unit, so it never flips from MB to GB midway.
            val isGigabytes = bytes >= 1_000_000_000
            val value = bytes / if (isGigabytes) 1e9 else 1e6
            val counted = 1 - (1 - ((t - Script.COUNT_START) / Script.COUNT).coerceIn(0f, 1f)).pow(4)
            val total = format.bytes(bytes)
            Row(
                Modifier.height(170.dp).graphicsLayer {
                    val landed = time.floatValue - Script.LANDING
                    val punch = if (landed > 0) 0.07f * exp(-7 * landed) * sin(landed.coerceAtMost(1f) * PI.toFloat() * 5) else 0f
                    scaleX = 0.82f + 0.18f * counted + punch
                    scaleY = scaleX
                    alpha = fade(time.floatValue, Script.COUNT_START, 0.2f)
                }.clearAndSetSemantics { contentDescription = total },
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
            ) {
                DSText(format.number(value * counted, if (value < 10) 1 else 0), DS.Type.rounded(100, FontWeight.ExtraBold, digits = true), Modifier.alignByBaseline(), DS.Palette.accentInk, maxLines = 1)
                DSText(stringResource(if (isGigabytes) R.string.gb_2 else R.string.mb_2), DS.Type.rounded(40), Modifier.alignByBaseline(), DS.Palette.accentInk, maxLines = 1)
            }
            Column(
                Modifier.graphicsLayer { alpha = fade(time.floatValue, Script.PHOTOS, 0.5f); translationY = 18.dp.toPx() * (1 - alpha) }, Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally,
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(28.dp, 1.5.dp).background(DS.Palette.stroke))
                    DSText(stringResource(R.string.thats_room_for), DS.Type.callout, color = DS.Palette.textSecondary)
                    Box(Modifier.size(28.dp, 1.5.dp).background(DS.Palette.stroke))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    val part = 1 - (1 - ((t - Script.PHOTOS) / Script.PHOTOS_COUNT).coerceIn(0f, 1f)).pow(3)
                    // In the same steps the final number is rounded to.
                    val count = if (part >= 1) photos else (photos * part).toInt().let { if (photos >= 1000) it / 10 * 10 else it }
                    DSText(format.number(count), DS.Type.rounded(44, digits = true), Modifier.alignByBaseline(), maxLines = 1)
                    DSText(
                        DSFormat.unitWord(pluralStringResource(R.plurals.onboarding_newphotosword, photos, photos)), DS.Type.rounded(22, FontWeight.SemiBold), Modifier.alignByBaseline(),
                        DS.Palette.textSecondary, maxLines = 1,
                    )
                }
                DSText(
                    stringResource(R.string.thats_of_your_whole_library, share), DS.Type.caption,
                    Modifier.padding(top = DS.Space.xs).graphicsLayer { alpha = fade(time.floatValue, Script.PHOTOS + 0.35f, 0.4f) }.background(DS.Palette.accentSoft, CircleShape)
                        .padding(horizontal = DS.Space.s, vertical = 5.dp),
                    DS.Palette.accentInk,
                )
            }
        }
        PageFooter(
            stringResource(R.string.see_whats_taking_up_space), { if (time.floatValue >= Script.FOOTER) onContinue() },
            Modifier.graphicsLayer { alpha = fade(time.floatValue, Script.FOOTER, 0.45f); translationY = 16.dp.toPx() * (1 - alpha) },
        )
    }
}
