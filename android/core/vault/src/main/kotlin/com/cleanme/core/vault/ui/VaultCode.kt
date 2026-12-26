package com.cleanme.core.vault.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsShake
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import com.cleanme.core.vault.VaultBiometrics
import com.cleanme.core.vault.VaultLock
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The vault's face: a flat indigo tile with a white padlock. */
@Composable
fun VaultEmblem(size: Dp, modifier: Modifier = Modifier, isOpen: Boolean = false) {
    Box(modifier.size(size).background(Swatch.Vault.fill, DS.Shape.of(size * 0.3f)), Alignment.Center) {
        DSIcon(if (isOpen) DSGlyph.Unlock else DSGlyph.Lock, size = size * 0.52f, weight = 0.12f, color = Swatch.Vault.onFill)
    }
}

/** What the screen decides about a fully typed code. */
enum class CodeFeedback {
    /** Correct: dots flash green. */
    Accept,

    /** Wrong: dots shake and clear. */
    Reject,

    /** Taken, clear for the next step. */
    Next,
}

/** Title, four dots and a flat keypad. Calls [onComplete] once four digits are in. */
@Composable
fun VaultCodeEntry(
    title: String,
    message: String?,
    modifier: Modifier = Modifier,
    isError: Boolean = false,
    /** The fingerprint key in the keypad's corner. */
    onBiometrics: (() -> Unit)? = null,
    isPaused: Boolean = false,
    onComplete: suspend (String) -> CodeFeedback,
) {
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    var code by remember { mutableStateOf("") }
    var shakes by remember { mutableIntStateOf(0) }
    var isAccepted by remember { mutableStateOf(false) }
    var isChecking by remember { mutableStateOf(false) }
    val isEnabled = !isPaused && !isAccepted && !isChecking

    fun type(digit: Int) {
        if (code.length >= VaultLock.CODE_LENGTH) return
        haptics.play(DSHaptics.Pattern.Tap)
        code += digit
        if (code.length < VaultLock.CODE_LENGTH) return
        isChecking = true
        scope.launch {
            // Let the last dot fill before reacting.
            delay(140)
            when (onComplete(code)) {
                CodeFeedback.Accept -> {
                    haptics.play(DSHaptics.Pattern.Keep)
                    isAccepted = true
                }
                CodeFeedback.Reject -> {
                    haptics.play(DSHaptics.Pattern.Delete)
                    shakes++
                    delay(320)
                    code = ""
                }
                CodeFeedback.Next -> {
                    delay(120)
                    code = ""
                }
            }
            isChecking = false
        }
    }

    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(DS.Space.xl), Alignment.CenterHorizontally) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
            DSText(title, DS.Type.title, align = TextAlign.Center)
            DSText(
                message ?: " ", DS.Type.callout, Modifier.heightIn(min = 40.dp),
                if (isError) Swatch.Delete.ink else DS.Palette.textSecondary, TextAlign.Center, maxLines = 2,
            )
        }
        val progress = "${code.length} / ${VaultLock.CODE_LENGTH}"
        Row(Modifier.dsShake(shakes, 14.dp).semantics { contentDescription = progress }, Arrangement.spacedBy(DS.Space.l)) {
            repeat(VaultLock.CODE_LENGTH) { index ->
                val isFilled = index < code.length
                val scale by animateFloatAsState(if (isFilled) 1.1f else 1f, DS.Motion.springOf(0.25f, 0.55f), label = "dot")
                val fill by animateColorAsState(if (isAccepted) Swatch.Keep.fill else if (isFilled) Swatch.Vault.fill else Color.Transparent, label = "dot")
                Box(
                    Modifier.size(16.dp).graphicsLayer { scaleX = scale; scaleY = scale }.background(fill, CircleShape)
                        .border(2.dp, if (isFilled) Color.Transparent else DS.Palette.textTertiary, CircleShape),
                )
            }
        }
        Column(Modifier.alpha(if (isPaused) DS.Alpha.disabled else 1f), Arrangement.spacedBy(DS.Space.m)) {
            for (row in listOf(listOf(1, 2, 3), listOf(4, 5, 6), listOf(7, 8, 9))) {
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xl)) { row.forEach { DigitKey(it, isEnabled) { type(it) } } }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xl)) {
                if (onBiometrics != null) {
                    SideKey(DSGlyph.Fingerprint, stringResource(R.string.fingerprint), isEnabled) {
                        haptics.play(DSHaptics.Pattern.Tap)
                        onBiometrics()
                    }
                } else {
                    Spacer(Modifier.size(KEY))
                }
                DigitKey(0, isEnabled) { type(0) }
                if (code.isEmpty()) Spacer(Modifier.size(KEY)) else {
                    SideKey(DSGlyph.Backspace, stringResource(R.string.delete_2), isEnabled) {
                        haptics.play(DSHaptics.Pattern.Select)
                        code = code.dropLast(1)
                    }
                }
            }
        }
    }
}

