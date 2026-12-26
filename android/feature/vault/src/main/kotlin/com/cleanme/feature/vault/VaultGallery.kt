package com.cleanme.feature.vault

import android.content.ContextWrapper
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridItemSpanScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.core.content.FileProvider
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.compress.MediaShrinker
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSActionMenu
import com.cleanme.core.designsystem.component.DSBottomBar
import com.cleanme.core.designsystem.component.DSConfirmDialog
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSMenuItem
import com.cleanme.core.designsystem.component.DSMoreButton
import com.cleanme.core.designsystem.component.DSPillButton
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressRing
import com.cleanme.core.designsystem.component.DSSegmentedPicker
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.component.dsRowClick
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.ActionCapsule
import com.cleanme.core.ui.media.CapsuleAction
import com.cleanme.core.ui.media.MediaThumb
import com.cleanme.core.ui.media.rememberMediaSharer
import com.cleanme.core.vault.VaultAlbum
import com.cleanme.core.vault.VaultBiometrics
import com.cleanme.core.vault.VaultItem
import com.cleanme.core.vault.VaultLibrary
import com.cleanme.core.vault.ui.VaultChangeCode
import com.cleanme.core.vault.ui.VaultEmblem
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Something open over the gallery. */
private sealed interface Over {
    data class Albums(val items: List<VaultItem>) : Over
    data class Compress(val items: List<VaultItem>) : Over
    data class Actions(val item: VaultItem) : Over
    data class AlbumActions(val album: VaultAlbum) : Over
    data class Delete(val items: List<VaultItem>) : Over

    /** Naming a new album, for [items] if there are any, or an existing one. */
    data class Name(val album: VaultAlbum? = null, val items: List<VaultItem> = emptyList()) : Over
    data object Import : Over
    data object ChangeCode : Over
}

/**
 * What's inside: chips by type, favorites and albums, a grid month by month, and the same few actions
 * everywhere: back to the library, share, album, compress, delete.
 */
