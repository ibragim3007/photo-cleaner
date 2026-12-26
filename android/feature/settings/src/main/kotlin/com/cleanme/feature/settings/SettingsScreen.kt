package com.cleanme.feature.settings

import android.content.ClipData
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.component.DSToggle
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.component.dsRowClick
import com.cleanme.core.designsystem.component.rememberToastState
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsShimmer
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.media.bundledPicture
import com.cleanme.core.vault.VaultLock
import com.cleanme.core.vault.ui.VaultReveal
import com.cleanme.feature.settings.statistics.StatisticsSummaryCard
import kotlinx.coroutines.launch

/** The way to the statistics, preferences, legal links, rating and account deletion. Quiet and list-like. */
@Composable
fun SettingsScreen() {
    val model = hiltViewModel<SettingsViewModel>()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val clipboard = LocalClipboard.current
    val resources = LocalResources.current
    val stats by model.stats.collectAsStateWithLifecycle()
    val activity by model.activity.collectAsStateWithLifecycle()
    val lock by model.lock.flow.collectAsStateWithLifecycle()
    val toast = rememberToastState()
    var revealsVault by remember { mutableStateOf(false) }
    var confirmsDeletion by remember { mutableStateOf(false) }

    fun showVault() {
        haptics.play(DSHaptics.Pattern.Keep)
        model.lock.setHidden(false)
        toast.show(DSToast(DSGlyph.Lock, resources.getString(R.string.vault_is_back_on_the_home), Swatch.Vault))
    }

    Box(Modifier.dsScreen()) {
        Column(Modifier.fillMaxSize()) {
            DSTopBar(stringResource(R.string.settings), navigator::back)
            Column(
                Modifier.weight(1f).verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs, bottom = DS.Space.xxl),
                Arrangement.spacedBy(DS.Space.xl),
            ) {
                Group(0) { StatisticsSummaryCard(stats, activity.progress(stats.freed), lock.isHidden) { haptics.play(DSHaptics.Pattern.Tap); navigator.openStatistics() } }
                Group(1) {
                    SettingsRow(DSGlyph.Hand, Swatch.Ocean, stringResource(R.string.swipes_2), onClick = navigator::openSwipeGestures)
                    Divider()
                    VaultRow(lock) { isShown ->
                        when {
                            !isShown -> {
                                haptics.play(DSHaptics.Pattern.Save)
                                model.lock.setHidden(true)
                                toast.show(DSToast(DSGlyph.EyeOff, resources.getString(R.string.vault_hidden_from_the_home_screen), Swatch.Vault))
                            }
                            // No code yet: nothing to guard, so no reason to ask.
                            lock.isSetUp -> revealsVault = true
                            else -> showVault()
                        }
                    }
                    Divider()
                    SettingsRow(DSGlyph.Text, Swatch.Grape, stringResource(R.string.language), currentLanguage(), Trailing.External) { model.links.openLanguageSettings() }
                    Divider()
                    // For everyone, not only with Premium on: a failed payment turns it off, and this is where it gets fixed.
                    SettingsRow(DSGlyph.Gem, Swatch.Amber, stringResource(R.string.manage_subscription), trailing = Trailing.External) { model.links.openSubscriptions() }
                    Divider()
                    SettingsRow(
                        DSGlyph.Refresh, Swatch.Keep, stringResource(R.string.restore_purchases), trailing = if (model.isRestoring) Trailing.Busy else Trailing.None, note = model.restoreNote,
                        enabled = !model.isRestoring,
                    ) { model.restore { haptics.play(DSHaptics.Pattern.Save) } }
                }
                RateCard(Modifier.dsAppear(2)) { model.links.openStorePage() }
                Group(3) {
                    SettingsRow(DSGlyph.Envelope, Swatch.Ocean, stringResource(R.string.contact_support), trailing = Trailing.External) {
                        // Without a mail app the address is copied instead.
                        if (!model.links.writeToSupport()) scope.launch {
                            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(null, AppLinks.SUPPORT)))
                            toast.show(DSToast(DSGlyph.Copies, resources.getString(R.string.support_email_copied)))
                        }
                    }
                    Divider()
                    SettingsRow(DSGlyph.Shield, Swatch.Lagoon, stringResource(R.string.privacy_policy), trailing = Trailing.External) { model.links.openPrivacy() }
                    Divider()
                    SettingsRow(DSGlyph.Document, Swatch.Sky, stringResource(R.string.terms_of_use), trailing = Trailing.External) { model.links.openTerms() }
                }
                Group(4) { SettingsRow(DSGlyph.Trash, Swatch.Delete, stringResource(R.string.delete_account), trailing = Trailing.None, isDestructive = true) { confirmsDeletion = true } }
                Column(Modifier.fillMaxWidth().dsAppear(5), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
                    Image(painterResource(bundledPicture("brand_mark")), null, Modifier.size(28.dp).clip(DS.Shape.of(7.dp)))
                    DSText("CleanMe · ${model.links.version}", DS.Type.caption, color = DS.Palette.textTertiary)
                }
            }
        }
        DSToastHost(toast, Modifier.statusBarsPadding())
    }
    if (revealsVault) {
        VaultReveal(model.lock) { isRevealed ->
            revealsVault = false
            if (isRevealed) showVault()
        }
    }
    if (confirmsDeletion) {
        DeleteAccountFlow(model, { confirmsDeletion = false }) {
            confirmsDeletion = false
            haptics.play(DSHaptics.Pattern.Delete)
            model.eraseEverything()
        }
    }
}

