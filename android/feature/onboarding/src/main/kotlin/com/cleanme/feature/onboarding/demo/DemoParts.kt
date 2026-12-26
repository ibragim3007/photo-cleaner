package com.cleanme.feature.onboarding.demo

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.BoxWithConstraintsScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.bundledPicture
import kotlinx.coroutines.delay

/** A bundled sample filling a rounded card. Full-size ones are tagged, so nobody takes them for their own. */
@Composable
internal fun DemoPhoto(name: String, modifier: Modifier = Modifier, radius: Dp = DS.Radius.xl, isTagged: Boolean = true, overlay: @Composable BoxScope.() -> Unit = {}) {
    val shape = DS.Shape.of(radius)
    Box(modifier.clip(shape).background(DS.Palette.surfaceMuted).border(1.dp, DS.Palette.hairline, shape)) {
        Image(painterResource(bundledPicture(name)), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        overlay()
        if (isTagged) PhotoTag(stringResource(R.string.demo_sample), Modifier.align(Alignment.TopStart).padding(DS.Space.s))
    }
}

/** White words on a dark capsule, over a photo. */
@Composable
internal fun PhotoTag(text: String, modifier: Modifier = Modifier) {
    DSText(
        text, DS.Type.caption.copy(fontFeatureSettings = "tnum"), modifier.background(DS.Palette.scrim, CircleShape).padding(horizontal = DS.Space.xs, vertical = 3.dp), Color.White, maxLines = 1,
        weight = FontWeight.SemiBold,
    )
}

/**
 * One grid for every demo: the chip, the picture and the controls sit at the same heights. The
 * controls' row is as tall as the footer's button, so it lines up with “Continue”.
 */
@Composable
internal fun DemoLayout(chip: @Composable () -> Unit, controls: @Composable () -> Unit, stage: @Composable BoxWithConstraintsScope.() -> Unit) {
    Column(Modifier.fillMaxSize(), Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally) {
        Box(Modifier.height(32.dp), Alignment.Center) { chip() }
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), Alignment.Center, content = stage)
        // Holds its height even when the controls are gone, so the picture never moves.
        Box(Modifier.height(DS.Size.button).wrapContentHeight(unbounded = true), Alignment.Center) { controls() }
    }
}

/** The largest 3:4 card that fits, with room above for the peeking cards. */
internal fun BoxWithConstraintsScope.demoCard(): DpSize {
    val width = minOf(maxWidth * 0.8f, (maxHeight - 28.dp) * 0.75f).coerceAtLeast(0.dp)
    return DpSize(width, width * 4 / 3)
}

/** The demo's main action. Coming alive, it swells for a moment, so the change is seen. */
@Composable
internal fun DemoButton(glyph: DSGlyph, swatch: Swatch, title: String, enabled: Boolean, onClick: () -> Unit, nudgeAfterMs: Long = 250) {
    val reduceMotion = LocalReduceMotion.current
    val swell = remember { Animatable(1f) }
    val shown by animateFloatAsState(if (enabled) 1f else DS.Alpha.disabled, label = "enabled")
    LaunchedEffect(enabled) {
        if (!enabled || reduceMotion) return@LaunchedEffect
        delay(nudgeAfterMs)
        swell.animateTo(1.12f, DS.Motion.springOf(0.2f, 0.9f))
        swell.animateTo(1f, DS.Motion.springOf(0.5f, 0.5f))
    }
    Row(
        Modifier.graphicsLayer { scaleX = swell.value; scaleY = swell.value; alpha = shown }.dsPressable(enabled, 0.94f, onClick = onClick).heightIn(min = 52.dp)
            .background(swatch.fill, CircleShape).padding(horizontal = DS.Space.l),
        Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically,
    ) {
        DSIcon(glyph, size = 20.dp, weight = 0.12f, color = swatch.onFill)
        DSText(title, DS.Type.button.copy(fontFeatureSettings = "tnum"), color = swatch.onFill, maxLines = 1)
    }
}
