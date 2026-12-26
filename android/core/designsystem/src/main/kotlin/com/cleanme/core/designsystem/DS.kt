package com.cleanme.core.designsystem

import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.SpringSpec
import androidx.compose.animation.core.spring
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import kotlin.math.PI

/** A color for each theme. */
@Immutable
data class ThemedColor(val light: Color, val dark: Color) {
    val current: Color
        @Composable @ReadOnlyComposable
        get() = if (LocalDarkTheme.current) dark else light
}

/** Opaque colors from `0xRRGGBB`. */
private fun ThemedColor(light: Int, dark: Int) = ThemedColor(hex(light, 1f), hex(dark, 1f))

private fun hex(value: Int, alpha: Float) = Color(0xFF000000 or value.toLong()).copy(alpha = alpha)

/**
 * CleanMe design system: the one file with every visual decision of the app. Feature code never
 * hardcodes colors, type, spacing or motion: it reads `DS.*`.
 *
 * The look follows the app icon: one confident brand blue, white, bold rounded type. Everything is
 * flat: no gradients, glows, shadows or blur. Depth comes only from the step between `background` →
 * `surface` → `surfaceMuted` and, where a card sits on a same-colored ground, a hairline border.
 */
object DS {
    object Palette {
        // Grounds
        /** Screen background: pure white in light, like the icon's lettering. */
        val background: Color @Composable @ReadOnlyComposable get() = backgroundPair.current

        /** Cards, rows, chips. White on white in light, so always outlined with [hairline]. */
        val surface: Color @Composable @ReadOnlyComposable get() = surfacePair.current

        /** Secondary fills: tags, secondary buttons, placeholders, tracks. */
        val surfaceMuted: Color @Composable @ReadOnlyComposable get() = surfaceMutedPair.current
        val surfacePressed: Color @Composable @ReadOnlyComposable get() = surfacePressedPair.current
        val sheet: Color @Composable @ReadOnlyComposable get() = surfacePair.current

        // Text
        val textPrimary: Color @Composable @ReadOnlyComposable get() = textPrimaryPair.current
        val textSecondary: Color @Composable @ReadOnlyComposable get() = textSecondaryPair.current
        val textTertiary: Color @Composable @ReadOnlyComposable get() = textTertiaryPair.current

        /** Text and icons placed on a brand or swatch fill. */
        val textOnColor = Color.White

        // Lines
        val hairline: Color @Composable @ReadOnlyComposable get() = hairlinePair.current

        /** A stronger line: input borders, unselected rings, dashed outlines. */
        val stroke: Color @Composable @ReadOnlyComposable get() = strokePair.current

        /** Dim behind modal content and on top of photos under text. */
        val scrim: Color @Composable @ReadOnlyComposable get() = scrimPair.current

        // Brand
        val accent: Color @Composable @ReadOnlyComposable get() = accentPair.current
        val accentInk: Color @Composable @ReadOnlyComposable get() = accentInkPair.current
        val accentSoft: Color @Composable @ReadOnlyComposable get() = accentSoftPair.current
        val onAccent = Color.White

        internal val backgroundPair = ThemedColor(0xFFFFFF, 0x0B0C0F)
        internal val surfacePair = ThemedColor(0xFFFFFF, 0x17181C)
        internal val surfaceMutedPair = ThemedColor(0xF2F3F6, 0x24262B)
        private val surfacePressedPair = ThemedColor(0xE8EAEE, 0x2E3036)
        internal val textPrimaryPair = ThemedColor(0x0D1016, 0xF4F5F7)
        internal val textSecondaryPair = ThemedColor(0x5B6270, 0x9EA3AD)
        private val textTertiaryPair = ThemedColor(0x979DA8, 0x656A74)
        private val hairlinePair = ThemedColor(hex(0x1A2333, 0.11f), Color.White.copy(alpha = 0.09f))
        private val strokePair = ThemedColor(Color.Black.copy(alpha = 0.16f), Color.White.copy(alpha = 0.18f))
        private val scrimPair = ThemedColor(Color.Black.copy(alpha = 0.45f), Color.Black.copy(alpha = 0.6f))
        internal val accentPair = ThemedColor(0x095FF2, 0x2F78FF)
        private val accentInkPair = ThemedColor(0x095FF2, 0x6EA2FF)
        private val accentSoftPair = ThemedColor(hex(0x095FF2, 0.10f), hex(0x2F78FF, 0.20f))
    }

