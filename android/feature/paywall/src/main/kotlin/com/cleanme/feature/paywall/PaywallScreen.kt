package com.cleanme.feature.paywall

import android.app.Activity
import android.content.ContextWrapper
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.premium.PremiumPlan
import com.cleanme.core.resources.R
import kotlinx.coroutines.delay

/** What the pages of the paywall can do. */
internal class PaywallActions(
    val onPurchase: (PremiumPlan) -> Unit,
    val onSelect: (PremiumPlan) -> Unit,
    val onRestore: () -> Unit,
    val onRetry: () -> Unit,
    val onOtherPlans: () -> Unit,
    val links: AppLinks,
)

/**
 * “CleanMe Premium”, built on the user's own numbers. A cover everywhere but onboarding, where it's a
 * page of the flow and has pages of its own. The one that opens by itself on launch greets the user
 * with their photos. On every third launch, closing it brings a gift.
 *
 * Premium cleans the whole library, so without full photo access the plans give way to a gate.
 */
@Composable
fun PaywallScreen(source: PaywallSource, /** What's waiting to be sorted or deleted, when known. */ count: Int? = null, onClose: () -> Unit) {
    val model = hiltViewModel<PaywallViewModel, PaywallViewModel.Factory>(key = "paywall-${source.id}-${rememberSaveable { System.nanoTime() }}") { it.create(source) }
    val state by model.state.collectAsStateWithLifecycle()
    val limits by model.limits.limits.collectAsStateWithLifecycle()
    val credits by model.credits.balance.collectAsStateWithLifecycle()
    val haptics = LocalHaptics.current
    val activity = generateSequence(LocalContext.current) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<Activity>().firstOrNull()
    var showsOtherPlans by remember { mutableStateOf(false) }
    var page by rememberSaveable { mutableStateOf<PaywallPage?>(null) }
    /** The cross waits a moment, so the page is seen before it's closed. */
    var showsClose by remember { mutableStateOf(false) }
    val actions = PaywallActions(
        { plan -> haptics.play(DSHaptics.Pattern.Tap); activity?.let { model.purchase(it, plan, showsOtherPlans) } },
        { plan -> if (plan.id != state.plan?.id) { haptics.play(DSHaptics.Pattern.Tap); model.select(plan) } },
        { haptics.play(DSHaptics.Pattern.Tap); model.restore() }, model::loadOffer,
        { haptics.play(DSHaptics.Pattern.Tap); model.otherPlansShown(); showsOtherPlans = true }, model.links,
    )
    LaunchedEffect(state.isFinished) {
        if (!state.isFinished) return@LaunchedEffect
        haptics.play(DSHaptics.Pattern.Save)
        onClose()
    }
    val isGiftClosed = state.stage == PaywallStage.Gift && state.giftDeadline == null
    LaunchedEffect(state.needsAccess, state.stage, page == PaywallPage.Plans, state.giftDeadline != null) {
        showsClose = false
        // In onboarding the cross waits for the plans.
        if (state.isOnboarding && !state.needsAccess && state.stage == PaywallStage.Main && page != PaywallPage.Plans) return@LaunchedEffect
        delay(if (state.needsAccess) 800 else if (isGiftClosed) 1200 else if (state.isOnboarding || state.stage == PaywallStage.Gift) 1600 else 2200)
        showsClose = true
    }
    // The way out is the cross: it may lead to the gift.
    BackHandler { if (showsClose && !state.isWorking) model.close() }
    LaunchedEffect(state.insights) {
        val insights = state.insights
        if (!state.isOnboarding || insights == null || page != null) return@LaunchedEffect
        // A tidy library has nothing to show on the first two pages.
        page = if (insights.hasFindings) PaywallPage.Found else PaywallPage.Plans
    }
    LaunchedEffect(page) { page?.let(model::pageShown) }

    Box(Modifier.dsScreen()) {
        val gift = state.offer?.giftPlan
        val key = when {
            state.stage == PaywallStage.Gift && gift != null -> "gift"
            state.needsAccess -> "access"
            state.isOnboarding -> "page-$page"
            else -> source.id
        }
        AnimatedContent(key, label = "paywall", transitionSpec = { fadeIn(tween(300, 120)) togetherWith fadeOut(tween(150)) }) { shown ->
            val insights = state.insights
            when {
                shown == "gift" && gift != null -> GiftStage(state, gift, actions, model::giftOpened, model::giftRevealed)
                shown == "access" -> AccessGate(model.mediaAccess, model.links, state.access)
                state.isOnboarding && insights != null -> when (page) {
                    PaywallPage.Found -> FoundPage(insights) { page = PaywallPage.Result }
                    PaywallPage.Result -> ResultPage(insights) { haptics.play(DSHaptics.Pattern.Tap); page = PaywallPage.Plans }
                    PaywallPage.Plans -> PlansPage(state, insights, limits.freeDaily) { OfferFooter(state, actions) }
                    null -> Unit
                }
                state.isOnboarding -> Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner(size = 32.dp) }
                source == PaywallSource.Launch -> WelcomeBackPage(state, limits.freeDaily) { OfferFooter(state, actions) }
                else -> MainPage(state, context(source, count, credits), actions)
            }
        }
        AnimatedVisibility(showsClose, Modifier.align(Alignment.TopEnd).statusBarsPadding(), fadeIn(tween(400)), fadeOut()) {
            DSIconButton(
                DSGlyph.Cross, stringResource(R.string.close), { haptics.play(DSHaptics.Pattern.Tap); model.close() }, Modifier.padding(DS.Space.s), 40.dp, DS.Palette.surfaceMuted,
                DS.Palette.textSecondary, 14.dp, enabled = !state.isWorking,
            )
        }
    }
    if (showsOtherPlans && !state.isFinished) {
        OtherPlansSheet(state, actions) {
            showsOtherPlans = false
            model.otherPlansClosed()
        }
    }
}

