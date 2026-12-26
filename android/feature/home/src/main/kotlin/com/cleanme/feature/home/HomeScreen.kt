package com.cleanme.feature.home

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.analytics.HomeEvents
import com.cleanme.core.data.cleanup.CleanupStanding
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.component.dsRowClick
import com.cleanme.core.designsystem.component.rememberToastState
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.SwipeGift
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.gift.SwipeGiftReveal
import com.cleanme.core.vault.ui.VaultChangeCode
import com.cleanme.core.vault.ui.VaultHideSheet
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Home, from the loudest to the quietest: what can be freed, one suggestion, the two swipe decks with
 * the user's own shots, then a list of the other modes.
 */
@Composable
fun HomeScreen(
    /** Nothing else is over Home (a paywall, a job's screen): a fair moment for a question. */
    isCalm: Boolean = true,
) {
    val model = hiltViewModel<HomeViewModel>()
    val state by model.state.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val toast = rememberToastState()
    var openedGift by remember { mutableStateOf<SwipeGift?>(null) }
    var vaultMenu by remember { mutableStateOf(false) }
    var changesCode by remember { mutableStateOf(false) }
    var confirmsHide by remember { mutableStateOf(false) }
    val isFresh = rememberSaveable { mutableStateOf(true) }

    LifecycleResumeEffect(Unit) {
        // The first resume after entering Home is a visit; later ones come from other apps.
        model.appeared(isFresh.value)
        isFresh.value = false
        onPauseOrDispose { }
    }
    DisposableEffect(Unit) {
        onDispose {
            isFresh.value = true
            model.left()
        }
    }

    fun open(mode: AppMode, from: HomeEvents.Origin, period: SwipePeriod? = null) {
        haptics.play(DSHaptics.Pattern.Tap)
        model.opened(mode, from)
        navigator.openMode(mode, period)
    }

    val openSettings = {
        haptics.play(DSHaptics.Pattern.Tap)
        model.tapped(HomeEvents.Button.Settings)
        navigator.openSettings()
    }
    Box(Modifier.dsScreen()) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).statusBarsPadding().navigationBarsPadding()
                .padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs, bottom = DS.Space.xxl),
            Arrangement.spacedBy(DS.Space.grid),
        ) {
            Row(Modifier.dsAppear(0).padding(bottom = DS.Space.xxs), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) {
                    if (state.hasAccess) {
                        CleanupReadout(state.standing, openSettings)
                    } else {
                        DSText(stringResource(R.string.what_should_we_clean), DS.Type.title)
                    }
                }
                PremiumCorner(state.isPremium, state.hook) {
                    haptics.play(DSHaptics.Pattern.Tap)
                    model.premiumTapped()
                    navigator.openPaywall(PaywallSource.Home)
                }
                DSIconButton(DSGlyph.Gear, stringResource(R.string.settings), openSettings, size = DS.Size.iconBadge, ground = DS.Palette.surfaceMuted, iconSize = 20.dp)
            }
            val gift = state.gift
            AnimatedVisibility(gift != null, enter = fadeIn() + scaleIn(initialScale = 0.9f) + expandVertically(), exit = fadeOut() + shrinkVertically()) {
                if (gift != null) SwipeGiftCard(gift) { openedGift = model.openGift() }
            }
            AnimatedVisibility(
                state.advice.isVisible && !state.focusesGift, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically(),
            ) {
                RecommendationDeck(
                    state.advice, gift == null, state::pictures, { open(it.mode, HomeEvents.Origin.Recommendation, it.kind.period) },
                    model::step, model::skip, model::undoSkip, model::settleSkip,
                )
            }
            SwipeTiles(state) { open(it, HomeEvents.Origin.Tile) }
            Column(Modifier.dsAppear(3).clip(DS.Shape.l).background(DS.Palette.surfaceMuted)) {
                for (mode in ListModes) {
                    HomeModeRow(mode, state.figures[mode], state.highlight?.mode == mode) { open(mode, HomeEvents.Origin.Tile) }
                }
            }
            AnimatedVisibility(!state.isVaultHidden, enter = fadeIn() + scaleIn(initialScale = 0.88f) + expandVertically(), exit = fadeOut() + scaleOut(targetScale = 0.88f) + shrinkVertically()) {
                VaultHomeCard(state, {
                    haptics.play(DSHaptics.Pattern.Tap)
                    model.tapped(HomeEvents.Button.Vault)
                    navigator.openVault()
                }) { haptics.play(DSHaptics.Pattern.Save); vaultMenu = true }
            }
            // A game rather than a cleanup: on its own, below everything else.
            Box(Modifier.dsAppear(5).clip(DS.Shape.l).background(DS.Palette.surfaceMuted)) {
                HomeModeRow(AppMode.Tournament, null, false) { open(AppMode.Tournament, HomeEvents.Origin.Tile) }
            }
        }
        DSToastHost(toast, Modifier.statusBarsPadding())
        openedGift?.let { gift ->
            SwipeGiftReveal(gift, state.quota.limits, {
                model.giftClosed(true)
                openedGift = null
                open(AppMode.SwipePhotos, HomeEvents.Origin.Gift)
            }, { model.giftClosed(false); openedGift = null })
        }
    }

    if (vaultMenu) {
        VaultMenuSheet(state.isVaultSetUp, { vaultMenu = false }, { if (state.isVaultSetUp) changesCode = true else navigator.openVault() }) { confirmsHide = true }
    }
    val codeChanged = stringResource(R.string.vault_passcode_changed)
    if (changesCode) {
        VaultChangeCode(model.vaultLock) { isChanged ->
            changesCode = false
            if (isChanged) toast.show(DSToast(DSGlyph.Lock, codeChanged, Swatch.Vault))
        }
    }
    val hidden = stringResource(R.string.vault_hidden)
    val undo = stringResource(R.string.undo)
    if (confirmsHide) {
        VaultHideSheet(state.isVaultSetUp, { confirmsHide = false }) {
            scope.launch {
                // The sheet goes down first, so the card is seen folding away.
                delay(420)
                haptics.play(DSHaptics.Pattern.Save)
                model.setVaultHidden(true)
                // A change of mind right away needs no code: it was you a second ago.
                toast.show(DSToast(DSGlyph.EyeOff, hidden, Swatch.Vault, undo) { haptics.play(DSHaptics.Pattern.Undo); model.setVaultHidden(false) })
            }
        }
    }
    ReviewPromptHost(model, isCalm && state.gift == null && openedGift == null && !vaultMenu && !changesCode && !confirmsHide, toast)
}

