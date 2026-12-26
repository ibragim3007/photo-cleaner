package com.cleanme.core.designsystem.component

import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon

/** Full-width solid capsule in the brand blue. One per screen; `Swatch.Delete` for irreversible actions. */
@Composable
fun DSPrimaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    icon: DSGlyph? = null,
    trailingIcon: DSGlyph? = null,
    enabled: Boolean = true,
    isLoading: Boolean = false,
) {
    val ground by animateColorAsState(swatch.fill, label = "ground")
    ButtonShell(ground, swatch.onFill, modifier, enabled && !isLoading, !enabled, onClick) {
        ButtonContent(text, swatch.onFill, icon, trailingIcon, isLoading)
    }
}

/** Full-width capsule on a muted fill. */
@Composable
fun DSSecondaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: DSGlyph? = null,
    trailingIcon: DSGlyph? = null,
    enabled: Boolean = true,
    ink: Color = DS.Palette.textPrimary,
    isLoading: Boolean = false,
) {
    ButtonShell(DS.Palette.surfaceMuted, ink, modifier, enabled && !isLoading, !enabled, onClick) {
        ButtonContent(text, ink, icon, trailingIcon, isLoading)
    }
}

/** A quiet text button under a primary one; the whole width still takes the tap. */
@Composable
fun DSPlainButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    ink: Color = DS.Palette.textPrimary,
) {
    ButtonShell(Color.Transparent, ink, modifier, enabled, !enabled, onClick) { ButtonContent(text, ink) }
}

@Composable
private fun ButtonShell(
    ground: Color,
    ink: Color,
    modifier: Modifier,
    enabled: Boolean,
    isDimmed: Boolean,
    onClick: () -> Unit,
    content: @Composable () -> Unit,
) {
    Box(
        modifier
            .fillMaxWidth()
            .alpha(if (isDimmed) DS.Alpha.disabled else 1f)
            .dsPressable(enabled, pressedScale = 0.98f, onClick = onClick)
            .clip(CircleShape)
            .background(ground)
            .heightIn(min = DS.Size.button)
            .padding(horizontal = DS.Space.l, vertical = DS.Space.xs),
        contentAlignment = Alignment.Center,
    ) { content() }
}

@Composable
private fun ButtonContent(
    text: String,
    ink: Color,
    icon: DSGlyph? = null,
    trailingIcon: DSGlyph? = null,
    isLoading: Boolean = false,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
        if (isLoading) DSSpinner(color = ink)
        if (icon != null && !isLoading) DSIcon(icon, size = 20.dp, weight = 0.11f, color = ink)
        DSFittingText(text, DS.Type.button, Modifier.weight(1f, fill = false), ink, TextAlign.Center, minScale = 0.75f, maxLines = 2)
        if (trailingIcon != null) DSIcon(trailingIcon, size = 16.dp, weight = 0.13f, color = ink)
    }
}

/** Small capsule button that hugs its text. */
@Composable
fun DSPillButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    ground: Color = DS.Palette.surfaceMuted,
    ink: Color = DS.Palette.textPrimary,
    icon: DSGlyph? = null,
    height: Dp = 40.dp,
) {
    Row(
        modifier
            .dsPressable(pressedScale = 0.95f, onClick = onClick)
            .clip(CircleShape)
            .background(ground)
            .heightIn(min = height)
            .padding(horizontal = DS.Space.m),
        Arrangement.spacedBy(6.dp),
        Alignment.CenterVertically,
    ) {
        if (icon != null) DSIcon(icon, size = 16.dp, weight = 0.12f, color = ink)
        DSText(text, DS.Type.rounded(15), color = ink, maxLines = 1)
    }
}

/** Round icon button: a 44 dp target around a smaller disc. */
@Composable
fun DSIconButton(
    glyph: DSGlyph,
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 40.dp,
    ground: Color = Color.Transparent,
    ink: Color = DS.Palette.textPrimary,
    iconSize: Dp = size * 0.5f,
    enabled: Boolean = true,
) {
    Box(
        modifier
            .size(maxOf(size, 44.dp))
            .alpha(if (enabled) 1f else DS.Alpha.disabled)
            .semantics { contentDescription = label }
            .dsPressable(enabled, pressedScale = 0.88f, onClick = onClick),
        Alignment.Center,
    ) {
        Box(Modifier.size(size).background(ground, CircleShape), Alignment.Center) {
            DSIcon(glyph, size = iconSize, weight = 0.11f, color = ink)
        }
    }
}

@Composable
fun DSSpinner(modifier: Modifier = Modifier, size: Dp = 20.dp, color: Color = DS.Palette.accent) {
    CircularProgressIndicator(modifier.size(size), color = color, strokeWidth = size * 0.12f)
}
