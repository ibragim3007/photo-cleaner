package com.cleanme.feature.paywall

import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseOutCubic
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.premium.PremiumPeriod
import com.cleanme.core.premium.PremiumPlan
import com.cleanme.core.premium.message
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import kotlinx.coroutines.flow.drop

/** A byte figure that counts up: “0 MB” → “11 GB”. */
@Composable
internal fun CountingBytes(bytes: Long, size: Int, from: Long = 0, delayMs: Int = 250, durationMs: Int = 1400) {
    val reduceMotion = LocalReduceMotion.current
    val shown = remember { Animatable(if (reduceMotion) 1f else 0f) }
    LaunchedEffect(bytes) { if (bytes > 0) shown.animateTo(1f, tween(durationMs, delayMs, EaseOutCubic)) }
    DSFittingText(
        dsFormat.bytes((from + (bytes - from) * shown.value.toDouble()).toLong()), DS.Type.rounded(size, FontWeight.ExtraBold, digits = true), color = DS.Palette.accentInk,
        align = TextAlign.Center, minScale = 0.5f,
    )
}

/** One plan, the width of the screen. Without [onClick] it's the only offer: no radio, nothing to tap. */
@Composable
internal fun PlanRow(plan: PremiumPlan, saving: Double = 0.0, isSelected: Boolean = true, onClick: (() -> Unit)? = null) {
    val resources = LocalResources.current
    Row(
        (if (onClick != null) Modifier.semantics { selected = isSelected }.dsPressable(pressedScale = 0.98f, onClick = onClick) else Modifier)
            .fillMaxWidth().heightIn(min = 64.dp).background(if (isSelected) DS.Palette.accentSoft else DS.Palette.surface, DS.Shape.l)
            .border(if (isSelected) 2.dp else 1.dp, if (isSelected) DS.Palette.accent else DS.Palette.hairline, DS.Shape.l).padding(horizontal = DS.Space.m, vertical = DS.Space.xs),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        if (onClick != null) PlanRadio(isSelected)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
                DSText(plan.period.title(resources), DS.Type.headline, maxLines = 1)
                // Below a percent there's nothing to show off.
                if (saving >= 0.01) {
                    DSText(
                        DSFormat.reduction(saving), DS.Type.rounded(13, digits = true), Modifier.background(Swatch.Keep.fill, CircleShape).padding(horizontal = DS.Space.xs, vertical = 2.dp),
                        Swatch.Keep.onFill, maxLines = 1,
                    )
                }
            }
            if (plan.period != PremiumPeriod.Week) DSFittingText(stringResource(R.string.per_week, plan.weeklyPriceText(dsFormat.locale)), DS.Type.caption, color = DS.Palette.textSecondary)
        }
        Column(horizontalAlignment = Alignment.End) {
            DSText(plan.priceText, DS.Type.rounded(20, FontWeight.ExtraBold, digits = true), maxLines = 1)
            DSText(plan.period.billingSuffix(resources), DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1)
        }
    }
}

@Composable
private fun PlanRadio(isSelected: Boolean) {
    if (isSelected) DSSelectionCheck(true, size = 22.dp) else Box(Modifier.size(22.dp).border(2.dp, DS.Palette.stroke, CircleShape))
}

/** One of two plans side by side. The price that gets charged is the biggest number on the tile. */
@Composable
internal fun PlanTile(plan: PremiumPlan, saving: Double, isSelected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val resources = LocalResources.current
    val isWeek = plan.period == PremiumPeriod.Week
    Box(modifier.semantics { selected = isSelected }.dsPressable(onClick = onClick)) {
        Column(
            Modifier.padding(top = 12.dp).fillMaxWidth().fillMaxHeight().background(if (isSelected) DS.Palette.accentSoft else DS.Palette.surface, DS.Shape.l)
                .border(if (isSelected) 2.dp else 1.dp, if (isSelected) DS.Palette.accent else DS.Palette.hairline, DS.Shape.l).padding(DS.Space.m),
        ) {
            Row(Modifier.fillMaxWidth().padding(bottom = DS.Space.s), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                DSText(plan.period.title(resources), DS.Type.headline, color = if (isSelected) DS.Palette.textPrimary else DS.Palette.textSecondary, maxLines = 1)
                PlanRadio(isSelected)
            }
            DSFittingText(plan.priceText, DS.Type.rounded(22, FontWeight.ExtraBold, digits = true))
            DSText(plan.period.billingSuffix(resources), DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1)
            // Kept for the week too, hidden, so both tiles stand the same height.
            DSFittingText(
                stringResource(R.string.per_week, plan.weeklyPriceText(dsFormat.locale)), DS.Type.caption, Modifier.padding(top = DS.Space.xxs).alpha(if (isWeek) 0f else 1f), DS.Palette.textTertiary,
                minScale = 0.7f,
            )
        }
        if (saving >= 0.01) {
            DSText(
                stringResource(R.string.save_2, DSFormat.reduction(saving).drop(1)), DS.Type.overline,
                Modifier.align(Alignment.TopCenter).background(Swatch.Keep.fill, CircleShape).padding(horizontal = DS.Space.s, vertical = 4.dp), Swatch.Keep.onFill, maxLines = 1,
            )
        }
    }
}

