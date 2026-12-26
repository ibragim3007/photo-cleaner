package com.cleanme.core.ui.cleanup

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.data.swipe.CompressGift
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.gift.CompressGiftReveal
import com.cleanme.core.ui.media.MediaThumb
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject

@HiltViewModel
class DeletionDoneViewModel @Inject constructor(val gift: CompressGift, val links: AppLinks) : ViewModel()

/**
 * After a deletion. Says plainly that the photos are not gone yet: they sit in the trash for 30
 * days, and the space comes back once it's emptied.
 *
 * With the swipe bar's prize earned, “Open the Gift” takes the place of “Continue”.
 */
@Composable
fun DeletionDone(
    count: Int,
    bytes: Long,
    modifier: Modifier = Modifier,
    kind: MediaKind = MediaKind.Photo,
    /** “Continue”; Home when `null`. Also called once the gift is closed with “Later”. */
    onContinue: (() -> Unit)? = null,
) {
    val model = hiltViewModel<DeletionDoneViewModel>()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val isGiftReady by model.gift.isReady.collectAsStateWithLifecycle()
    var showsGift by rememberSaveable { mutableStateOf(false) }
    val goOn = { if (onContinue != null) onContinue() else navigator.goHome() }

    Column(
        modifier.fillMaxSize().background(DS.Palette.background).statusBarsPadding().navigationBarsPadding()
            .padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.l),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(Modifier.weight(1f))
        Box {
            Box(Modifier.size(104.dp).dsTile(Swatch.Grape), Alignment.Center) {
                DSIcon(DSGlyph.Trash, size = 46.dp, weight = 0.08f, color = Swatch.Grape.onFill)
            }
            Box(
                Modifier.align(Alignment.BottomEnd).offset(8.dp, 8.dp).size(34.dp)
                    .background(Swatch.Keep.fill, CircleShape).border(3.dp, DS.Palette.background, CircleShape),
                Alignment.Center,
            ) { DSIcon(DSGlyph.Check, size = 15.dp, weight = 0.16f, color = Swatch.Keep.onFill) }
        }
        DSText(
            if (kind == MediaKind.Photo) pluralStringResource(R.plurals.deleted_photos, count, count) else pluralStringResource(R.plurals.deleted_videos, count, count),
            DS.Type.title, Modifier.padding(top = DS.Space.xl), align = TextAlign.Center,
        )
        DSText(
            stringResource(R.string.its_not_permanent_deleted_items_stay),
            DS.Type.callout, Modifier.padding(horizontal = DS.Space.m, vertical = DS.Space.xs), DS.Palette.textSecondary, TextAlign.Center,
        )
        Spacer(Modifier.weight(1f))
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
            Column(Modifier.fillMaxWidth().dsSurface(DS.Radius.l).padding(DS.Space.m), Arrangement.spacedBy(DS.Space.xs)) {
                DSText(
                    if (bytes > 0) stringResource(R.string.comes_back_once_you_empty_it, dsFormat.bytes(bytes)) else stringResource(R.string.to_free_up_space_right_away),
                    DS.Type.overline, color = DS.Palette.textSecondary,
                )
                TrashPath()
            }
            val openGallery = { haptics.play(DSHaptics.Pattern.Tap); model.links.openGallery(); Unit }
            val gallery = stringResource(R.string.open_photos)
            if (isGiftReady) {
                // The gift is the way on; the gallery is one tap aside.
                DSSecondaryButton(gallery, openGallery, trailingIcon = DSGlyph.ArrowUpRight)
                DSPrimaryButton(stringResource(R.string.open_the_gift_2), {
                    if (model.gift.open()) {
                        haptics.play(DSHaptics.Pattern.Tap)
                        showsGift = true
                    }
                }, swatch = Swatch.Gold, icon = DSGlyph.Gift)
            } else {
                DSPrimaryButton(gallery, openGallery, trailingIcon = DSGlyph.ArrowUpRight)
                DSSecondaryButton(stringResource(R.string.text_continue), { haptics.play(DSHaptics.Pattern.Tap); goOn() })
            }
        }
    }
    if (showsGift) {
        DSCover({ showsGift = false; goOn() }) {
            CompressGiftReveal(
                onCompress = { showsGift = false; navigator.switchMode(com.cleanme.core.model.AppMode.CompressVideos) },
                onClose = { showsGift = false; goOn() },
            )
        }
    }
}

/** Where to find the trash, step by step: Gallery › Library › Trash. */
@Composable
fun TrashPath(modifier: Modifier = Modifier, swatch: Swatch = Swatch.Grape) {
    val steps = listOf(stringResource(R.string.gallery), stringResource(R.string.collections), stringResource(R.string.trash))
    Row(modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
        steps.forEachIndexed { index, step ->
            if (index > 0) DSIcon(DSGlyph.ChevronRight, size = 10.dp, weight = 0.18f, color = DS.Palette.textTertiary)
            val isLast = index == steps.lastIndex
            DSText(
                step, DS.Type.rounded(13, FontWeight.SemiBold),
                Modifier.background(if (isLast) swatch.soft else DS.Palette.surfaceMuted, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp),
                if (isLast) swatch.ink else DS.Palette.textPrimary, maxLines = 1,
            )
        }
    }
}

/** Square thumbnail with a “back out” button and an optional caption. Shared by every queue grid. */
@Composable
fun QueueCell(
    item: MediaItem,
    removeLabel: String,
    onRemove: () -> Unit,
    modifier: Modifier = Modifier,
    caption: String? = null,
) {
    MediaThumb(item, modifier, showsBadges = false) {
        if (caption != null) {
            DSText(
                caption, DS.Type.rounded(11, digits = true),
                Modifier.align(Alignment.BottomStart).padding(6.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.45f)).padding(horizontal = 6.dp, vertical = 3.dp),
                Color.White, maxLines = 1,
            )
        }
        DSIconButton(
            DSGlyph.Undo, removeLabel, onRemove, Modifier.align(Alignment.TopEnd),
            size = 26.dp, ground = Color.Black.copy(alpha = 0.45f), ink = Color.White,
        )
    }
}
