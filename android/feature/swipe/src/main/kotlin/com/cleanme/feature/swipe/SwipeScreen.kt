package com.cleanme.feature.swipe

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.album.AlbumChoice
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSActionMenu
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSMenuItem
import com.cleanme.core.designsystem.component.DSMoreButton
import com.cleanme.core.designsystem.component.DSPhotoButton
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.media.uri
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.model.SwipeAction
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.model.SwipeGift
import com.cleanme.core.resources.R
import com.cleanme.core.ui.AppNavigator
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.LocalVaultHidden
import com.cleanme.core.ui.album.AlbumPickerHost
import com.cleanme.core.ui.album.rememberAlbumPicker
import com.cleanme.core.ui.cleanup.DeletionDone
import com.cleanme.core.ui.deck.SwipeCard
import com.cleanme.core.ui.deck.SwipeCountHeader
import com.cleanme.core.ui.deck.SwipeDeck
import com.cleanme.core.ui.deck.SwipeDeckStyle
import com.cleanme.core.ui.deck.SwipeTrashButton
import com.cleanme.core.ui.deck.rememberSwipeDeckState
import com.cleanme.core.ui.gift.CompressGiftReveal
import com.cleanme.core.ui.gift.SwipeGiftReveal
import com.cleanme.core.ui.media.PhotoAccessGate
import com.cleanme.core.ui.media.rememberMediaSharer
import com.cleanme.core.ui.premium.rememberProGate
import com.cleanme.core.ui.video.VideoSurface
import com.cleanme.core.ui.video.VideoTimeline
import com.cleanme.core.ui.video.rememberVideoPlayer
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Photo or video swiping. [period]: the deck to open with; `null` for the one picked last time. */
@Composable
fun SwipeScreen(kind: MediaKind, period: SwipePeriod? = null) {
    val message = stringResource(if (kind == MediaKind.Photo) R.string.allow_access_in_settings_to_start else R.string.allow_access_to_your_library_in_settings)
    PhotoAccessGate(message, if (kind == MediaKind.Photo) Swatch.Ocean else Swatch.Sunset, Modifier.background(DS.Palette.background)) {
        SwipeContent(kind, period, onTourFinish = null)
    }
}

/** The try-out inside onboarding: a few cards of the user's own photos, then their cleanup. */
@Composable
fun SwipeTourScreen(onFinish: () -> Unit) = SwipeContent(MediaKind.Photo, null, onFinish)

/** What the user put on top of the deck, one at a time. */
private enum class Panel { None, Menu, Periods }

@Composable
private fun SwipeContent(kind: MediaKind, period: SwipePeriod?, onTourFinish: (() -> Unit)?) {
    val isTour = onTourFinish != null
    val model = hiltViewModel<SwipeViewModel, SwipeViewModel.Factory>(key = "swipe-$kind-$isTour") { it.create(kind, period, isTour) }
    val state by model.state.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    var showsMarked by rememberSaveable { mutableStateOf(false) }
    model.onOpenAlbum = navigator::openAlbum
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { model.onResume() }
    // A new day brings a new portion, even with the screen left open overnight.
    LaunchedEffect(state.quota.ledger.day) {
        delay((model.renewsAt().toEpochMilli() - System.currentTimeMillis()).coerceAtLeast(0) + 1000)
        model.onResume()
    }
    BackHandler(showsMarked) { showsMarked = false }
    AnimatedContent(
        showsMarked, Modifier.fillMaxSize().background(DS.Palette.background),
        transitionSpec = {
            val side = if (targetState) 1 else -1
            (slideInHorizontally { it * side } + fadeIn()) togetherWith (slideOutHorizontally { -it / 3 * side } + fadeOut())
        }, label = "marked",
    ) { isMarked ->
        if (isMarked) MarkedScreen(model, state, { compress(model, kind, navigator) }) { showsMarked = false } else SwipeDeckScreen(model, state, onTourFinish) { showsMarked = true }
    }
}