@Composable
internal fun VaultGallery(model: VaultViewModel, onClose: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val lock by model.lock.flow.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val sharer = rememberMediaSharer()
    val visible = model.visible(state.items)
    val selected = state.items.filter { it.id in model.selection }
    var over by remember { mutableStateOf<Over?>(null) }
    var openedId by remember { mutableStateOf<String?>(null) }
    var isMenuOpen by remember { mutableStateOf(false) }

    fun share(items: List<VaultItem>) {
        scope.launch {
            val files = model.plainFiles(items)
            sharer.share(files.map { FileProvider.getUriForFile(context, "${context.packageName}.files", it) }, items.map { it.mimeType })
        }
    }

    val restore = { items: List<VaultItem> -> model.restore(items) { haptics.play(DSHaptics.Pattern.Save) }; Unit }
    BackHandler(model.isSelecting) { model.select(false) }

    Box(Modifier.dsScreen()) {
        Column(Modifier.fillMaxSize()) {
            DSTopBar("", if (model.isSelecting) null else onClose, backGlyph = DSGlyph.Lock) {
                if (model.isSelecting) {
                    val all = visible.isNotEmpty() && visible.all { it.id in model.selection }
                    DSPillButton(stringResource(if (all) R.string.deselect_all else R.string.select_all), { model.toggleAll(visible) }, ground = Color.Transparent)
                    DSPillButton(stringResource(R.string.done), { model.select(false) }, ground = Swatch.Vault.soft, ink = Swatch.Vault.ink)
                } else {
                    DSIconButton(DSGlyph.Plus, stringResource(R.string.add_from_library), { over = Over.Import })
                    if (state.items.isNotEmpty()) DSPillButton(stringResource(R.string.select), { model.select(true) }, ground = Color.Transparent)
                    DSMoreButton(isMenuOpen, { isMenuOpen = !isMenuOpen })
                }
            }
            val format = dsFormat
            val sections = remember(visible, model.sortsByAdded) {
                visible.groupBy { Instant.ofEpochMilli(model.date(it)).atZone(ZoneId.systemDefault()).let { date -> date.year to date.monthValue } }.toList()
            }
            LazyVerticalGrid(
                GridCells.Fixed(3), Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 120.dp),
                horizontalArrangement = Arrangement.spacedBy(2.dp), verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                val wide: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }
                item(key = "header", span = wide) {
                    Header(state, if (model.isSelecting) model.selection.size else null, lock.usesBiometrics)
                }
                if (state.items.isNotEmpty()) item(key = "chips", span = wide) {
                    Chips(state, model.filter, { haptics.play(DSHaptics.Pattern.Select); model.filter = it }, { over = Over.AlbumActions(it) }) { over = Over.Name() }
                }
                when {
                    !state.isLoaded -> item(key = "loading", span = wide) { Box(Modifier.padding(top = 120.dp), Alignment.Center) { DSSpinner(size = 28.dp, color = Swatch.Vault.ink) } }
                    state.items.isEmpty() -> item(key = "empty", span = wide) { EmptyVault { over = Over.Import } }
                    visible.isEmpty() -> item(key = "none", span = wide) {
                        DSEmptyState(
                            model.filter.glyph ?: DSGlyph.Images, stringResource(R.string.nothing_yet),
                            stringResource(
                                when (model.filter) {
                                    VaultFilter.Favorites -> R.string.tap_the_heart_on_anything_you
                                    is VaultFilter.Album -> R.string.select_photos_and_tap_add_to
                                    else -> R.string.hidden_files_of_this_type_will
                                },
                            ),
                            Modifier.padding(top = DS.Space.xxxl), Swatch.Vault,
                        )
                    }
                    else -> for ((month, items) in sections) {
                        item(key = "$month", span = wide) {
                            DSText("${format.monthName(month.second)} ${month.first}", DS.Type.headline, Modifier.padding(horizontal = DS.Space.screen).padding(top = DS.Space.s, bottom = DS.Space.xxs))
                        }
                        items(items, key = { it.id }) { item ->
                            VaultCell(
                                model, item, if (model.isSelecting) item.id in model.selection else null,
                                { if (model.isSelecting) { haptics.play(DSHaptics.Pattern.Tap); model.toggle(item.id) } else openedId = item.id },
                                { haptics.play(DSHaptics.Pattern.Save); if (!model.isSelecting) over = Over.Actions(item) }, Modifier.animateItem(),
                            )
                        }
                    }
                }
            }
        }
        AnimatedVisibility(model.isSelecting, Modifier.align(Alignment.BottomCenter), slideInVertically { it } + fadeIn(), slideOutVertically { it } + fadeOut()) {
            ActionCapsule(
                listOf(
                    CapsuleAction(DSGlyph.Restore, stringResource(R.string.restore)) { restore(selected) },
                    CapsuleAction(DSGlyph.Share, stringResource(R.string.share_2)) { share(selected) },
                    CapsuleAction(DSGlyph.Images, stringResource(R.string.add_to_album_2)) { over = Over.Albums(selected) },
                    CapsuleAction(DSGlyph.Squeeze, stringResource(R.string.compress_2)) { over = Over.Compress(selected) },
                    CapsuleAction(DSGlyph.Trash, stringResource(R.string.delete_2), isDestructive = true) { over = Over.Delete(selected) },
                ),
                enabled = selected.isNotEmpty(),
            )
        }
        VaultMenu(model, lock.usesBiometrics, isMenuOpen, { isMenuOpen = false }) { over = Over.ChangeCode }
        openedId?.let { id ->
            VaultViewer(
                model, visible, id, { openedId = null },
                VaultViewerActions(
                    { restore(listOf(it)) }, { share(listOf(it)) }, { model.toggleFavorite(listOf(it)) }, { over = Over.Albums(listOf(it)) }, { over = Over.Compress(listOf(it)) },
                    { over = Over.Delete(listOf(it)) },
                ),
            )
        }
    }

    val dismiss = { over = null }
    when (val shown = over) {
        is Over.Albums -> AlbumsSheet(model, state, shown.items, dismiss) { over = Over.Name(items = shown.items) }
        is Over.Compress -> CompressSheet(model, state, shown.items, dismiss)
        is Over.Actions -> ItemActionsSheet(model, shown.item, dismiss, { restore(listOf(it)) }, { share(listOf(it)) }, { over = Over.Albums(listOf(it)) }, { over = Over.Compress(listOf(it)) }) {
            over = Over.Delete(listOf(it))
        }
        is Over.AlbumActions -> ActionsSheet(
            dismiss, listOf(
                DSMenuItem(stringResource(R.string.rename), DSGlyph.Pencil) { over = Over.Name(shown.album) },
                DSMenuItem(stringResource(R.string.delete_album), DSGlyph.Trash, isDestructive = true) { over = null; model.deleteAlbum(shown.album.id) },
            ),
        )
        is Over.Name -> NameDialog(shown.album?.title, dismiss) { title ->
            over = null
            if (shown.album != null) model.renameAlbum(shown.album.id, title) else model.createAlbum(title, shown.items)
        }
        is Over.Delete -> {
            val count = shown.items.size
            DSConfirmDialog(
                if (count == 1) stringResource(R.string.delete_forever_2) else pluralStringResource(R.plurals.delete_files_forever, count, count),
                stringResource(
                    if (count > 1) R.string.the_files_will_be_erased_from
                    else if (shown.items.firstOrNull()?.isVideo == true) R.string.the_video_will_be_erased_from
                    else R.string.the_photo_will_be_erased_from,
                ),
                stringResource(R.string.delete_forever), { over = null; model.delete(shown.items) { haptics.play(DSHaptics.Pattern.Delete) } }, dismiss,
            )
        }
        Over.Import -> LibraryPicker(model, dismiss) { over = null; model.add(it) }
        Over.ChangeCode -> VaultChangeCode(model.lock) { isChanged -> over = null; if (isChanged) model.codeChanged() }
        null -> Unit
    }
}

