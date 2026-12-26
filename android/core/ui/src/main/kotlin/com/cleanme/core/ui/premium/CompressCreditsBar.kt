package com.cleanme.core.ui.premium

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.swipe.CompressCredits
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSPillButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.LocalIsPremium
import kotlin.math.min

/**
 * Free users' compressions above the “Compress” button: how many are saved up, which of them this
 * batch would use, and what to do when it asks for more. Nothing with Premium.
 */
@Composable
fun CompressCreditsBar(credits: CompressCredits, selected: Int, swatch: Swatch, subject: PaywallSubject, modifier: Modifier = Modifier) {
    if (LocalIsPremium.current) return
    val navigator = LocalAppNavigator.current
    val balance by credits.balance.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { credits.refresh() }
    val isOver = selected > balance
    Row(
        modifier.fillMaxWidth().background(DS.Palette.surface, DS.Shape.l).border(1.dp, DS.Palette.stroke, DS.Shape.l).padding(DS.Space.s),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(40.dp).dsTile(swatch, 12.dp), Alignment.Center) {
            DSText("$balance", DS.Type.rounded(20, FontWeight.ExtraBold, digits = true), color = swatch.onFill)
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            DSFittingText(pluralStringResource(R.plurals.free_compressions, balance, balance), DS.Type.headline)
            DSText(
                when {
                    isOver && balance > 0 -> stringResource(R.string.selected_deselect_or_compress_all_with, selected, selected - balance)
                    balance == 0 -> stringResource(R.string.next_one, dsFormat.countdown(credits.nextAt))
                    balance >= CompressCredits.CAP -> stringResource(R.string.your_stash_is_full_no_new)
                    else -> stringResource(R.string.text_1_every_day_up_to, CompressCredits.CAP)
                },
                DS.Type.caption, color = if (isOver) Swatch.Amber.ink else DS.Palette.textSecondary,
            )
        }
        AnimatedContent(isOver, label = "credits") { over ->
            if (over) {
                DSPillButton(
                    stringResource(if (balance > 0) R.string.all_2 else R.string.premium_3), { navigator.openPaywall(PaywallSource.Compress, subject) },
                    ground = Swatch.Gold.fill, ink = Swatch.Gold.onFill, icon = DSGlyph.Gem, height = 34.dp,
                )
            } else {
                Slots(balance, min(selected, balance), swatch)
            }
        }
    }
}

/** Seven slots: saved ones filled, the ones this batch uses pulsing lighter. */
@Composable
private fun Slots(balance: Int, using: Int, swatch: Swatch) {
    val pulse by rememberInfiniteTransition(label = "slots").animateFloat(0.35f, 0.9f, infiniteRepeatable(tween(800), RepeatMode.Reverse), label = "slots")
    Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        repeat(CompressCredits.CAP) { index ->
            val isSaved = index < balance
            val isUsed = isSaved && index >= balance - using
            Box(Modifier.size(6.dp, 20.dp).alpha(if (isUsed) pulse else 1f).background(if (isSaved) swatch.fill else DS.Palette.surfacePressed, CircleShape))
        }
    }
}
