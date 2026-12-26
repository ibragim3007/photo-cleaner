package com.cleanme.core.designsystem

import android.provider.Settings
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext

val LocalDarkTheme = staticCompositionLocalOf { false }

/** The person turned animations off in the system: movement gives way to fades. */
val LocalReduceMotion = staticCompositionLocalOf { false }

/**
 * Wraps the whole app. Material's own colors are mapped onto ours, so its sheets and text fields
 * match; dynamic colors are off, because the brand blue is part of the design.
 */
@Composable
fun DSTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val context = LocalContext.current
    val reduceMotion = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    val haptics = remember(context) { DSHaptics(context.applicationContext) }
    CompositionLocalProvider(
        LocalDarkTheme provides dark,
        LocalReduceMotion provides reduceMotion,
        LocalHaptics provides haptics,
    ) {
        val palette = DS.Palette
        val base = if (dark) darkColorScheme() else lightColorScheme()
        MaterialTheme(
            colorScheme = base.copy(
                primary = palette.accent,
                onPrimary = palette.onAccent,
                secondary = palette.accent,
                background = palette.background,
                onBackground = palette.textPrimary,
                surface = palette.surface,
                onSurface = palette.textPrimary,
                surfaceVariant = palette.surfaceMuted,
                onSurfaceVariant = palette.textSecondary,
                surfaceContainer = palette.surface,
                surfaceContainerLow = palette.sheet,
                surfaceContainerHigh = palette.surface,
                outline = palette.stroke,
                outlineVariant = palette.hairline,
                error = DS.Swatch.Delete.fill,
                scrim = palette.scrim,
            ),
        ) {
            // Our controls shrink under the finger instead of rippling.
            CompositionLocalProvider(LocalIndication provides ripple(color = palette.textPrimary), content = content)
        }
    }
}
