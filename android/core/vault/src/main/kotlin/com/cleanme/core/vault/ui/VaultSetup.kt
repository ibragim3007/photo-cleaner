package com.cleanme.core.vault.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.resources.R
import com.cleanme.core.vault.VaultBiometrics
import com.cleanme.core.vault.VaultLock
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private enum class SetupStep { Intro, Create, Confirm, Biometrics }

/** First visit: what the vault does, a 4-digit code (twice), then the fingerprint. */
@Composable
fun VaultSetup(lock: VaultLock, message: String? = null, onFinish: (isDone: Boolean) -> Unit) {
    val context = LocalContext.current
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf(SetupStep.Intro) }
    var firstCode by remember { mutableStateOf("") }
    var isMismatch by remember { mutableStateOf(false) }

    fun finish(biometrics: Boolean) {
        scope.launch {
            lock.setUp(firstCode, biometrics)
            haptics.play(DSHaptics.Pattern.Save)
            onFinish(true)
        }
    }
    val back = {
        haptics.play(DSHaptics.Pattern.Tap)
        when (step) {
            SetupStep.Confirm -> step = SetupStep.Create
            SetupStep.Create -> step = SetupStep.Intro
            else -> onFinish(false)
        }
    }
    BackHandler(onBack = back)
    Box(Modifier.fillMaxSize().background(DS.Palette.background).statusBarsPadding().navigationBarsPadding()) {
        AnimatedContent(
            step, Modifier.fillMaxSize(),
            transitionSpec = {
                val side = if (targetState > initialState) 1 else -1
                (slideInHorizontally { it / 3 * side } + fadeIn()) togetherWith (slideOutHorizontally { -it / 3 * side } + fadeOut())
            }, label = "setup",
        ) { shown ->
            Column(
                Modifier.fillMaxSize().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.l), horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                when (shown) {
                    SetupStep.Intro -> {
                        Spacer(Modifier.weight(1f))
                        VaultEmblem(104.dp, Modifier.dsAppear(0))
                        DSText(stringResource(R.string.vault), DS.Type.display, Modifier.padding(top = DS.Space.xl))
                        DSText(
                            message ?: stringResource(R.string.private_photos_and_videos_behind_a), DS.Type.callout,
                            Modifier.padding(top = DS.Space.xs), DS.Palette.textSecondary, TextAlign.Center,
                        )
                        Column(
                            Modifier.padding(top = DS.Space.xl).dsAppear(2).fillMaxWidth().dsSurface().padding(DS.Space.l),
                            Arrangement.spacedBy(DS.Space.l),
                        ) {
                            Point(DSGlyph.Lock, R.string.encrypted_on_this_phone, R.string.only_your_passcode_or_face_id)
                            Point(DSGlyph.Trash, R.string.gone_from_your_library, R.string.ios_keeps_the_original_in_trash)
                            Point(DSGlyph.Restore, R.string.back_in_one_tap, R.string.any_photo_can_go_back_to)
                        }
                        Spacer(Modifier.weight(1f))
                        DSPrimaryButton(stringResource(R.string.create_a_passcode_2), {
                            haptics.play(DSHaptics.Pattern.Tap)
                            step = SetupStep.Create
                        })
                    }
                    SetupStep.Create, SetupStep.Confirm -> {
                        Spacer(Modifier.weight(1f))
                        VaultEmblem(64.dp, Modifier.padding(bottom = DS.Space.xl))
                        VaultCodeEntry(
                            stringResource(if (shown == SetupStep.Create) R.string.create_a_passcode else R.string.repeat_the_passcode),
                            stringResource(
                                if (isMismatch) R.string.passcodes_didnt_match_try_again
                                else if (shown == SetupStep.Create) R.string.text_4_digits_to_open_your else R.string.just_to_be_sure,
                            ),
                            isError = isMismatch,
                        ) { code ->
                            if (shown == SetupStep.Create) {
                                firstCode = code
                                isMismatch = false
                                step = SetupStep.Confirm
                                CodeFeedback.Next
                            } else if (code != firstCode) {
                                isMismatch = true
                                scope.launch { delay(500); step = SetupStep.Create }
                                CodeFeedback.Reject
                            } else {
                                scope.launch {
                                    delay(380)
                                    if (VaultBiometrics.isAvailable(context)) step = SetupStep.Biometrics else finish(false)
                                }
                                CodeFeedback.Accept
                            }
                        }
                        Spacer(Modifier.weight(1f))
                    }
                    SetupStep.Biometrics -> {
                        Spacer(Modifier.weight(1f))
                        DSGlyphBadge(DSGlyph.Fingerprint, swatch = Swatch.Vault, size = 104.dp)
                        DSText(stringResource(R.string.open_with_your_fingerprint), DS.Type.title, Modifier.padding(top = DS.Space.xl), align = TextAlign.Center)
                        DSText(
                            stringResource(R.string.faster_than_a_passcode_your_passcode), DS.Type.callout,
                            Modifier.padding(top = DS.Space.xs), DS.Palette.textSecondary, TextAlign.Center,
                        )
                        Spacer(Modifier.weight(1f))
                        val title = stringResource(R.string.your_vault_will_open_with_your)
                        val cancel = stringResource(R.string.cancel)
                        DSPrimaryButton(stringResource(R.string.turn_on_fingerprint), {
                            val activity = context.findFragmentActivity() ?: return@DSPrimaryButton finish(false)
                            scope.launch { finish(VaultBiometrics.authenticate(activity, title, cancel)) }
                        })
                        DSSecondaryButton(stringResource(R.string.passcode_only), { finish(false) }, Modifier.padding(top = DS.Space.s))
                    }
                }
            }
        }
        if (step != SetupStep.Biometrics) {
            DSIconButton(
                if (step == SetupStep.Intro) DSGlyph.Cross else DSGlyph.ChevronLeft, stringResource(if (step == SetupStep.Intro) R.string.close else R.string.back),
                back, Modifier.padding(DS.Space.s), ground = DS.Palette.surfaceMuted,
            )
        }
    }
}

@Composable
private fun Point(glyph: DSGlyph, title: Int, detail: Int) {
    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) {
        DSGlyphBadge(glyph, swatch = Swatch.Vault, size = 40.dp)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            DSText(stringResource(title), DS.Type.headline)
            DSText(stringResource(detail), DS.Type.caption, color = DS.Palette.textSecondary)
        }
    }
}
