package com.cleanme.feature.vault

import android.app.Activity
import android.content.ContextWrapper
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.fragment.app.FragmentActivity
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.vault.VaultBiometrics
import com.cleanme.core.vault.VaultLock
import com.cleanme.core.vault.ui.CodeFeedback
import com.cleanme.core.vault.ui.VaultCodeCheck
import com.cleanme.core.vault.ui.VaultCodeEntry
import com.cleanme.core.vault.ui.VaultEmblem
import com.cleanme.core.vault.ui.VaultSetup
import kotlinx.coroutines.launch

/** A full-screen room over the app: setup → code or fingerprint → the gallery. Leaving it locks it. */
@Composable
fun VaultScreen() {
    val model = hiltViewModel<VaultViewModel>()
    val lock by model.lock.flow.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val stage = if (!lock.isSetUp) 0 else if (lock.isUnlocked) 2 else 1
    val close = {
        haptics.play(DSHaptics.Pattern.Tap)
        model.lock.lock()
        navigator.back()
    }
    BackHandler(stage == 2 && !model.isSelecting, close)
    SecureWindow(lock.isUnlocked)
    LaunchedEffect(lock.isUnlocked) { if (lock.isUnlocked) model.load() }
    Box(Modifier.dsScreen()) {
        AnimatedContent(stage, label = "vault", transitionSpec = { (fadeIn(tween(350)) + scaleIn(tween(350), 0.98f)) togetherWith fadeOut(tween(200)) }) { shown ->
            when (shown) {
                0 -> VaultSetup(model.lock) { isDone -> if (!isDone) navigator.back() }
                1 -> LockView(model.lock, navigator::back)
                else -> VaultGallery(model, close)
            }
        }
        DSToastHost(model.toast, Modifier.statusBarsPadding())
    }
}

/** Nothing of an open vault shows in the recents screen or a screenshot. */
@Composable
private fun SecureWindow(isOn: Boolean) {
    val window = generateSequence(LocalContext.current) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<Activity>().firstOrNull()?.window
    DisposableEffect(window, isOn) {
        if (isOn) window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        onDispose { if (isOn) window?.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }
}

@Composable
private fun LockView(lock: VaultLock, onClose: () -> Unit) {
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val activity = generateSequence(LocalContext.current) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<FragmentActivity>().firstOrNull()
    var resetsCode by remember { mutableStateOf(false) }
    var isOpening by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.screen, vertical = DS.Space.s),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        DSIconButton(
            DSGlyph.Cross, stringResource(R.string.close), { haptics.play(DSHaptics.Pattern.Tap); onClose() }, Modifier.align(Alignment.Start), ground = DS.Palette.surfaceMuted,
        )
        Spacer(Modifier.weight(1f))
        VaultEmblem(76.dp, Modifier.padding(bottom = DS.Space.xl), isOpening)
        if (resetsCode) {
            VaultCodeEntry(stringResource(R.string.new_passcode), stringResource(R.string.your_old_passcode_will_stop_working)) { code ->
                lock.changeCode(code)
                lock.unlock(code)
                CodeFeedback.Accept
            }
        } else {
            VaultCodeCheck(lock, stringResource(R.string.vault), opensVault = true) { isOpening = true }
        }
        Spacer(Modifier.weight(1f))
        val reason = stringResource(R.string.confirm_its_you_to_set_a)
        if (!resetsCode && activity != null) {
            // The phone's own lock proves it's the owner.
            DSPlainButton(
                stringResource(R.string.forgot_passcode), { scope.launch { if (VaultBiometrics.authenticateOwner(activity, reason)) resetsCode = true } }, ink = DS.Palette.textSecondary,
            )
        }
    }
}