private val ListModes = listOf(AppMode.SimilarPhotos, AppMode.JunkPhotos, AppMode.CompressVideos, AppMode.CompressPhotos, AppMode.LivePhotos)

/** The headline: “You can free up / 340 MB” while there's something to do, “All clean” after. */
@Composable
private fun CleanupReadout(standing: CleanupStanding?, onClick: () -> Unit) {
    val format = dsFormat
    Column(Modifier.dsPressable(standing != null, onClickLabel = stringResource(R.string.storage_and_app_settings), onClick = onClick)) {
        val isClean = standing?.isClean == true
        DSIconText(
            DSGlyph.ChevronRight,
            when {
                !isClean -> stringResource(R.string.you_can_free_up)
                standing.freed > 0 -> stringResource(R.string.freed, format.bytes(standing.freed))
                else -> stringResource(R.string.nothing_to_clean_up)
            },
            DS.Type.caption, color = DS.Palette.textSecondary, iconSize = 10.dp, isTrailing = true,
        )
        if (standing == null) {
            Box(Modifier.padding(vertical = 5.dp).size(132.dp, 30.dp).background(DS.Palette.surfaceMuted, DS.Shape.s))
        } else {
            DSFittingText(
                if (isClean) stringResource(R.string.all_clean) else format.bytes(CleanupStanding.rounded(standing.reclaimable)),
                DS.Type.display.copy(fontFeatureSettings = "tnum"),
            )
        }
    }
}

