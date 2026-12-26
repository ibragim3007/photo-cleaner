package com.cleanme.core.vault.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPageDots
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToggle
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import com.cleanme.core.vault.VaultLock
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Three steps on one full screen: the current code, a new one, and the new one again. */
@Composable
fun VaultChangeCode(lock: VaultLock, onClose: (isChanged: Boolean) -> Unit) {
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableIntStateOf(0) }
    var firstCode by remember { mutableStateOf("") }
    var isMismatch by remember { mutableStateOf(false) }
    CodeCover({ onClose(false) }) {
        VaultEmblem(64.dp, isOpen = step > 0)
        DSPageDots(3, step, Modifier.padding(vertical = DS.Space.m), Swatch.Vault.ink)
        AnimatedContent(
            step, label = "step",
            transitionSpec = { (slideInHorizontally { it / 3 } + fadeIn()) togetherWith (slideOutHorizontally { -it / 3 } + fadeOut()) },
        ) { shown ->
            if (shown == 0) {
                VaultCodeCheck(lock, stringResource(R.string.current_passcode), prompt = stringResource(R.string.first_enter_your_current_passcode)) {
                    scope.launch { delay(360); step = 1 }
                }
            } else {
                VaultCodeEntry(
                    stringResource(if (shown == 1) R.string.new_passcode else R.string.repeat_the_new_passcode),
                    stringResource(
                        if (isMismatch) R.string.passcodes_didnt_match_create_one_again
                        else if (shown == 1) R.string.text_4_digits_your_old_one else R.string.just_to_be_sure,
                    ),
                    isError = isMismatch,
                ) { code ->
                    when {
                        shown == 1 -> {
                            firstCode = code
                            isMismatch = false
                            step = 2
                            CodeFeedback.Next
                        }
                        code != firstCode -> {
                            isMismatch = true
                            scope.launch { delay(450); step = 1 }
                            CodeFeedback.Reject
                        }
                        else -> {
                            lock.changeCode(code)
                            haptics.play(DSHaptics.Pattern.Save)
                            scope.launch { delay(450); onClose(true) }
                            CodeFeedback.Accept
                        }
                    }
                }
            }
        }
    }
}

/** The code or a fingerprint before the vault shows up on Home again. */
@Composable
fun VaultReveal(lock: VaultLock, onClose: (isRevealed: Boolean) -> Unit) {
    val scope = rememberCoroutineScope()
    var isOpen by remember { mutableStateOf(false) }
    CodeCover({ onClose(false) }) {
        VaultEmblem(64.dp, Modifier.padding(bottom = DS.Space.xl), isOpen)
        VaultCodeCheck(lock, stringResource(R.string.bring_back_vault), prompt = stringResource(R.string.enter_your_passcode_and_the_vault)) {
            isOpen = true
            // The dots go green and the shackle springs open before the screen leaves.
            scope.launch { delay(520); onClose(true) }
        }
    }
}

@Composable
private fun CodeCover(onClose: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val haptics = LocalHaptics.current
    DSCover(onClose) {
        Column(
            Modifier.dsScreen().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.screen, vertical = DS.Space.s),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            DSIconButton(
                DSGlyph.Cross, stringResource(R.string.close), { haptics.play(DSHaptics.Pattern.Tap); onClose() }, Modifier.align(Alignment.Start),
                ground = DS.Palette.surfaceMuted,
            )
            Spacer(Modifier.weight(1f))
            content()
            Spacer(Modifier.weight(1f))
        }
    }
}

/** “Hide Vault?”: what disappears, that nothing inside is lost, and exactly how to get it back. */
@Composable
fun VaultHideSheet(needsCode: Boolean, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    DSSheet(onDismiss) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = DS.Space.xl).padding(bottom = DS.Space.m),
            Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally,
        ) {
            Box {
                VaultEmblem(72.dp)
                Box(
                    Modifier.align(Alignment.BottomEnd).offset(8.dp, 8.dp).size(30.dp).background(DS.Palette.surface, CircleShape)
                        .border(1.dp, DS.Palette.hairline, CircleShape),
                    Alignment.Center,
                ) { DSIcon(DSGlyph.EyeOff, size = 16.dp, weight = 0.12f, color = Swatch.Vault.ink) }
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                DSText(stringResource(R.string.hide_vault_2), DS.Type.title)
                DSText(
                    stringResource(R.string.the_card_leaves_the_home_screen),
                    DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center,
                )
            }
            VaultReturnGuide(needsCode)
            DSPrimaryButton(stringResource(R.string.hide), { onDismiss(); onConfirm() }, swatch = Swatch.Vault)
            DSPlainButton(stringResource(R.string.cancel), onDismiss)
        }
    }
}

/** A small copy of the settings row whose switch flips on by itself: shows where the way back is. */
@Composable
fun VaultReturnGuide(needsCode: Boolean, modifier: Modifier = Modifier) {
    var isOn by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(900); isOn = true }
    Column(modifier.fillMaxWidth().background(DS.Palette.background, DS.Shape.l).padding(DS.Space.m), Arrangement.spacedBy(DS.Space.s)) {
        DSIconText(DSGlyph.Gear, stringResource(R.string.how_to_bring_it_back_settings), DS.Type.caption, color = DS.Palette.textSecondary, gap = 6.dp)
        Row(
            Modifier.fillMaxWidth().dsSurface(DS.Radius.m).padding(horizontal = DS.Space.s, vertical = DS.Space.xs),
            Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
        ) {
            DSGlyphBadge(DSGlyph.Lock, swatch = Swatch.Vault, size = 32.dp)
            DSText(stringResource(R.string.vault_on_home_screen), DS.Type.body, Modifier.weight(1f))
            DSToggle(isOn, {}, Modifier.clearAndSetSemantics { }, Swatch.Vault, enabled = true)
        }
        if (needsCode) {
            DSIconText(DSGlyph.Lock, stringResource(R.string.turn_it_on_and_enter_your), DS.Type.caption, color = DS.Palette.textSecondary, gap = 6.dp)
        }
    }
}
