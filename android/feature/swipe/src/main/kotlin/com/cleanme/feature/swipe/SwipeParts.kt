package com.cleanme.feature.swipe

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.swipe.CompressGift
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressBar
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.MediaKind
import com.cleanme.core.resources.R
import com.cleanme.core.ui.gift.GiftBox
import com.cleanme.core.ui.gift.WigglingGiftBox

/** Under the top bar: today's swipes as one solid bar, and at its end the gift they lead to. */
@Composable
internal fun DailyProgress(state: SwipeUiState, gift: CompressGift) {
    if (!state.isCounted) return
    val quota = state.quota
    val haptics = LocalHaptics.current
    val isReady by gift.isReady.collectAsStateWithLifecycle()
    // Premium has no portion to measure, and neither has a gift that is still closed.
    val hasGift = gift.isOffered && !quota.isUnlimited && !quota.canCollectGift
    val isOpened = gift.isOpenedToday
    // A light tap at every fifth of the way.
    val milestone = (quota.progress * 5).toInt()
    var felt by remember { mutableIntStateOf(milestone) }
    LaunchedEffect(milestone) {
        if (milestone > felt) haptics.play(DSHaptics.Pattern.Tap)
        felt = milestone
    }
    Column(Modifier.fillMaxWidth().padding(horizontal = DS.Space.l).padding(top = DS.Space.xs, bottom = DS.Space.xxs), Arrangement.spacedBy(5.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
            DSProgressBar(
                quota.progress, Modifier.weight(1f), 6.dp, if (hasGift && isReady) Swatch.Gold.fill else DS.Palette.accent, DS.Palette.stroke,
            )
            if (hasGift) GiftMark(isReady, isOpened)
        }
        if (hasGift) {
            DSText(
                when {
                    isOpened -> stringResource(R.string.gift_opened)
                    isReady -> stringResource(R.string.gift_unlocked)
                    else -> stringResource(R.string.more, quota.remaining)
                },
                DS.Type.rounded(12, FontWeight.SemiBold, digits = true), Modifier.align(Alignment.End),
                if (isReady && !isOpened) Swatch.Gold.ink else DS.Palette.textSecondary,
            )
        }
    }
}

/** Gray until earned, wiggling while it waits, checked once opened. */
@Composable
private fun GiftMark(isReady: Boolean, isOpened: Boolean) {
    when {
        isOpened -> Box {
            GiftBox(24.dp, Modifier.alpha(0.35f), isGray = true)
            Box(
                Modifier.align(Alignment.BottomEnd).offset(2.dp, 2.dp).size(12.dp).background(Swatch.Keep.fill, CircleShape),
                Alignment.Center,
            ) { DSIcon(DSGlyph.Check, size = 7.dp, weight = 0.2f, color = Swatch.Keep.onFill) }
        }
        isReady -> WigglingGiftBox(24.dp, bob = 0.dp)
        else -> GiftBox(24.dp, Modifier.alpha(0.45f), isGray = true)
    }
}

/** “Start Over?”: exactly what goes back into the deck, and that nothing gets deleted. */
@Composable
internal fun ResetSheet(state: SwipeUiState, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    val isPhoto = state.kind == MediaKind.Photo
    val session = state.session
    val back = stringResource(R.string.kept)
    val rows = buildList {
        if (state.keptCount > 0) add(ResetRow(DSGlyph.Check, Swatch.Keep, back, stringResource(R.string.back_in_the_deck, state.keptCount)))
        if (session.deleteQueue.isNotEmpty()) {
            add(ResetRow(DSGlyph.Trash, Swatch.Delete, stringResource(R.string.marked_for_deletion), stringResource(R.string.marks_will_be_cleared, session.deleteQueue.size)))
        }
        if (session.compressQueue.isNotEmpty()) {
            add(ResetRow(DSGlyph.Squeeze, Swatch.Grape, stringResource(R.string.marked_for_compression), stringResource(R.string.marks_will_be_cleared, session.compressQueue.size)))
        }
        if (isEmpty() && session.canUndo) {
            add(ResetRow(DSGlyph.Undo, Swatch.Ocean, stringResource(R.string.already_viewed), stringResource(R.string.back_in_the_deck, session.history.size)))
        }
    }
    DSSheet(onDismiss) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = DS.Space.xl).padding(bottom = DS.Space.m),
            Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally,
        ) {
            DSGlyphBadge(DSGlyph.Restart, swatch = if (isPhoto) Swatch.Ocean else Swatch.Sunset, size = 64.dp)
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                DSText(stringResource(R.string.start_over_3), DS.Type.title)
                DSText(
                    stringResource(
                        if (isPhoto) R.string.the_deck_will_start_from_the
                        else R.string.the_deck_will_start_from_the_very,
                    ),
                    DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center,
                )
            }
            if (rows.isNotEmpty()) {
                Column(
                    Modifier.fillMaxWidth().background(DS.Palette.surfaceMuted, DS.Shape.l).border(1.dp, DS.Palette.hairline, DS.Shape.l)
                        .padding(vertical = DS.Space.xxs),
                ) {
                    rows.forEachIndexed { index, row ->
                        if (index > 0) Box(Modifier.fillMaxWidth().padding(start = 52.dp).height(1.dp).background(DS.Palette.hairline))
                        Row(Modifier.padding(horizontal = DS.Space.s, vertical = 10.dp), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
                            DSGlyphBadge(row.glyph, swatch = row.swatch, size = 32.dp)
                            Column {
                                DSText(row.title, DS.Type.body)
                                DSText(row.detail, DS.Type.caption, color = DS.Palette.textSecondary)
                            }
                        }
                    }
                }
            }
            DSPrimaryButton(stringResource(R.string.start_over_2), { onDismiss(); onConfirm() })
            DSPlainButton(stringResource(R.string.cancel), onDismiss)
        }
    }
}

private data class ResetRow(val glyph: DSGlyph, val swatch: Swatch, val title: String, val detail: String)
