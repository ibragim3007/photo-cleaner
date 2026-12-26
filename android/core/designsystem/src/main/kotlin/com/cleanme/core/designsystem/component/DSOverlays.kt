package com.cleanme.core.designsystem.component

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import kotlinx.coroutines.delay

// Bars

/** The top bar of a pushed screen: back, a centered title, actions. */
@Composable
fun DSTopBar(
    title: String,
    onBack: (() -> Unit)?,
    modifier: Modifier = Modifier,
    backGlyph: DSGlyph = DSGlyph.ChevronLeft,
    titleContent: (@Composable () -> Unit)? = null,
    actions: @Composable RowScope.() -> Unit = {},
) {
    Box(modifier.fillMaxWidth().statusBarsPadding().height(52.dp).padding(horizontal = DS.Space.xs)) {
        if (onBack != null) {
            DSIconButton(backGlyph, stringResource(R.string.back), onBack, Modifier.align(Alignment.CenterStart), iconSize = 22.dp)
        }
        Box(Modifier.align(Alignment.Center).padding(horizontal = 56.dp).semantics { heading() }) {
            if (titleContent != null) titleContent() else DSText(title, DS.Type.headline, maxLines = 1, align = TextAlign.Center)
        }
        Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically, content = actions)
    }
}

/** Bottom actions on a solid ground: the content fades out just above them. */
@Composable
fun DSBottomBar(modifier: Modifier = Modifier, spacing: Dp = DS.Space.xs, content: @Composable ColumnScope.() -> Unit) {
    val ground = DS.Palette.background
    Column(modifier.fillMaxWidth()) {
        Spacer(Modifier.fillMaxWidth().height(DS.Space.xl).background(Brush.verticalGradient(listOf(ground.copy(alpha = 0f), ground))))
        Column(
            Modifier.fillMaxWidth().background(ground).navigationBarsPadding()
                .padding(start = DS.Space.screen, end = DS.Space.screen, bottom = DS.Space.xs),
            Arrangement.spacedBy(spacing),
            Alignment.CenterHorizontally,
            content,
        )
    }
}

// Action menu

data class DSMenuItem(
    val title: String,
    val glyph: DSGlyph,
    val swatch: Swatch = Swatch.Ocean,
    /** A small red count at the row's end. */
    val count: Int = 0,
    val isDestructive: Boolean = false,
    val enabled: Boolean = true,
    /** Starts a new group: a thin rule above the row. */
    val startsGroup: Boolean = false,
    val onClick: () -> Unit,
)

/** The “…” toolbar button: three hand-drawn dots that turn upright while the menu is open. */
@Composable
fun DSMoreButton(isOpen: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, isBusy: Boolean = false, hasBadge: Boolean = false) {
    val haptics = LocalHaptics.current
    val turn by animateFloatAsState(if (isOpen) 90f else 0f, DS.Motion.press(), label = "more")
    val label = stringResource(R.string.more_2)
    Box(
        modifier.size(44.dp).semantics { contentDescription = label }.dsPressable(pressedScale = 0.9f) {
            haptics.play(DSHaptics.Pattern.Tap)
            onClick()
        },
        Alignment.Center,
    ) {
        if (isBusy) DSSpinner() else DSIcon(DSGlyph.More, Modifier.graphicsLayer { rotationZ = turn }, 20.dp, 0.13f)
        AnimatedVisibility(hasBadge && !isBusy, Modifier.align(Alignment.TopEnd).offset((-5).dp, 7.dp), scaleIn() + fadeIn(), scaleOut() + fadeOut()) {
            DSDot(Swatch.Delete.fill, size = 9.dp)
        }
    }
}

/** The open panel under the toolbar's “…”, over a scrim that closes it. Put it last in a full-screen Box. */
@Composable
fun DSActionMenu(isOpen: Boolean, onDismiss: () -> Unit, items: List<DSMenuItem>, modifier: Modifier = Modifier, width: Dp = 272.dp) {
    val close = stringResource(R.string.close)
    Box(modifier.fillMaxSize()) {
        AnimatedVisibility(isOpen, enter = fadeIn(), exit = fadeOut()) {
            Box(Modifier.fillMaxSize().background(DS.Palette.scrim).semantics { contentDescription = close }.clickable(null, null, onClick = onDismiss))
        }
        AnimatedVisibility(
            isOpen,
            Modifier.align(Alignment.TopEnd).statusBarsPadding().padding(top = 52.dp, end = DS.Space.s),
            enter = fadeIn() + scaleIn(DS.Motion.standard(), 0.88f, TransformOrigin(1f, 0f)),
            exit = fadeOut() + scaleOut(DS.Motion.standard(), 0.88f, TransformOrigin(1f, 0f)),
        ) {
            Column(
                Modifier.width(width).clip(DS.Shape.l).background(DS.Palette.surface)
                    .border(1.dp, DS.Palette.stroke, DS.Shape.l).padding(DS.Space.xs),
                Arrangement.spacedBy(2.dp),
            ) {
                for (item in items) {
                    if (item.startsGroup) {
                        Box(Modifier.padding(DS.Space.xs, DS.Space.xxs).fillMaxWidth().height(1.dp).background(DS.Palette.hairline))
                    }
                    MenuRow(item, onDismiss)
                }
            }
        }
    }
}

