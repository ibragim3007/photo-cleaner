package com.cleanme.feature.onboarding

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import kotlinx.coroutines.delay

/** Where the progress sits at the top of a page: the same spot on every step, so it doesn't jump. */
internal fun Modifier.onboardingTopBar(): Modifier = padding(horizontal = DS.Space.screen).padding(top = DS.Space.m, bottom = DS.Space.xs)

/** Segments along the top; the current one fills in with a spring. */
@Composable
internal fun OnboardingProgress(current: Int, count: Int, modifier: Modifier = Modifier) {
    val description = stringResource(R.string.step_of, current + 1, count)
    val fill = remember(current) { Animatable(0f) }
    LaunchedEffect(current) {
        delay(150)
        fill.animateTo(1f, DS.Motion.springOf(0.7f, 0.9f))
    }
    Row(modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = description }, Arrangement.spacedBy(6.dp)) {
        repeat(count) { index -> ProgressSegment({ if (index < current) 1f else if (index == current) fill.value else 0f }, Modifier.weight(1f)) }
    }
}

/** One segment: a neutral track and a solid blue fill. */
@Composable
internal fun ProgressSegment(fill: () -> Float, modifier: Modifier = Modifier) {
    val color = DS.Palette.accent
    Box(modifier.height(4.dp).clip(CircleShape).background(DS.Palette.stroke).drawBehind { drawRect(color, size = Size(size.width * fill().coerceIn(0f, 1f), size.height)) })
}

/** A page's title with an optional line under it, right below the progress on every step. */
@Composable
internal fun PageTitle(title: String, subtitle: String?, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(horizontal = DS.Space.l).padding(top = DS.Space.l), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
        DSText(title, DS.Type.display, Modifier.semantics { heading() }, align = TextAlign.Center)
        if (subtitle != null) DSText(subtitle, DS.Type.body, color = DS.Palette.textSecondary, align = TextAlign.Center, weight = FontWeight.Medium)
    }
}

/** The page's one action at the bottom, with a quieter one under it. */
@Composable
internal fun PageFooter(title: String, onClick: () -> Unit, modifier: Modifier = Modifier, isBusy: Boolean = false, secondary: @Composable ColumnScope.() -> Unit = {}) {
    Column(modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xs), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
        DSPrimaryButton(title, onClick, isLoading = isBusy)
        secondary()
    }
}

/** Springy pop-in: scales up from small with a little overshoot. */
internal fun Modifier.pop(delayMs: Int = 0, from: Float = 0.4f): Modifier = composed {
    val shown = remember { Animatable(0f) }
    val reduceMotion = LocalReduceMotion.current
    LaunchedEffect(Unit) {
        delay(delayMs.toLong())
        shown.animateTo(1f, DS.Motion.springOf(0.5f, 0.6f))
    }
    graphicsLayer {
        if (!reduceMotion) {
            scaleX = from + (1 - from) * shown.value
            scaleY = scaleX
        }
        alpha = shown.value.coerceIn(0f, 1f)
    }
}

/** Scales a fixed-size illustration down to the space it gets, so small phones see all of it. */
@Composable
internal fun FittedArt(width: Dp, height: Dp, modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    BoxWithConstraints(modifier.clearAndSetSemantics { }, Alignment.Center) {
        val scale = minOf(1f, maxWidth / width, maxHeight / height)
        Box(Modifier.requiredSize(width, height).graphicsLayer { scaleX = scale; scaleY = scale }, Alignment.Center, content = content)
    }
}

/** A glyph on a solid swatch circle: the app icon's own look. */
@Composable
internal fun SolidBadge(glyph: DSGlyph, swatch: Swatch, size: Dp, modifier: Modifier = Modifier) {
    Box(modifier.size(size).background(swatch.fill, CircleShape), Alignment.Center) { DSIcon(glyph, size = size * 0.5f, weight = 0.12f, color = swatch.onFill) }
}

/** A small glyph on a soft square and one short line. */
@Composable
internal fun PointRow(glyph: DSGlyph, text: String, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        DSGlyphBadge(glyph, size = 36.dp)
        DSText(text, DS.Type.callout, Modifier.weight(1f))
    }
}

/** A capsule on the surface with a tinted icon: counters and labels around the pictures. */
@Composable
internal fun GlyphChip(glyph: DSGlyph, swatch: Swatch, text: String, modifier: Modifier = Modifier) {
    Row(
        modifier.background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape).padding(start = 5.dp, end = DS.Space.s, top = 5.dp, bottom = 5.dp),
        Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(22.dp).background(swatch.soft, CircleShape), Alignment.Center) { DSIcon(glyph, size = 13.dp, weight = 0.13f, color = swatch.ink) }
        DSText(text, DS.Type.caption.copy(fontFeatureSettings = "tnum"), maxLines = 1, weight = FontWeight.SemiBold)
    }
}