@Composable
private fun SwipeDeckScreen(model: SwipeViewModel, state: SwipeUiState, onTourFinish: (() -> Unit)?, onOpenMarked: () -> Unit) {
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val kind = state.kind
    val isPhoto = kind == MediaKind.Photo
    val mode = if (isPhoto) AppMode.SwipePhotos else AppMode.SwipeVideos
    val deck = rememberSwipeDeckState()
    val picker = rememberAlbumPicker()
    val sharer = rememberMediaSharer()
    val picked = remember { mutableStateMapOf<Long, AlbumChoice>() }
    val gestures by model.gestures.map.collectAsStateWithLifecycle()
    val guide = rememberSwipeGuide(kind, isEligible = !state.isLoading && state.hasCard && onTourFinish == null || onTourFinish != null && state.hasCard)
    var panel by remember { mutableStateOf(Panel.None) }
    var confirmsReset by remember { mutableStateOf(false) }
    var openedGift by remember { mutableStateOf<SwipeGift?>(null) }

    val choosePeriod: (SwipePeriod) -> Unit = { chosen ->
        panel = Panel.None
        if (model.isAvailable(chosen)) {
            haptics.play(DSHaptics.Pattern.Deal)
            // Let the panel fold away before the new pile is dealt.
            scope.launch { delay(160); model.select(chosen) }
        } else {
            navigator.openPaywall(PaywallSource.Period, model.locked(chosen))
        }
    }
    var cleaned by rememberSaveable { mutableStateOf<Pair<Int, Long>?>(null) }
    var showsCompressGift by remember { mutableStateOf(false) }
    val gate = rememberProGate(PaywallSource.VideoDelete)
    val trashed = stringResource(R.string.photos_are_in_trash)
    val open = stringResource(R.string.open)
    val clean = {
        model.clean { count, bytes ->
            haptics.play(DSHaptics.Pattern.Delete)
            // With the prize waiting “Deleted” opens, “Open the Gift” in place of “Continue”.
            if (model.compressGift.isReady.value) cleaned = count to bytes
            else model.toast.show(DSToast(DSGlyph.Trash, trashed, Swatch.Grape, open) { model.openGallery() })
        }
    }
    val actions = StageActions({ if (isPhoto) clean() else gate(PaywallSubject.of(state.session.deleteQueue)) { clean() } }, { compress(model, kind, navigator) }, onOpenMarked)

    Box(Modifier.fillMaxSize().background(DS.Palette.background)) {
        Column(Modifier.fillMaxSize()) {
            DSTopBar(
                "", if (onTourFinish == null) navigator::back else null,
                titleContent = {
                    val tour = state.tour
                    when {
                        tour != null -> if (state.hasCard) SwipeCountHeader(tour.used, minOf(tour.limit, tour.used + state.session.items.size - state.session.index), mode)
                        isPhoto -> PeriodButton(state.period, panel == Panel.Periods) {
                            haptics.play(DSHaptics.Pattern.Tap)
                            panel = if (panel == Panel.Periods) Panel.None else Panel.Periods
                            model.refreshCatalog()
                        }
                        else -> DSText(stringResource(R.string.all_videos), DS.Type.headline)
                    }
                },
            ) {
                if (state.hasCard) {
                    DSMoreButton(panel == Panel.Menu, { panel = if (panel == Panel.Menu) Panel.None else Panel.Menu }, isBusy = deck.isBusy)
                } else if (state.tour == null) {
                    if (state.session.canUndo) {
                        DSIconButton(DSGlyph.Undo, stringResource(R.string.undo_last), { haptics.play(DSHaptics.Pattern.Undo); model.undo() }, ink = DS.Palette.textSecondary)
                    }
                    if (state.hasProgress && !state.isLoading) {
                        DSIconButton(DSGlyph.Restart, stringResource(R.string.start_over_2), { confirmsReset = true }, ink = DS.Palette.textSecondary)
                    }
                }
            }
            if (state.hasCard && state.tour == null) DailyProgress(state, model.compressGift)
            AnimatedContent(
                stage(state), Modifier.weight(1f), label = "stage",
                transitionSpec = { (fadeIn() + scaleIn(DS.Motion.standard(), 0.95f)) togetherWith fadeOut() },
                contentKey = { it.name + if (it == Stage.Deck) state.period.toString() else "" },
            ) { stage ->
                when (stage) {
                    Stage.Loading -> Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner() }
                    Stage.Empty -> Box(Modifier.fillMaxSize(), Alignment.Center) {
                        DSEmptyState(
                            DSGlyph.Video, stringResource(R.string.no_videos), stringResource(R.string.when_videos_show_up_in_your_library),
                            swatch = Swatch.Sunset,
                        )
                    }
                    Stage.Deck -> {
                        val format = dsFormat
                        SwipeDeck(
                            cards = state.pile.map { SwipeCard(it, format.shortDate(it.takenAt), model.subtitle(it)) },
                            style = (if (isPhoto) SwipeDeckStyle.Photos else SwipeDeckStyle.Videos).customized(gestures),
                            onSwipe = { card, intent -> model.swipe(card.item, intent, if (intent == SwipeDirection.Up) picked.remove(card.id) else null) },
                            state = deck,
                            canUndo = state.session.canUndo,
                            onUndo = model::undo,
                            caption = if (isPhoto) null else { card, intent -> videoCaption(model, card.item, intent, format) },
                            confirms = mapOf(
                                SwipeAction.Moments to { card -> picker.pick(card.item)?.also { picked[card.id] = it } != null },
                                SwipeAction.Share to { card -> sharer.share(card.item) },
                            ),
                            onHide = { model.hide(it.item) },
                            isDealHeld = guide.isUp,
                            trailing = { SwipeTrashButton(state.session.deleteQueue.size, state.session.compressQueue.size, onOpenMarked) },
                            media = { card, isTop -> if (!isPhoto) VideoCardMedia(card.item, isTop, state.isMuted, model::toggleMute) },
                        )
                    }
                    Stage.Tour -> TourFinish(model, state, actions) { onTourFinish?.invoke() }
                    Stage.Gift -> GiftWaiting(state, actions) { openedGift = model.openGift() }
                    Stage.DailyDone -> DailyDone(state, model.compressGift, model::renewsAt, actions) {
                        if (model.compressGift.open()) showsCompressGift = true
                    }
                    Stage.Done -> PeriodDone(state, actions, choosePeriod, { panel = Panel.Periods }) { confirmsReset = true }
                }
            }
        }
        PeriodPanelLayer(panel == Panel.Periods, state, { panel = Panel.None }, choosePeriod)
        DSActionMenu(panel == Panel.Menu, { panel = Panel.None }, menu(state, deck::hide, {
            state.pile.firstOrNull()?.let { scope.launch { sharer.share(it) } }
        }, navigator::openSwipeGestures) { confirmsReset = true })
        DSToastHost(model.toast)
        openedGift?.let { gift ->
            SwipeGiftReveal(gift, state.quota.limits, { model.giftClosed(true); openedGift = null }, { model.giftClosed(false); openedGift = null })
        }
        guide.Content()
    }
    AlbumPickerHost(picker)
    if (confirmsReset) ResetSheet(state, { confirmsReset = false }) { haptics.play(DSHaptics.Pattern.Deal); model.reset() }
    BackHandler(panel != Panel.None) { panel = Panel.None }
    cleaned?.let { (count, bytes) -> DSCover({ cleaned = null }) { DeletionDone(count, bytes, kind = kind) { cleaned = null } } }
    if (showsCompressGift) {
        DSCover({ showsCompressGift = false }) {
            CompressGiftReveal({ showsCompressGift = false; navigator.switchMode(AppMode.CompressVideos) }, { showsCompressGift = false })
        }
    }
}