@Composable
private fun Header(state: VaultLibrary.State, selected: Int?, usesBiometrics: Boolean) {
    val videos = state.items.count { it.isVideo }
    val photos = state.items.size - videos
    Column(Modifier.padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s), Arrangement.spacedBy(DS.Space.xxs)) {
        DSFittingText(
            when (selected) {
                null -> stringResource(R.string.vault)
                0 -> stringResource(R.string.select_items)
                else -> stringResource(R.string.selected, selected)
            },
            DS.Type.display,
        )
        DSText(
            when {
                !state.isLoaded -> stringResource(R.string.opening)
                state.items.isEmpty() ->
                    if (usesBiometrics) stringResource(R.string.passcode_and_fingerprint_only_on_this) else stringResource(R.string.passcode_protected_only_on_this_phone)
                else -> listOfNotNull(
                    if (photos > 0) pluralStringResource(R.plurals.photos, photos, photos) else null, if (videos > 0) pluralStringResource(R.plurals.videos, videos, videos) else null,
                    dsFormat.bytes(state.items.sumOf { it.bytes }),
                ).joinToString(" · ")
            },
            DS.Type.callout, color = DS.Palette.textSecondary,
        )
    }
}

private val VaultFilter.glyph: DSGlyph?
    get() = when (this) {
        VaultFilter.All -> null
        VaultFilter.Photos -> DSGlyph.Photo
        VaultFilter.Videos -> DSGlyph.Video
        VaultFilter.Motion -> DSGlyph.Live
        VaultFilter.Favorites -> DSGlyph.HeartFill
        is VaultFilter.Album -> DSGlyph.Images
    }

@Composable
private fun VaultFilter.title(albums: List<VaultAlbum>): String = when (this) {
    VaultFilter.All -> stringResource(R.string.all_2)
    VaultFilter.Photos -> stringResource(R.string.photos_4)
    VaultFilter.Videos -> stringResource(R.string.videos_4)
    VaultFilter.Motion -> "Live"
    VaultFilter.Favorites -> stringResource(R.string.favorites)
    is VaultFilter.Album -> albums.firstOrNull { it.id == id }?.title ?: stringResource(R.string.album)
}