/** Why the paywall is up, when it came from a limit. */
@Composable
private fun context(source: PaywallSource, count: Int?, freeCompressions: Int): String? {
    val waiting = count?.takeIf { it > 0 }
    return when (source) {
        PaywallSource.DailyLimit, PaywallSource.DailyDone ->
            if (waiting != null) pluralStringResource(R.plurals.todays_limit_is_used_up_more, waiting, waiting) else stringResource(R.string.todays_limit_is_used_up)
        PaywallSource.VideoLimit, PaywallSource.VideoDone ->
            if (waiting != null) pluralStringResource(R.plurals.todays_limit_is_used_up_more_videos, waiting, waiting) else stringResource(R.string.todays_limit_is_used_up)
        PaywallSource.Similar -> if (waiting != null) pluralStringResource(R.plurals.more_similar_photos_are_locked, waiting, waiting) else stringResource(R.string.the_other_groups_are_locked)
        PaywallSource.Period -> stringResource(R.string.periods_are_available_with_premium)
        PaywallSource.SimilarDelete, PaywallSource.JunkDelete, PaywallSource.TournamentDelete ->
            if (waiting != null) pluralStringResource(R.plurals.photos_marked_deleting_is_in_premium, waiting, waiting) else stringResource(R.string.deleting_is_available_with_premium)
        PaywallSource.VideoDelete ->
            if (waiting != null) pluralStringResource(R.plurals.videos_marked_deleting_is_in_premium, waiting, waiting) else stringResource(R.string.deleting_is_available_with_premium)
        PaywallSource.Compress ->
            if (freeCompressions > 0) stringResource(R.string.free_left_compress_as_much_as, freeCompressions)
            else stringResource(R.string.no_free_compressions_left_today)
        PaywallSource.Home, PaywallSource.Onboarding, PaywallSource.Launch -> null
    }
}