private val KEY = 76.dp

@Composable
private fun DigitKey(digit: Int, isEnabled: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.size(KEY).dsPressable(isEnabled, 0.92f, onClick = onClick).background(DS.Palette.surfaceMuted, CircleShape), Alignment.Center,
    ) { DSText("$digit", DS.Type.rounded(32, FontWeight.SemiBold)) }
}

@Composable
private fun SideKey(glyph: DSGlyph, label: String, isEnabled: Boolean, onClick: () -> Unit) {
    Box(Modifier.size(KEY).semantics { contentDescription = label }.dsPressable(isEnabled, 0.88f, onClick = onClick), Alignment.Center) {
        DSIcon(glyph, size = 30.dp, weight = 0.07f)
    }
}

/**
 * “Enter passcode” on a closed vault: wrong guesses count toward the usual pause, a fingerprint
 * stands in for the code when it's on. Calls [onVerified] once it's the owner.
 */
@Composable
fun VaultCodeCheck(
    lock: VaultLock,
    title: String,
    modifier: Modifier = Modifier,
    prompt: String = stringResource(R.string.enter_passcode),
    /** The lock screen opens the vault with the code; everyone else only checks it. */
    opensVault: Boolean = false,
    /** Off where only the code will do: erasing the vault isn't a glance away. */
    allowsBiometrics: Boolean = true,
    onVerified: () -> Unit,
) {
    val context = LocalContext.current
    val activity = context.findFragmentActivity()
    val scope = rememberCoroutineScope()
    val haptics = LocalHaptics.current
    val state by lock.flow.collectAsStateWithLifecycle()
    var wrongLeft by remember { mutableStateOf<Int?>(null) }
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    val pauseLeft = ((state.pausedUntil?.toEpochMilli() ?: 0) - now).coerceAtLeast(0)
    LaunchedEffect(state.pausedUntil) {
        while (true) {
            now = System.currentTimeMillis()
            delay(1000)
        }
    }
    val canUseBiometrics = allowsBiometrics && state.usesBiometrics && activity != null && VaultBiometrics.isAvailable(context)
    val askTitle = stringResource(R.string.open_your_vault)
    val askCancel = stringResource(R.string.enter_passcode_2)

    fun tryBiometrics() {
        if (!canUseBiometrics || lock.isPaused()) return
        scope.launch {
            if (!VaultBiometrics.authenticate(activity, askTitle, askCancel)) return@launch
            haptics.play(DSHaptics.Pattern.Keep)
            if (opensVault) lock.unlockVerified()
            onVerified()
        }
    }
    LaunchedEffect(Unit) {
        // Lets the screen settle first, so the prompt doesn't land mid-animation.
        delay(350)
        tryBiometrics()
    }
    val seconds = ((pauseLeft + 999) / 1000).toInt()
    val left = wrongLeft
    VaultCodeEntry(
        title,
        when {
            seconds >= 60 -> stringResource(R.string.too_many_attempts_try_again_in, seconds / 60)
            seconds > 0 -> stringResource(R.string.too_many_attempts_try_again_in_sec, seconds)
            left != null && left in 1..3 -> pluralStringResource(R.plurals.wrong_passcode_attempts_left, left, left)
            left != null -> stringResource(R.string.wrong_passcode)
            else -> prompt
        },
        modifier, isError = seconds > 0 || left != null, onBiometrics = if (canUseBiometrics) ::tryBiometrics else null, isPaused = seconds > 0,
    ) { code ->
        when (val attempt = if (opensVault) lock.unlock(code) else lock.verify(code)) {
            VaultLock.Attempt.Unlocked -> {
                onVerified()
                CodeFeedback.Accept
            }
            is VaultLock.Attempt.Wrong -> {
                wrongLeft = attempt.left
                CodeFeedback.Reject
            }
            VaultLock.Attempt.Paused -> {
                wrongLeft = null
                CodeFeedback.Reject
            }
        }
    }
}

internal fun android.content.Context.findFragmentActivity(): FragmentActivity? {
    var context = this
    while (context is android.content.ContextWrapper) {
        if (context is FragmentActivity) return context
        context = context.baseContext
    }
    return null
}