@Composable
private fun Chips(state: VaultLibrary.State, current: VaultFilter, onSelect: (VaultFilter) -> Unit, onHoldAlbum: (VaultAlbum) -> Unit, onNewAlbum: () -> Unit) {
    LazyRow(Modifier.padding(bottom = DS.Space.xs), contentPadding = PaddingValues(horizontal = DS.Space.screen), horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
        val filters = VaultFilter.fixed(state.items) + state.albums.map { VaultFilter.Album(it.id) }
        items(filters.size) { index ->
            val filter = filters[index]
            val isOn = filter == current
            val count = state.items.count(filter::matches)
            val ink = if (isOn) Swatch.Vault.onFill else DS.Palette.textPrimary
            Row(
                Modifier.height(36.dp).clip(CircleShape).background(if (isOn) Swatch.Vault.fill else DS.Palette.surface)
                    .border(1.dp, if (isOn) Color.Transparent else DS.Palette.hairline, CircleShape).semantics { selected = isOn }
                    .combinedClickable(onLongClick = { (filter as? VaultFilter.Album)?.let { album -> state.albums.firstOrNull { it.id == album.id } }?.let(onHoldAlbum) }) { onSelect(filter) }
                    .padding(horizontal = DS.Space.s),
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
            ) {
                filter.glyph?.let { DSIcon(it, size = 15.dp, weight = 0.11f, color = ink) }
                DSText(filter.title(state.albums), DS.Type.rounded(15, FontWeight.SemiBold), color = ink, maxLines = 1)
                if (count > 0 && filter != VaultFilter.All) DSText("$count", DS.Type.rounded(15, FontWeight.SemiBold, digits = true), color = if (isOn) ink else DS.Palette.textSecondary)
            }
        }
        item {
            val label = stringResource(R.string.new_album)
            val stroke = DS.Palette.stroke
            Row(
                Modifier.semantics { contentDescription = label }.dsPressable(pressedScale = 0.94f, onClick = onNewAlbum).height(36.dp).drawBehind {
                    drawRoundRect(stroke, cornerRadius = CornerRadius(size.height / 2), style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))))
                }.padding(horizontal = DS.Space.s),
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
            ) {
                DSIcon(DSGlyph.Plus, size = 13.dp, weight = 0.15f, color = DS.Palette.textSecondary)
                DSText(stringResource(R.string.album), DS.Type.rounded(15, FontWeight.SemiBold), color = DS.Palette.textSecondary, maxLines = 1)
            }
        }
    }
}

@Composable
internal fun VaultThumbnail(model: VaultViewModel, id: String, version: Long, modifier: Modifier = Modifier, scale: ContentScale = ContentScale.Crop) {
    val image by produceState<ImageBitmap?>(null, id, version) { value = model.thumbnail(id)?.asImageBitmap() }
    Box(modifier.background(DS.Palette.surfaceMuted)) { image?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = scale) } }
}

@Composable
private fun VaultCell(model: VaultViewModel, item: VaultItem, isSelected: Boolean?, onClick: () -> Unit, onHold: () -> Unit, modifier: Modifier) {
    val label = stringResource(if (item.isVideo) R.string.video else R.string.photo_2)
    Box(
        modifier.aspectRatio(1f).semantics { contentDescription = label; if (isSelected != null) selected = isSelected }.combinedClickable(onLongClick = onHold, onClick = onClick),
    ) {
        VaultThumbnail(model, item.id, item.bytes, Modifier.fillMaxSize())
        if (item.isFavorite || item.isMotion || item.isVideo) {
            Row(
                Modifier.align(Alignment.BottomStart).padding(DS.Space.xxs).background(DS.Palette.scrim, CircleShape).padding(horizontal = 6.dp, vertical = 3.dp),
                Arrangement.spacedBy(4.dp), Alignment.CenterVertically,
            ) {
                if (item.isFavorite) DSIcon(DSGlyph.HeartFill, size = 11.dp, color = Color.White)
                if (item.isMotion) DSIcon(DSGlyph.Live, size = 12.dp, color = Color.White)
                if (item.isVideo) DSText(DSFormat.duration(item.durationMs), DS.Type.rounded(11, digits = true), color = Color.White)
            }
        }
        if (isSelected != null) {
            if (isSelected) Box(Modifier.fillMaxSize().border(3.dp, Swatch.Vault.fill))
            DSSelectionCheck(isSelected, Modifier.align(Alignment.BottomEnd).padding(6.dp), Swatch.Vault, 24.dp)
        }
    }
}

@Composable
private fun EmptyVault(onAdd: () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = DS.Space.xl).padding(top = DS.Space.xxl), Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally) {
        VaultEmblem(96.dp, isOpen = true)
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
            DSText(stringResource(R.string.nothing_here_yet), DS.Type.title)
            DSText(
                stringResource(R.string.while_swiping_open_the_menu_and), DS.Type.callout, color = DS.Palette.textSecondary,
                align = TextAlign.Center,
            )
        }
        // The swipe screen's “…” with its menu row under it: shows where hiding lives.
        Column(Modifier.clearAndSetSemantics { }, Arrangement.spacedBy(DS.Space.xs), Alignment.End) {
            Box(Modifier.size(40.dp).background(DS.Palette.surfaceMuted, CircleShape), Alignment.Center) { DSIcon(DSGlyph.More, size = 20.dp, weight = 0.13f) }
            Row(Modifier.width(248.dp).dsSurface().padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
                DSGlyphBadge(DSGlyph.Lock, swatch = Swatch.Vault, size = 32.dp)
                DSText(stringResource(R.string.hide_in_vault), DS.Type.headline)
            }
        }
        DSPrimaryButton(stringResource(R.string.add_from_library), onAdd, icon = DSGlyph.Plus)
    }
}