@Composable
internal fun PurchaseButton(title: String, plan: PremiumPlan, state: PaywallUiState, actions: PaywallActions) =
    DSPrimaryButton(title, { actions.onPurchase(plan) }, enabled = !state.isWorking, isLoading = state.isWorking)

@Composable
internal fun NoteText(note: String?) {
    AnimatedVisibility(note != null, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
        var shown by remember { mutableStateOf(note.orEmpty()) }
        if (note != null) shown = note
        DSText(shown, DS.Type.caption, Modifier.fillMaxWidth(), DS.Palette.textSecondary, TextAlign.Center)
    }
}

/** While the plans load: a busy button. If they didn't: why, and a retry. */
@Composable
internal fun OfferPlaceholder(state: PaywallUiState, actions: PaywallActions) {
    val error = state.offerError
    if (error != null) DSPrimaryButton(stringResource(R.string.try_again), actions.onRetry) else DSPrimaryButton(stringResource(R.string.loading_plans), {}, enabled = false, isLoading = true)
    DSText(stringResource(error?.message ?: R.string.loading_plans_2), DS.Type.caption, Modifier.fillMaxWidth(), DS.Palette.textSecondary, TextAlign.Center)
}

@Composable
internal fun buttonTitle(state: PaywallUiState, plan: PremiumPlan): String = when {
    plan.hasFreeTrial -> stringResource(R.string.start_for_free)
    state.hasFindings -> stringResource(R.string.free_up, dsFormat.bytes(state.reclaimable))
    else -> stringResource(R.string.remove_limits)
}

/** “Cancel anytime”, or what comes after the free days. */
@Composable
internal fun PlanTerms(plan: PremiumPlan) = DSText(
    if (plan.intro == null) stringResource(R.string.cancel_anytime) else plan.termsText(LocalResources.current), DS.Type.caption, Modifier.fillMaxWidth(), DS.Palette.textSecondary, TextAlign.Center,
)

/** Restore and the legal pages, in one row or two where the words are longer. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun LegalLinks(actions: PaywallActions, showsRestore: Boolean = true, enabled: Boolean = true) {
    FlowRow(Modifier.fillMaxWidth(), Arrangement.spacedBy(DS.Space.m, Alignment.CenterHorizontally)) {
        if (showsRestore) QuietLink(stringResource(R.string.restore_purchases), enabled, actions.onRestore)
        QuietLink(stringResource(R.string.terms)) { actions.links.openTerms() }
        QuietLink(stringResource(R.string.privacy)) { actions.links.openPrivacy() }
    }
}

@Composable
private fun QuietLink(title: String, enabled: Boolean = true, onClick: () -> Unit) =
    DSText(title, DS.Type.caption, Modifier.dsPressable(enabled, 0.95f, onClick = onClick).padding(vertical = DS.Space.xs), DS.Palette.textSecondary, maxLines = 1)

/** Onboarding and launch: one offer, the best one. The rest is behind a quiet link. */
@Composable
internal fun OfferFooter(state: PaywallUiState, actions: PaywallActions) {
    val offer = state.offer
    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs, bottom = DS.Space.xxs), Arrangement.spacedBy(DS.Space.xs)) {
        if (offer != null) {
            PlanRow(offer.best)
            PlanTerms(offer.best)
            NoteText(state.note)
            PurchaseButton(buttonTitle(state, offer.best), offer.best, state, actions)
            if (offer.paywallPlans.size > 1) {
                DSPlainButton(stringResource(R.string.see_other_plans), actions.onOtherPlans, enabled = !state.isWorking, ink = DS.Palette.accentInk)
            }
        } else {
            Box(Modifier.fillMaxWidth().height(64.dp).background(DS.Palette.surfaceMuted, DS.Shape.l))
            OfferPlaceholder(state, actions)
        }
        LegalLinks(actions, enabled = !state.isWorking)
    }
}

/** Every plan of the paywall to choose from, the best one picked already. */
@Composable
internal fun OtherPlansSheet(state: PaywallUiState, actions: PaywallActions, onDismiss: () -> Unit) {
    val offer = state.offer ?: return
    val plan = state.plan ?: return
    DSSheet({ if (!state.isWorking) onDismiss() }, isDismissable = !state.isWorking) {
        Column(Modifier.padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.m), Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally) {
            DSText(stringResource(R.string.choose_a_plan), DS.Type.title, Modifier.padding(bottom = DS.Space.xs))
            for (option in offer.paywallPlans.reversed()) PlanRow(option, offer.saving(option), option.id == plan.id) { actions.onSelect(option) }
            NoteText(state.note)
            PurchaseButton(buttonTitle(state, plan), plan, state, actions)
            PlanTerms(plan)
            LegalLinks(actions, showsRestore = false)
        }
    }
}