    /**
     * A feature color: one flat fill plus the matching ink and soft ground. Used for mode tiles,
     * badges, icons and category markers. Never a gradient.
     */
    enum class Swatch(
        private val fillPair: ThemedColor,
        private val inkPair: ThemedColor,
        /** Text and icons on [fill]. */
        val onFill: Color = Color.White,
    ) {
        /** Brand: the app icon's blue. */
        Ocean(ThemedColor(0x095FF2, 0x2F78FF), ThemedColor(0x095FF2, 0x6EA2FF)),

        /** Home's large recommendation card keeps white captions legible in dark mode. */
        Recommendation(ThemedColor(0x095FF2, 0x185AD1), ThemedColor(0x095FF2, 0x6EA2FF)),

        /** Sky blue: video. */
        Sky(ThemedColor(0x0A84D6, 0x1A8FE0), ThemedColor(0x0A72BA, 0x6CC0FF)),
        Grape(ThemedColor(0x6B4EEA, 0x7A62F2), ThemedColor(0x5B3FDB, 0xB4A2FF)),
        Sunset(ThemedColor(0xE23E68, 0xE84B73), ThemedColor(0xD02D58, 0xFF8FA8)),
        Lagoon(ThemedColor(0x0B917C, 0x13A08A), ThemedColor(0x08806D, 0x5FE0C6)),

        /** Orange: bad shots. */
        Amber(ThemedColor(0xE0700A, 0xE87A12), ThemedColor(0xB85A06, 0xFFB15C)),

        /** Red: delete, destructive. */
        Delete(ThemedColor(0xE5383B, 0xEE4245), ThemedColor(0xD42E31, 0xFF7275)),

        /** Green: keep, success. */
        Keep(ThemedColor(0x1D9E5C, 0x22A865), ThemedColor(0x15864C, 0x5FD99A)),

        /** Gold: Best Moments, Premium. Deep ink on the light fill. */
        Gold(ThemedColor(0xF2B10F, 0xF2B10F), ThemedColor(0xA66F00, 0xFFC94D), onFill = Color(0xFF2E1F00)),

        /** Indigo: the vault. */
        Vault(ThemedColor(0x4C55CF, 0x5E67E0), ThemedColor(0x3F48BF, 0xAAB1FF)),

        /** Slate: neutral, “leave as is”. */
        Neutral(ThemedColor(0x7A8190, 0x5A5F6A), ThemedColor(0x5B6270, 0x9EA3AD)),
        ;

        /** Solid fill for a tile, badge or button. */
        val fill: Color @Composable @ReadOnlyComposable get() = fillPair.current

        /** The color for text and icons on neutral grounds. */
        val ink: Color @Composable @ReadOnlyComposable get() = inkPair.current

        /** Quiet tinted ground for an icon or chip drawn in [ink]. */
        val soft: Color
            @Composable @ReadOnlyComposable
            get() = if (LocalDarkTheme.current) fillPair.dark.copy(alpha = 0.22f) else fillPair.light.copy(alpha = 0.12f)
    }

    /** Headings are rounded and heavy like the icon's wordmark; running text is the system font. */
    object Type {
        /** The headings' family. Put a rounded font here to change it everywhere. */
        val rounded: FontFamily = FontFamily.SansSerif

        /** Screen hero titles. */
        val display = heading(34, FontWeight.ExtraBold, -0.018f)

        /** Big tile and empty state titles. */
        val title = heading(22, FontWeight.Bold, -0.018f)