/** Sorting and security, under the “…”. */
@Composable
private fun VaultMenu(model: VaultViewModel, usesBiometrics: Boolean, isOpen: Boolean, onDismiss: () -> Unit, onChangeCode: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val activity = generateSequence(context) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<FragmentActivity>().firstOrNull()
    val hasBiometrics = remember { VaultBiometrics.isAvailable(context) }
    val reason = stringResource(R.string.unlock_the_vault_with_your_fingerprint)
    val cancel = stringResource(R.string.cancel)
    DSActionMenu(
        isOpen, onDismiss,
        buildList {
            for (byAdded in listOf(false, true)) {
                add(
                    DSMenuItem(
                        stringResource(if (byAdded) R.string.by_date_added else R.string.by_date_taken), if (model.sortsByAdded == byAdded) DSGlyph.Check else if (byAdded) DSGlyph.Lock else DSGlyph.Calendar,
                        if (model.sortsByAdded == byAdded) Swatch.Keep else Swatch.Vault,
                    ) { model.sort(byAdded) },
                )
            }
            if (hasBiometrics && activity != null) {
                add(
                    DSMenuItem(stringResource(if (usesBiometrics) R.string.turn_off_fingerprint else R.string.turn_on_fingerprint), DSGlyph.Fingerprint, Swatch.Vault, startsGroup = true) {
                        if (usesBiometrics) model.lock.setBiometrics(false)
                        else scope.launch { if (VaultBiometrics.authenticate(activity, reason, cancel)) model.lock.setBiometrics(true) }
                    },
                )
            }
            add(DSMenuItem(stringResource(R.string.change_passcode), DSGlyph.Lock, Swatch.Vault, startsGroup = !hasBiometrics, onClick = onChangeCode))
        },
    )
}

@Composable
private fun ItemActionsSheet(
    model: VaultViewModel,
    item: VaultItem,
    onDismiss: () -> Unit,
    onRestore: (VaultItem) -> Unit,
    onShare: (VaultItem) -> Unit,
    onAlbum: (VaultItem) -> Unit,
    onCompress: (VaultItem) -> Unit,
    onDelete: (VaultItem) -> Unit,
) = ActionsSheet(
    onDismiss,
    listOf(
        DSMenuItem(stringResource(R.string.restore_to_library), DSGlyph.Restore) { onDismiss(); onRestore(item) },
        DSMenuItem(stringResource(R.string.share_2), DSGlyph.Share) { onDismiss(); onShare(item) },
        DSMenuItem(stringResource(if (item.isFavorite) R.string.remove_from_favorites else R.string.add_to_favorites), DSGlyph.HeartFill) { onDismiss(); model.toggleFavorite(listOf(item)) },
        DSMenuItem(stringResource(R.string.add_to_album_2), DSGlyph.Images) { onAlbum(item) },
        DSMenuItem(stringResource(R.string.compress_2), DSGlyph.Squeeze) { onCompress(item) },
        DSMenuItem(stringResource(R.string.delete_forever), DSGlyph.Trash, isDestructive = true) { onDelete(item) },
    ),
)

@Composable
internal fun ActionsSheet(onDismiss: () -> Unit, actions: List<DSMenuItem>) {
    DSSheet(onDismiss) {
        Column(Modifier.padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s)) {
            for (action in actions) {
                val ink = if (action.isDestructive) Swatch.Delete.ink else DS.Palette.textPrimary
                Row(Modifier.fillMaxWidth().clip(DS.Shape.m).dsRowClick(onClick = action.onClick).padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
                    DSIcon(action.glyph, size = 22.dp, weight = 0.1f, color = ink)
                    DSText(action.title, DS.Type.headline, color = ink)
                }
            }
        }
    }
}

