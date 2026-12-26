package com.cleanme.core.ui.premium

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.LocalIsPremium

/**
 * Free users see everything every mode finds and swipe through it; deleting outside the photo swiper
 * is Premium's. Gate the action, not the screen:
 *
 *     val gate = rememberProGate(PaywallSource.JunkDelete)
 *     DSPrimaryButton(text, { gate(count) { model.delete() } }, icon = proIcon())
 */
class ProGate internal constructor(private val isPremium: Boolean, private val openPaywall: (Int?) -> Unit) {
    operator fun invoke(count: Int? = null, action: () -> Unit) = if (isPremium) action() else openPaywall(count)
}

@Composable
fun rememberProGate(source: PaywallSource): ProGate {
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val isPremium = LocalIsPremium.current
    return remember(isPremium, source, navigator) {
        ProGate(isPremium) { count ->
            haptics.play(DSHaptics.Pattern.Tap)
            navigator.openPaywall(source, count)
        }
    }
}

/** The leading icon of a Premium action: its own with Premium, a lock without. */
@Composable
fun proIcon(icon: DSGlyph? = null): DSGlyph? = if (LocalIsPremium.current) icon else DSGlyph.Lock

/** Small gold lock on something Premium opens. */
@Composable
fun PremiumLockBadge(modifier: Modifier = Modifier, size: Dp = 24.dp) {
    Box(modifier.size(size).background(Swatch.Gold.fill, CircleShape), Alignment.Center) {
        DSIcon(DSGlyph.Lock, size = size * 0.56f, weight = 0.13f, color = Swatch.Gold.onFill)
    }
}