/** Free users' way to the paywall, or a quiet badge once Premium is on. */
@Composable
private fun PremiumCorner(isPremium: Boolean, hook: PremiumHook, onClick: () -> Unit) {
    val label = stringResource(if (isPremium) R.string.premium_is_active else R.string.opens_premium)
    val ink = if (isPremium) Swatch.Gold.ink else DS.Palette.textSecondary
    val twist = remember { Animatable(0f) }
    val reduceMotion = LocalReduceMotion.current
    LaunchedEffect(hook) {
        if (reduceMotion || isPremium) return@LaunchedEffect
        delay(250)
        for (angle in floatArrayOf(-18f, 14f, -6f)) twist.animateTo(angle, tween(145))
        twist.animateTo(0f, DS.Motion.springOf(0.3f, 0.6f))
    }
    Row(
        Modifier.then(if (isPremium) Modifier else Modifier.dsPressable(pressedScale = 0.94f, onClickLabel = label, onClick = onClick))
            .heightIn(min = DS.Size.iconBadge).background(if (isPremium) Swatch.Gold.soft else DS.Palette.surfaceMuted, CircleShape)
            .padding(start = 10.dp, end = DS.Space.s),
        Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
    ) {
        DSIcon(DSGlyph.Gem, Modifier.graphicsLayer { rotationZ = twist.value }, 17.dp, 0.1f, ink)
        AnimatedContent(hook.title, label = "hook", transitionSpec = { (slideInVertically { it } + fadeIn()) togetherWith (slideOutVertically { -it } + fadeOut()) }) {
            DSText(stringResource(if (isPremium) R.string.premium_3 else it), DS.Type.rounded(13), color = ink, maxLines = 1)
        }
    }
}

@Composable
private fun VaultHomeCard(state: HomeUiState, onClick: () -> Unit, onMenu: () -> Unit) {
    val menu = stringResource(R.string.change_passcode)
    Row(
        Modifier.fillMaxWidth().clip(DS.Shape.l).background(DS.Palette.surfaceMuted)
            .combinedClickable(onLongClickLabel = menu, onLongClick = onMenu, onClick = onClick).padding(horizontal = DS.Space.s, vertical = 10.dp),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        DSGlyphBadge(DSGlyph.Lock, swatch = Swatch.Vault)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSText(stringResource(R.string.vault), DS.Type.headline)
            DSText(
                if (state.isVaultSetUp && state.vaultCount > 0) pluralStringResource(R.plurals.files_under_lock, state.vaultCount, state.vaultCount)
                else stringResource(R.string.private_photos_behind_a_passcode),
                DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1,
            )
        }
        DSIcon(DSGlyph.ChevronRight, size = 13.dp, weight = 0.15f, color = DS.Palette.textTertiary)
    }
}

/** The long press on the vault: its code, and off Home until it's switched back on in Settings. */
@Composable
private fun VaultMenuSheet(isSetUp: Boolean, onDismiss: () -> Unit, onChangeCode: () -> Unit, onHide: () -> Unit) {
    DSSheet(onDismiss) {
        Column(Modifier.padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.m)) {
            MenuRow(
                DSGlyph.Lock, stringResource(if (isSetUp) R.string.change_passcode else R.string.create_a_passcode_2),
                stringResource(if (isSetUp) R.string.requires_your_current_passcode else R.string.text_4_digits_to_open_your),
            ) { onDismiss(); onChangeCode() }
            MenuRow(DSGlyph.EyeOff, stringResource(R.string.hide_vault), stringResource(R.string.you_can_bring_it_back_in)) { onDismiss(); onHide() }
        }
    }
}

@Composable
private fun MenuRow(glyph: DSGlyph, title: String, detail: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(DS.Shape.m).dsRowClick(onClick = onClick).padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        DSGlyphBadge(glyph, swatch = Swatch.Vault, size = 40.dp)
        Column {
            DSText(title, DS.Type.headline)
            DSText(detail, DS.Type.caption, color = DS.Palette.textSecondary)
        }
    }
}