/** Vault albums with a tick where the chosen items already are. A tap adds them or takes them out. */
@Composable
private fun AlbumsSheet(model: VaultViewModel, state: VaultLibrary.State, items: List<VaultItem>, onDismiss: () -> Unit, onNew: () -> Unit) {
    val haptics = LocalHaptics.current
    val ids = items.mapTo(HashSet()) { it.id }
    // Read again so the ticks follow the albums.
    val current = state.items.filter { it.id in ids }
    DSSheet(onDismiss) {
        Column(
            Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.m), Arrangement.spacedBy(DS.Space.xs),
        ) {
            DSText(stringResource(R.string.add_to_album_2), DS.Type.title, Modifier.padding(bottom = DS.Space.xs))
            AlbumRow(DSGlyph.Plus, stringResource(R.string.new_album), null, null, onNew)
            for (album in state.albums) {
                val count = state.items.count { album.id in it.albums }
                AlbumRow(DSGlyph.Images, album.title, pluralStringResource(R.plurals.files, count, count), current.isNotEmpty() && current.all { album.id in it.albums }) {
                    haptics.play(DSHaptics.Pattern.Tap)
                    model.toggleAlbum(current, album)
                }
            }
            DSPrimaryButton(stringResource(R.string.done), onDismiss, Modifier.padding(top = DS.Space.xs), Swatch.Vault)
        }
    }
}

@Composable
private fun AlbumRow(glyph: DSGlyph, title: String, detail: String?, isOn: Boolean?, onClick: () -> Unit) {
    Row(Modifier.dsPressable(onClick = onClick).fillMaxWidth().dsSurface().padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        DSGlyphBadge(glyph, swatch = Swatch.Vault)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSText(title, DS.Type.headline, maxLines = 1)
            if (detail != null) DSText(detail, DS.Type.caption, color = DS.Palette.textSecondary)
        }
        if (isOn != null) DSSelectionCheck(isOn, swatch = Swatch.Vault)
    }
}

/** Two levels, the expected result, one button. Re-encodes inside the vault. */
@Composable
private fun CompressSheet(model: VaultViewModel, state: VaultLibrary.State, items: List<VaultItem>, onDismiss: () -> Unit) {
    var level by remember { mutableStateOf(MediaShrinker.Level.Gentle) }
    var isRunning by remember { mutableStateOf(false) }
    val haptics = LocalHaptics.current
    val format = dsFormat
    DSSheet({ if (!isRunning) onDismiss() }, isDismissable = !isRunning) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.m).heightIn(min = 340.dp),
            Arrangement.spacedBy(DS.Space.l, Alignment.CenterVertically), Alignment.CenterHorizontally,
        ) {
            val progress = state.compressing
            if (isRunning) {
                val (done, total) = progress ?: (items.size to items.size)
                DSProgressRing(done.toFloat() / total.coerceAtLeast(1), Modifier.size(140.dp), Swatch.Grape, 12.dp) {
                    DSText("$done/$total", DS.Type.rounded(26, FontWeight.ExtraBold, digits = true))
                }
                DSText(stringResource(R.string.compressing_inside_the_vault), DS.Type.callout, color = DS.Palette.textSecondary)
            } else {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
                    DSText(pluralStringResource(R.plurals.compress_files, items.size, items.size), DS.Type.title)
                    DSText(stringResource(R.string.the_copy_in_your_vault_gets), DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
                }
                LevelPicker(level, model.estimate(items, level)) { level = it }
                DSPrimaryButton(stringResource(R.string.compress_2), {
                    isRunning = true
                    model.compress(items, level) { haptics.play(DSHaptics.Pattern.Save); onDismiss() }
                }, icon = DSGlyph.Squeeze)
            }
            if (progress == null && !isRunning) Unit else DSText(format.bytes(items.sumOf { it.bytes }), DS.Type.caption, color = DS.Palette.textTertiary)
        }
    }
}