        /** Tile titles. */
        val cardTitle = heading(20, FontWeight.Bold, -0.015f)

        /** Section headers, list titles. */
        val headline = heading(17, FontWeight.SemiBold, -0.012f)
        val body = running(17, FontWeight.Normal, -0.01f)

        /** Supporting text. */
        val callout = running(15, FontWeight.Normal, -0.006f)

        /** Captions, chips. */
        val caption = running(13, FontWeight.Medium, 0f)

        /** Eyebrows, tags. Shown in capitals by [DSText]. */
        val overline = running(11, FontWeight.SemiBold, 0.07f)
        val button = heading(17, FontWeight.Bold, -0.012f)

        /** Big numbers: stats, sizes, counters. Monospaced digits. */
        val number = heading(28, FontWeight.ExtraBold, -0.018f).copy(fontFeatureSettings = "tnum")

        /** A one-off size of the headings' family. */
        fun rounded(size: Int, weight: FontWeight = FontWeight.Bold, digits: Boolean = false) =
            heading(size, weight, -0.01f).copy(fontFeatureSettings = if (digits) "tnum" else null)

        private fun heading(size: Int, weight: FontWeight, tracking: Float) = TextStyle(
            fontFamily = rounded, fontWeight = weight, fontSize = size.sp,
            lineHeight = (size * 1.2f).sp, letterSpacing = tracking.em,
        )

        private fun running(size: Int, weight: FontWeight, tracking: Float) = TextStyle(
            fontFamily = FontFamily.Default, fontWeight = weight, fontSize = size.sp,
            lineHeight = (size * 1.31f).sp, letterSpacing = tracking.em,
        )
    }

    /** 4 dp grid. Pick the closest token. */
    object Space {
        val xxs = 4.dp
        val xs = 8.dp
        val s = 12.dp
        val m = 16.dp
        val l = 20.dp
        val xl = 24.dp
        val xxl = 32.dp
        val xxxl = 48.dp

        /** Horizontal screen inset. */
        val screen = m

        /** Gap between tiles. */
        val grid = s
    }

    object Radius {
        /** Tags, small controls. */
        val s = 8.dp

        /** Icon badges, thumbnails. */
        val m = 14.dp

        /** Cards. */
        val l = 22.dp

        /** Tiles, hero media. */
        val xl = 28.dp
    }

    object Shape {
        val s = RoundedCornerShape(Radius.s)
        val m = RoundedCornerShape(Radius.m)
        val l = RoundedCornerShape(Radius.l)
        val xl = RoundedCornerShape(Radius.xl)
        fun of(radius: Dp) = RoundedCornerShape(radius)
    }

    object Line {
        val hairline = 1.dp

        /** Selection rings, focused borders. */
        val emphasis = 2.dp
    }

    object Size {
        val iconBadge = 44.dp
        val iconBadgeLarge = 72.dp
        val button = 56.dp
        val brandMark = 34.dp
    }

    object Alpha {
        const val disabled = 0.35f
        const val pressed = 0.85f
    }

    object Motion {
        /** Press feedback on buttons and cards. */
        fun <T> press(): SpringSpec<T> = springOf(0.26f, 0.72f)

        /** Default transitions. */
        fun <T> standard(): SpringSpec<T> = springOf(0.4f, 0.86f)

        /** Screen content entrance. */
        fun <T> entrance(): SpringSpec<T> = springOf(0.6f, 0.82f)

        /** Delay between staggered items, milliseconds. */
        const val STAGGER = 60

        /** A spring described the way designers do: how long it takes to respond and how much it bounces. */
        fun <T> springOf(response: Float, damping: Float): SpringSpec<T> {
            val omega = 2 * PI.toFloat() / response
            return spring(dampingRatio = damping, stiffness = omega * omega)
        }
    }
}

typealias Swatch = DS.Swatch

/** Any finite animation of the design system. */
typealias DSAnimation<T> = FiniteAnimationSpec<T>

internal typealias AnySpec<T> = AnimationSpec<T>
