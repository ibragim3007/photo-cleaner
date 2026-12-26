package com.cleanme.feature.settings

import android.content.ContextWrapper
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.fragment.app.FragmentActivity
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.resources.R
import com.cleanme.core.vault.VaultBiometrics
import com.cleanme.core.vault.VaultLock
import com.cleanme.core.vault.ui.VaultCodeCheck
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private enum class DeleteStep { Account, Vault, Code }

/**
 * Spells out what deleting the account does before it happens. With something in the vault it takes two
 * more steps: a warning that the vault goes too, then the vault's code.
 */
@Composable
internal fun DeleteAccountFlow(model: SettingsViewModel, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    val haptics = LocalHaptics.current
    var step by remember { mutableStateOf(DeleteStep.Account) }
    if (step == DeleteStep.Code) return CodeStep(model.lock, onDismiss, onConfirm)
    DSSheet(onDismiss) {
        AnimatedContent(
            step, label = "step", transitionSpec = { (slideInHorizontally { it / 2 } + fadeIn()) togetherWith (slideOutHorizontally { -it / 2 } + fadeOut()) },
        ) { shown ->
            if (shown == DeleteStep.Account) {
                Warning(
                    DSGlyph.Trash, stringResource(R.string.delete_account_2),
                    stringResource(R.string.well_erase_your_progress_cleanup_history), stringResource(R.string.delete_2), onDismiss,
                ) {
                    if (model.vaultCount > 0) {
                        haptics.play(DSHaptics.Pattern.Tap)
                        step = DeleteStep.Vault
                    } else onConfirm()
                }
            } else {
                Warning(
                    DSGlyph.Lock, stringResource(R.string.your_vault_will_be_erased_too),
                    stringResource(
                        R.string.inside_everything_will_be_erased_forever,
                        pluralStringResource(R.plurals.files, model.vaultCount, model.vaultCount),
                    ),
                    stringResource(R.string.erase_vault_and_delete), onDismiss,
                ) {
                    haptics.play(DSHaptics.Pattern.Tap)
                    if (model.lock.current.isSetUp) step = DeleteStep.Code else onConfirm()
                }
            }
        }
    }
}

@Composable
private fun Warning(glyph: DSGlyph, title: String, message: String, confirm: String, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = DS.Space.xl).padding(top = DS.Space.xs, bottom = DS.Space.m), Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally) {
        DSGlyphBadge(glyph, swatch = Swatch.Delete, size = DS.Size.iconBadgeLarge)
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xs), horizontalAlignment = Alignment.CenterHorizontally) {
            DSText(title, DS.Type.title, align = TextAlign.Center)
            DSText(message, DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
        }
        Column(Modifier.padding(top = DS.Space.xs), Arrangement.spacedBy(DS.Space.xs)) {
            DSPrimaryButton(confirm, onConfirm, swatch = Swatch.Delete)
            DSPlainButton(stringResource(R.string.cancel), onDismiss)
        }
    }
}

/** Only the code will do here: erasing the vault isn't a glance away. */
@Composable
private fun CodeStep(lock: VaultLock, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    val scope = rememberCoroutineScope()
    val activity = generateSequence(LocalContext.current) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<FragmentActivity>().firstOrNull()
    var isConfirmed by remember { mutableStateOf(false) }
    val accept = {
        if (!isConfirmed) {
            isConfirmed = true
            // The dots go green before the screen leaves.
            scope.launch { delay(520); onConfirm() }
        }
    }
    DSCover({ if (!isConfirmed) onDismiss() }) {
        Column(Modifier.dsScreen().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.screen, vertical = DS.Space.s), horizontalAlignment = Alignment.CenterHorizontally) {
            DSIconButton(DSGlyph.Cross, stringResource(R.string.close), { if (!isConfirmed) onDismiss() }, Modifier.align(Alignment.Start), ground = DS.Palette.surfaceMuted)
            Spacer(Modifier.weight(1f))
            VaultCodeCheck(
                lock, stringResource(R.string.vault_passcode), prompt = stringResource(R.string.once_you_enter_it_the_vault), allowsBiometrics = false, onVerified = { accept() },
            )
            Spacer(Modifier.weight(1f))
            if (activity != null) {
                val reason = stringResource(R.string.confirm_its_you_to_erase_the)
                DSPlainButton(stringResource(R.string.forgot_passcode), { scope.launch { if (VaultBiometrics.authenticateOwner(activity, reason)) accept() } }, ink = DS.Palette.textSecondary)
            }
        }
    }
}
