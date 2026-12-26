package com.cleanme.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.intl.LocaleList
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.toUpperCase
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon

/** Text in a design-system style. */
@Composable
fun DSText(
    text: String,
    style: TextStyle,
    modifier: Modifier = Modifier,
    color: Color = DS.Palette.textPrimary,
    align: TextAlign? = null,
    maxLines: Int = Int.MAX_VALUE,
    weight: FontWeight? = null,
) {
    Text(
        text = if (style == DS.Type.overline) text.toUpperCase(LocaleList.current) else text,
        modifier = modifier,
        color = color,
        style = style,
        fontWeight = weight,
        textAlign = align,
        maxLines = maxLines,
        overflow = TextOverflow.Ellipsis,
    )
}

@Composable
fun DSText(
    text: AnnotatedString,
    style: TextStyle,
    modifier: Modifier = Modifier,
    color: Color = DS.Palette.textPrimary,
    align: TextAlign? = null,
    maxLines: Int = Int.MAX_VALUE,
) {
    Text(text, modifier, color = color, style = style, textAlign = align, maxLines = maxLines, overflow = TextOverflow.Ellipsis)
}

/** One line that shrinks to fit instead of being cut. */
@Composable
fun DSFittingText(
    text: String,
    style: TextStyle,
    modifier: Modifier = Modifier,
    color: Color = DS.Palette.textPrimary,
    align: TextAlign = TextAlign.Unspecified,
    minScale: Float = 0.6f,
    maxLines: Int = 1,
) {
    BasicText(
        text = text,
        modifier = modifier,
        style = style.copy(color = color, textAlign = align),
        maxLines = maxLines,
        autoSize = TextAutoSize.StepBased(minFontSize = style.fontSize * minScale, maxFontSize = style.fontSize),
    )
}

/** The catalog marks strong words with `**`. */
fun boldMarks(text: String, weight: FontWeight = FontWeight.Bold): AnnotatedString = buildAnnotatedString {
    text.split("**").forEachIndexed { index, part ->
        if (index % 2 == 1) withStyle(SpanStyle(fontWeight = weight)) { append(part) } else append(part)
    }
}

@Composable
fun DSSectionHeader(title: String, modifier: Modifier = Modifier, subtitle: String? = null) {
    Column(modifier.fillMaxWidth().semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(DS.Space.xxs)) {
        DSText(title, DS.Type.headline)
        if (subtitle != null) DSText(subtitle, DS.Type.caption, color = DS.Palette.textSecondary)
    }
}

/** Small capsule label. */
@Composable
fun DSTag(text: String, modifier: Modifier = Modifier, tint: Color = DS.Palette.textSecondary, ground: Color = DS.Palette.surfaceMuted) {
    DSText(
        text, DS.Type.overline,
        modifier.background(ground, CircleShape).padding(horizontal = DS.Space.xs, vertical = DS.Space.xxs),
        color = tint, maxLines = 1,
    )
}

/** Centered icon, title, message and an optional action. */
@Composable
fun DSEmptyState(
    glyph: DSGlyph,
    title: String,
    message: String,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    actions: (@Composable ColumnScope.() -> Unit)? = null,
) {
    Column(
        modifier.fillMaxWidth().padding(horizontal = DS.Space.xxl),
        Arrangement.spacedBy(DS.Space.l),
        Alignment.CenterHorizontally,
    ) {
        Box(Modifier.size(DS.Size.iconBadgeLarge).background(swatch.soft, DS.Shape.l), Alignment.Center) {
            DSIcon(glyph, size = DS.Size.iconBadgeLarge * 0.46f, color = swatch.ink)
        }
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xs), horizontalAlignment = Alignment.CenterHorizontally) {
            DSText(title, DS.Type.title, align = TextAlign.Center)
            DSText(message, DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
        }
        actions?.invoke(this)
    }
}

/** An icon beside a line of text. */
@Composable
fun DSIconText(
    glyph: DSGlyph,
    text: String,
    style: TextStyle,
    modifier: Modifier = Modifier,
    color: Color = DS.Palette.textPrimary,
    iconSize: Dp = DS.Space.m,
    gap: Dp = DS.Space.xxs,
    maxLines: Int = Int.MAX_VALUE,
    /** The icon after the text, like a chevron or an arrow. */
    isTrailing: Boolean = false,
) {
    Row(modifier, Arrangement.spacedBy(gap), Alignment.CenterVertically) {
        if (!isTrailing) DSIcon(glyph, size = iconSize, weight = 0.11f, color = color)
        DSText(text, style, color = color, maxLines = maxLines)
        if (isTrailing) DSIcon(glyph, size = iconSize, weight = 0.15f, color = color)
    }
}