/** Gentle or stronger, with “now → after” under it. */
@Composable
internal fun LevelPicker(level: MediaShrinker.Level, sizes: Pair<Long, Long>, onSelect: (MediaShrinker.Level) -> Unit) {
    val format = dsFormat
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.m)) {
        DSSegmentedPicker(level, MediaShrinker.Level.entries.map { it to stringResource(it.title) }, onSelect, swatch = Swatch.Grape, height = 48)
        Row(Modifier.fillMaxWidth().dsSurface().padding(DS.Space.m), Arrangement.spacedBy(DS.Space.m), Alignment.CenterVertically) {
            SizeColumn(stringResource(R.string.now_2), format.bytes(sizes.first), DS.Palette.textPrimary, Modifier.weight(1f))
            DSIcon(DSGlyph.ArrowRight, size = 18.dp, weight = 0.14f, color = DS.Palette.textTertiary)
            SizeColumn(stringResource(R.string.after_2), format.bytes(sizes.second), Swatch.Grape.ink, Modifier.weight(1f))
        }
        DSText(stringResource(level.detail), DS.Type.caption, color = DS.Palette.textSecondary, align = TextAlign.Center)
    }
}

@Composable
private fun SizeColumn(title: String, value: String, ink: Color, modifier: Modifier) {
    Column(modifier, Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally) {
        DSText(title, DS.Type.caption, color = DS.Palette.textSecondary)
        DSFittingText(value, DS.Type.rounded(24, FontWeight.ExtraBold, digits = true), color = ink)
    }
}

/** An album's name, new or changed. */
@Composable
private fun NameDialog(current: String?, onDismiss: () -> Unit, onConfirm: (String) -> Unit) {
    var title by remember { mutableStateOf(current.orEmpty()) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { delay(150); focus.requestFocus() }
    Dialog(onDismiss) {
        Column(Modifier.background(DS.Palette.sheet, DS.Shape.xl).padding(DS.Space.l), Arrangement.spacedBy(DS.Space.m)) {
            DSText(stringResource(if (current == null) R.string.new_album else R.string.rename), DS.Type.title)
            BasicTextField(
                title, { title = it.take(40) },
                Modifier.fillMaxWidth().focusRequester(focus).background(DS.Palette.surfaceMuted, DS.Shape.m).border(DS.Line.emphasis, Swatch.Vault.ink, DS.Shape.m).padding(DS.Space.m),
                textStyle = DS.Type.body.copy(color = DS.Palette.textPrimary), singleLine = true, cursorBrush = SolidColor(Swatch.Vault.ink),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { if (title.isNotBlank()) onConfirm(title) }),
            ) { field ->
                Box {
                    if (title.isEmpty()) DSText(stringResource(R.string.name), DS.Type.body, color = DS.Palette.textTertiary)
                    field()
                }
            }
            DSPrimaryButton(stringResource(if (current == null) R.string.create else R.string.save), { onConfirm(title) }, swatch = Swatch.Vault, enabled = title.isNotBlank())
            DSPlainButton(stringResource(R.string.cancel), onDismiss)
        }
    }
}

/** The user's library as a grid to pick from; what's picked goes into the vault. */
@Composable
private fun LibraryPicker(model: VaultViewModel, onClose: () -> Unit, onAdd: (List<MediaItem>) -> Unit) {
    val items by produceState<List<MediaItem>?>(null) { value = model.libraryItems() }
    var picked by remember { mutableStateOf(emptySet<Long>()) }
    val haptics = LocalHaptics.current
    DSCover(onClose) {
        Column(Modifier.dsScreen()) {
            DSTopBar(stringResource(R.string.add_from_library), onClose, backGlyph = DSGlyph.Cross)
            val all = items
            if (all == null) {
                Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner(size = 28.dp, color = Swatch.Vault.ink) }
                return@Column
            }
            LazyVerticalGrid(
                GridCells.Fixed(4), Modifier.weight(1f), contentPadding = PaddingValues(bottom = DS.Space.xl), horizontalArrangement = Arrangement.spacedBy(2.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                items(all, key = { it.id }) { item ->
                    val isPicked = item.id in picked
                    MediaThumb(
                        item, Modifier.semantics { selected = isPicked }.clickable { haptics.play(DSHaptics.Pattern.Tap); picked = if (isPicked) picked - item.id else picked + item.id }, 96.dp, 0.dp,
                    ) { DSSelectionCheck(isPicked, Modifier.align(Alignment.TopEnd).padding(5.dp), Swatch.Vault, 22.dp) }
                }
            }
            if (picked.isNotEmpty()) {
                DSBottomBar {
                    DSPrimaryButton(stringResource(R.string.hide_2, pluralStringResource(R.plurals.files, picked.size, picked.size)), { onAdd(all.filter { it.id in picked }) }, swatch = Swatch.Vault, icon = DSGlyph.Lock)
                }
            }
        }
    }
}