@Composable
private fun MenuRow(item: DSMenuItem, onDismiss: () -> Unit) {
    Row(
        Modifier
            .graphicsLayer { alpha = if (item.enabled) 1f else DS.Alpha.disabled }
            .clip(DS.Shape.m)
            .fillMaxWidth()
            .dsRowClick(item.enabled) {
                onDismiss()
                item.onClick()
            }
            .heightIn(min = 44.dp)
            .padding(horizontal = 6.dp, vertical = 5.dp),
        Arrangement.spacedBy(DS.Space.s),
        Alignment.CenterVertically,
    ) {
        Box(Modifier.size(34.dp).background(item.swatch.soft, DS.Shape.of(11.dp)), Alignment.Center) {
            DSIcon(item.glyph, size = 18.dp, weight = 0.1f, color = item.swatch.ink)
        }
        DSFittingText(
            item.title, DS.Type.rounded(16, FontWeight.SemiBold), Modifier.weight(1f),
            if (item.isDestructive) Swatch.Delete.ink else DS.Palette.textPrimary, minScale = 0.8f,
        )
        if (item.count > 0) DSCountBadge(item.count)
    }
}

@Composable
fun DSCountBadge(count: Int, modifier: Modifier = Modifier, swatch: Swatch = Swatch.Delete) {
    Box(
        modifier.widthIn(min = 26.dp).heightIn(min = 24.dp).background(swatch.fill, CircleShape).padding(horizontal = 8.dp),
        Alignment.Center,
    ) { DSText(count.toString(), DS.Type.rounded(14, digits = true), color = swatch.onFill, maxLines = 1) }
}

// Toast

/**
 * A short confirmation banner. Banners with the same [key] replace each other in place, which keeps
 * rapid repeats (swipe after swipe) calm.
 */
data class DSToast(
    val glyph: DSGlyph,
    val text: String,
    val swatch: Swatch = Swatch.Ocean,
    val actionTitle: String? = null,
    val key: String? = null,
    val onAction: (() -> Unit)? = null,
) {
    /** A banner with a button stays a beat longer, so there's time to reach it. */
    val durationMs: Long get() = if (actionTitle == null) 2200 else 3000
}

/** Holds the banner on screen. One per screen; the newest message wins. */
@Stable
class DSToastState {
    var current by mutableStateOf<DSToast?>(null)
        private set
    internal var serial by mutableStateOf(0)
        private set

    fun show(toast: DSToast) {
        serial++
        current = toast
    }

    fun dismiss() {
        current = null
    }
}

@Composable
fun rememberToastState() = remember { DSToastState() }

@Composable
fun DSToastHost(state: DSToastState, modifier: Modifier = Modifier, topPadding: Dp = DS.Space.xs) {
    val toast = state.current
    LaunchedEffect(state.serial) {
        delay((state.current ?: return@LaunchedEffect).durationMs)
        state.dismiss()
    }
    AnimatedContent(
        toast,
        modifier.fillMaxWidth().statusBarsPadding().padding(top = topPadding),
        transitionSpec = {
            (slideInVertically { -it } + fadeIn()) togetherWith (slideOutVertically { -it } + fadeOut())
        },
        contentAlignment = Alignment.TopCenter,
        label = "toast",
        contentKey = { it?.key ?: it },
    ) { message ->
        if (message == null) Spacer(Modifier.fillMaxWidth()) else {
            Box(Modifier.fillMaxWidth(), Alignment.Center) { ToastBanner(message, state::dismiss) }
        }
    }
}