private fun compress(model: SwipeViewModel, kind: MediaKind, navigator: AppNavigator) {
    model.handOverToCompression()
    if (kind == MediaKind.Photo) navigator.openPhotoCompression() else navigator.openVideoCompression()
}

private enum class Stage { Loading, Empty, Deck, Tour, Gift, DailyDone, Done }

private fun stage(state: SwipeUiState): Stage = when {
    state.isLoading -> Stage.Loading
    state.hasCard -> Stage.Deck
    state.tour != null -> Stage.Tour
    state.isLibraryEmpty && state.kind == MediaKind.Video -> Stage.Empty
    state.session.hasMore && state.quota.canCollectGift -> Stage.Gift
    state.session.hasMore -> Stage.DailyDone
    else -> Stage.Done
}

/** The “…” panel: vault, sharing, the swipe layout, starting over. */
@Composable
private fun menu(state: SwipeUiState, onHide: () -> Unit, onShare: () -> Unit, onCustomize: () -> Unit, onReset: () -> Unit): List<DSMenuItem> = buildList {
    if (!LocalVaultHidden.current) add(DSMenuItem(stringResource(R.string.hide_in_vault), DSGlyph.Lock, Swatch.Vault, onClick = onHide))
    add(DSMenuItem(stringResource(R.string.share_2), DSGlyph.Share, onClick = onShare))
    if (state.tour == null) {
        add(DSMenuItem(stringResource(R.string.customize_swipes), DSGlyph.Gear, Swatch.Grape, onClick = onCustomize))
        if (state.hasProgress) {
            add(DSMenuItem(stringResource(R.string.start_over), DSGlyph.Restart, Swatch.Delete, isDestructive = true, startsGroup = true, onClick = onReset))
        }
    }
}