/** The language on screen, named in itself: “English”, “Русский”. */
@Composable
private fun currentLanguage(): String = dsFormat.locale.let { locale -> locale.getDisplayLanguage(locale).replaceFirstChar { it.titlecase(locale) } }

private enum class Trailing { Chevron, External, Busy, None }

@Composable
private fun Group(index: Int, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxWidth().dsAppear(index).dsSurface().clip(DS.Shape.l), content = content)

@Composable
private fun Divider() = Box(Modifier.padding(start = 72.dp).fillMaxWidth().height(1.dp).background(DS.Palette.hairline))

@Composable
private fun SettingsRow(
    glyph: DSGlyph,
    swatch: Swatch,
    title: String,
    value: String? = null,
    trailing: Trailing = Trailing.Chevron,
    note: String? = null,
    isDestructive: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val haptics = LocalHaptics.current
    Row(
        Modifier.fillMaxWidth().dsRowClick(enabled) { haptics.play(DSHaptics.Pattern.Tap); onClick() }.heightIn(min = 60.dp).padding(horizontal = DS.Space.m, vertical = DS.Space.xs),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        DSGlyphBadge(glyph, swatch = swatch)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSText(title, DS.Type.body, color = if (isDestructive) Swatch.Delete.ink else DS.Palette.textPrimary)
            AnimatedVisibility(note != null) { DSText(note.orEmpty(), DS.Type.caption, color = DS.Palette.textSecondary) }
        }
        if (value != null) DSText(value, DS.Type.body, color = DS.Palette.textSecondary, maxLines = 1)
        when (trailing) {
            Trailing.Chevron -> DSIcon(DSGlyph.ChevronRight, size = 14.dp, weight = 0.14f, color = DS.Palette.textTertiary)
            Trailing.External -> DSIcon(DSGlyph.ArrowUpRight, size = 14.dp, weight = 0.13f, color = DS.Palette.textTertiary)
            Trailing.Busy -> DSSpinner()
            Trailing.None -> Unit
        }
    }
}

/** Off hides the vault's tile right away; on asks for the code first. */
@Composable
private fun VaultRow(lock: VaultLock.State, onChange: (isShown: Boolean) -> Unit) {
    val title = stringResource(R.string.vault_on_home_screen)
    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(horizontal = DS.Space.m, vertical = DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        DSGlyphBadge(DSGlyph.Lock, swatch = Swatch.Vault)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSText(title, DS.Type.body)
            DSText(
                stringResource(
                    when {
                        !lock.isHidden -> R.string.touch_and_hold_the_vault_card
                        lock.isSetUp -> R.string.hidden_bring_back_with_passcode
                        else -> R.string.hidden_from_the_home_screen
                    },
                ),
                DS.Type.caption, color = DS.Palette.textSecondary,
            )
        }
        DSToggle(!lock.isHidden, onChange, swatch = Swatch.Vault, label = title)
    }
}

/** The one accent on the screen: solid gold with a sweeping shine. */
@Composable
private fun RateCard(modifier: Modifier, onClick: () -> Unit) {
    val haptics = LocalHaptics.current
    Row(
        modifier.dsPressable { haptics.play(DSHaptics.Pattern.Tap); onClick() }.fillMaxWidth().heightIn(min = 60.dp).background(Swatch.Gold.fill, DS.Shape.l).dsShimmer(DS.Shape.l)
            .padding(horizontal = DS.Space.m, vertical = DS.Space.xs),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        val ink = Swatch.Gold.onFill
        Box(Modifier.size(DS.Size.iconBadge).background(ink.copy(alpha = 0.1f), DS.Shape.of(14.dp)), Alignment.Center) { DSIcon(DSGlyph.StarFill, size = 22.dp, color = ink) }
        DSText(stringResource(R.string.rate_the_app), DS.Type.body, Modifier.weight(1f), ink, weight = FontWeight.SemiBold)
        DSIcon(DSGlyph.ChevronRight, size = 14.dp, weight = 0.14f, color = ink)
    }
}