@Composable
private fun ToastBanner(toast: DSToast, onDismiss: () -> Unit) {
    val haptics = LocalHaptics.current
    Row(
        Modifier
            .padding(horizontal = DS.Space.screen)
            .semantics { liveRegion = LiveRegionMode.Polite }
            .pointerInput(toast) { detectVerticalDragGestures { _, dy -> if (dy < -6) onDismiss() } }
            .clip(CircleShape)
            .background(DS.Palette.surface)
            .border(1.dp, DS.Palette.stroke, CircleShape)
            .padding(start = DS.Space.xs, end = DS.Space.m)
            .heightIn(min = 44.dp),
        Arrangement.spacedBy(DS.Space.s),
        Alignment.CenterVertically,
    ) {
        Box(Modifier.size(28.dp).background(toast.swatch.fill, CircleShape), Alignment.Center) {
            DSIcon(toast.glyph, size = 14.dp, weight = 0.15f, color = toast.swatch.onFill)
        }
        DSFittingText(toast.text, DS.Type.callout.copy(fontWeight = FontWeight.SemiBold), Modifier.weight(1f, fill = false), minScale = 0.8f, maxLines = 2)
        if (toast.actionTitle != null) {
            Box(Modifier.width(1.dp).height(16.dp).background(DS.Palette.hairline))
            DSText(
                toast.actionTitle, DS.Type.rounded(15, FontWeight.SemiBold),
                Modifier.dsPressable {
                    haptics.play(DSHaptics.Pattern.Tap)
                    onDismiss()
                    toast.onAction?.invoke()
                }.padding(vertical = DS.Space.s),
                color = toast.swatch.ink, maxLines = 1,
            )
        }
    }
}

// Sheets and dialogs

/** A bottom sheet as tall as its content. */
@Composable
fun DSSheet(onDismiss: () -> Unit, modifier: Modifier = Modifier, isDismissable: Boolean = true, content: @Composable ColumnScope.() -> Unit) {
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = { isDismissable || it != androidx.compose.material3.SheetValue.Hidden })
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        modifier = modifier.statusBarsPadding(),
        sheetState = state,
        shape = androidx.compose.foundation.shape.RoundedCornerShape(topStart = DS.Radius.xl, topEnd = DS.Radius.xl),
        containerColor = DS.Palette.sheet,
        contentColor = DS.Palette.textPrimary,
        scrimColor = DS.Palette.scrim,
        dragHandle = {
            Box(Modifier.padding(top = DS.Space.xs, bottom = DS.Space.xxs).size(36.dp, 5.dp).background(DS.Palette.stroke, CircleShape))
        },
        content = content,
    )
}

/** A confirmation: title, message, a main button and a quiet way out. */
@Composable
fun DSConfirmDialog(
    title: String,
    message: String,
    confirm: String,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
    swatch: Swatch = Swatch.Delete,
    dismiss: String = stringResource(R.string.cancel),
) {
    Dialog(onDismiss) {
        Column(
            Modifier.fillMaxWidth().clip(DS.Shape.xl).background(DS.Palette.sheet).padding(DS.Space.l),
            Arrangement.spacedBy(DS.Space.xs),
            Alignment.CenterHorizontally,
        ) {
            DSText(title, DS.Type.cardTitle, align = TextAlign.Center)
            DSText(message, DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
            Spacer(Modifier.height(DS.Space.xs))
            DSPrimaryButton(confirm, { onDismiss(); onConfirm() }, swatch = swatch)
            DSPlainButton(dismiss, onDismiss)
        }
    }
}

/** A full-screen cover over the current screen: a viewer, a celebration. */
@Composable
fun DSCover(onDismiss: () -> Unit, isDismissable: Boolean = true, content: @Composable () -> Unit) {
    Dialog(
        onDismiss,
        DialogProperties(
            dismissOnBackPress = isDismissable, dismissOnClickOutside = false,
            usePlatformDefaultWidth = false, decorFitsSystemWindows = false,
        ),
    ) {
        val view = androidx.compose.ui.platform.LocalView.current
        val lightBars = !com.cleanme.core.designsystem.LocalDarkTheme.current
        LaunchedEffect(view, lightBars) {
            val window = (view.parent as? androidx.compose.ui.window.DialogWindowProvider)?.window ?: return@LaunchedEffect
            window.setDimAmount(0f)
            window.setLayout(android.view.ViewGroup.LayoutParams.MATCH_PARENT, android.view.ViewGroup.LayoutParams.MATCH_PARENT)
            androidx.core.view.WindowCompat.getInsetsController(window, view).run {
                isAppearanceLightStatusBars = lightBars
                isAppearanceLightNavigationBars = lightBars
            }
        }
        Box(Modifier.fillMaxSize()) { content() }
    }
}

/** White glyph on a scrim disc: a control on top of a photo. */
@Composable
fun DSPhotoButton(glyph: DSGlyph, label: String, onClick: () -> Unit, modifier: Modifier = Modifier, size: Dp = 36.dp) {
    DSIconButton(glyph, label, onClick, modifier, size, Color.Black.copy(alpha = 0.45f), Color.White, size * 0.46f)
}