/** Line under each action button of a video: what the action frees. */
private fun videoCaption(model: SwipeViewModel, item: MediaItem, intent: SwipeDirection, format: com.cleanme.core.resources.DSFormat): String? = when (intent) {
    SwipeDirection.Left -> "−${format.bytes(item.bytes)}"
    SwipeDirection.Down -> model.estimatedSaving(item).takeIf { it > 0 }?.let { "≈ −${format.bytes(it)}" } ?: "≈ 0"
    else -> null
}

/** The video playing right on its card: tap to pause, a timeline along the bottom, a sound button. */
@Composable
internal fun BoxScope.VideoCardMedia(item: MediaItem, isTop: Boolean, isMuted: Boolean, onToggleMute: () -> Unit) {
    val haptics = LocalHaptics.current
    if (isTop) {
        val player = rememberVideoPlayer(item.uri, isActive = true, isMuted = isMuted)
        VideoSurface(player, Modifier.fillMaxSize())
        Box(
            Modifier.fillMaxSize().pointerInput(player) {
                detectTapGestures {
                    haptics.play(DSHaptics.Pattern.Tap)
                    player.toggle()
                }
            },
        )
        AnimatedVisibility(player.isReady && !player.isPlaying, Modifier.align(Alignment.Center), scaleIn() + fadeIn(), scaleOut() + fadeOut()) {
            DSPhotoButton(DSGlyph.PlayFill, stringResource(R.string.play), player::toggle, size = 72.dp)
        }
        VideoTimeline(player, Modifier.align(Alignment.BottomCenter).padding(horizontal = DS.Space.l).padding(bottom = 36.dp))
    }
    DSPhotoButton(
        if (isMuted) DSGlyph.SoundOff else DSGlyph.SoundOn, stringResource(if (isMuted) R.string.unmute else R.string.mute),
        { haptics.play(DSHaptics.Pattern.Tap); onToggleMute() }, Modifier.align(Alignment.TopEnd).padding(DS.Space.xs),
    )
}

/** The period panel over a scrim, dropping from the title. */
@Composable
private fun BoxScope.PeriodPanelLayer(isOpen: Boolean, state: SwipeUiState, onClose: () -> Unit, onSelect: (SwipePeriod) -> Unit) {
    AnimatedVisibility(isOpen, enter = fadeIn(), exit = fadeOut()) {
        Box(Modifier.fillMaxSize().background(DS.Palette.scrim).clickable(null, null, onClick = onClose))
    }
    AnimatedVisibility(
        isOpen, Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 56.dp, start = DS.Space.s, end = DS.Space.s),
        fadeIn() + scaleIn(DS.Motion.springOf(0.42f, 0.82f), 0.86f, TransformOrigin(0.5f, 0f)), fadeOut() + scaleOut(targetScale = 0.92f, transformOrigin = TransformOrigin(0.5f, 0f)),
    ) { PeriodPanel(state, onSelect) }
}
