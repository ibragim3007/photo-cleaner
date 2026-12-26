package com.cleanme.core.ui.album

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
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
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.cleanme.core.data.album.Album
import com.cleanme.core.data.album.AlbumChoice
import com.cleanme.core.data.album.AlbumEvent
import com.cleanme.core.data.album.AlbumStore
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.media.MediaImage
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

/** Gold star for “Best Moments”, a green stack for the user's own albums. */
val Album.swatch: Swatch get() = if (isMoments) Swatch.Gold else Swatch.Keep
val Album.glyph: DSGlyph get() = if (isMoments) DSGlyph.StarFill else DSGlyph.Images

/** “★ Added to “Best Moments” | Open”. Keyed by album, so a run of swipes updates one banner. */
fun albumToast(strings: Strings, album: Album, event: AlbumEvent, onOpen: () -> Unit) = DSToast(
    glyph = album.glyph,
    text = strings.get(
        when (event) {
            AlbumEvent.Added -> R.string.added_to
            AlbumEvent.AlreadyThere -> R.string.already_in
            AlbumEvent.Created -> R.string.created_album
        },
        album.title,
    ),
    swatch = album.swatch, actionTitle = strings.get(R.string.open), key = "album-${album.id}", onAction = onOpen,
)

/**
 * Asks “which album?” for one item and waits for the answer. A deck holds its card meanwhile, so
 * the photo flies off only once an album is picked.
 */
@Stable
class AlbumPicker {
    internal class Request(val item: MediaItem, val answer: CompletableDeferred<AlbumChoice?> = CompletableDeferred())

    internal var request by mutableStateOf<Request?>(null)

    suspend fun pick(item: MediaItem): AlbumChoice? {
        request?.answer?.complete(null)
        val next = Request(item)
        request = next
        try { return next.answer.await() } finally { if (request === next) request = null }
    }
}

@Composable
fun rememberAlbumPicker() = remember { AlbumPicker() }

@HiltViewModel
class AlbumPickerViewModel @Inject constructor(val store: AlbumStore, private val library: MediaLibrary) : ViewModel() {
    val snapshot = MutableStateFlow(library.cached() ?: LibrarySnapshot.Empty)

    init {
        viewModelScope.launch { snapshot.value = library.snapshot() }
    }
}

/** Shows the sheet whenever [picker] asks. */
@Composable
fun AlbumPickerHost(picker: AlbumPicker) {
    val request = picker.request ?: return
    DSSheet({ request.answer.complete(null) }) { AlbumPickerSheet(request.item) { request.answer.complete(it) } }
}

private val TILE = 100.dp

private data class Tile(val id: String, val title: String, val detail: String, val cover: MediaItem?, val isMember: Boolean, val isSuggestion: Boolean, val choice: AlbumChoice)

/**
 * The user's albums in one row, the most recently used first and already picked, so the usual case
 * is swipe, tap the button. “+” names a new album right in the sheet.
 */
@Composable
private fun AlbumPickerSheet(item: MediaItem, onPick: (AlbumChoice) -> Unit) {
    val model = hiltViewModel<AlbumPickerViewModel>()
    val albums by model.store.albums.collectAsStateWithLifecycle()
    val library by model.snapshot.collectAsStateWithLifecycle()
    val haptics = LocalHaptics.current
    var isNaming by remember { mutableStateOf(false) }
    var title by remember { mutableStateOf("") }

    val empty = stringResource(R.string.empty)
    val here = stringResource(R.string.already_here)
    val new = stringResource(R.string.text_new)
    val tiles = if (albums.isEmpty()) {
        // With none yet, “Best Moments” waits to be made on first use.
        val moments = model.store.momentsTitle
        listOf(Tile("suggested", moments, new, null, isMember = false, isSuggestion = true, AlbumChoice.New(moments, isMoments = true)))
    } else {
        albums.map { album ->
            val isMember = item.id in album.items
            Tile(
                album.id, album.title, if (isMember) here else if (album.items.isEmpty()) empty else "${album.items.size}",
                album.items.firstNotNullOfOrNull { library.byId[it] }, isMember, album.isMoments, AlbumChoice.Existing(album.id),
            )
        }
    }
    var selected by remember { mutableStateOf((tiles.firstOrNull { !it.isMember } ?: tiles.first()).id) }
    val tile = tiles.firstOrNull { it.id == selected } ?: tiles.first()
    val confirm = {
        if (!isNaming) onPick(tile.choice) else if (title.isNotBlank()) onPick(AlbumChoice.New(title.trim()))
    }

    Column(Modifier.padding(top = DS.Space.s, bottom = DS.Space.l), Arrangement.spacedBy(DS.Space.l)) {
        Row(Modifier.padding(horizontal = DS.Space.xl), verticalAlignment = Alignment.CenterVertically) {
            DSText(stringResource(if (isNaming) R.string.new_album else R.string.add_to_album_2), DS.Type.title, Modifier.weight(1f))
            val turn by animateFloatAsState(if (isNaming) 45f else 0f, DS.Motion.standard(), label = "plus")
            DSIconButton(
                DSGlyph.Plus, stringResource(if (isNaming) R.string.back_to_albums else R.string.new_album),
                { haptics.play(DSHaptics.Pattern.Tap); isNaming = !isNaming; title = "" },
                Modifier.graphicsLayer { rotationZ = turn }, ground = DS.Palette.surfaceMuted,
            )
        }
        AnimatedContent(
            isNaming, transitionSpec = {
                val side = if (targetState) 1 else -1
                (slideInHorizontally { it / 6 * side } + fadeIn()) togetherWith (slideOutHorizontally { -it / 6 * side } + fadeOut())
            }, label = "naming",
        ) { naming ->
            if (naming) {
                NamingRow(item, title, { title = it }, confirm)
            } else {
                LazyRow(contentPadding = PaddingValues(horizontal = DS.Space.xl), horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                    items(tiles, key = { it.id }) { entry ->
                        AlbumTile(entry, entry.id == tile.id) {
                            haptics.play(DSHaptics.Pattern.Tap)
                            selected = entry.id
                        }
                    }
                }
            }
        }
        DSPrimaryButton(
            when {
                isNaming -> stringResource(R.string.create_and_add)
                tile.isMember -> stringResource(R.string.done)
                else -> stringResource(R.string.add_to, tile.title)
            },
            confirm, Modifier.padding(horizontal = DS.Space.xl), enabled = !isNaming || title.isNotBlank(),
        )
    }
}

@Composable
private fun NamingRow(item: MediaItem, title: String, onChange: (String) -> Unit, onDone: () -> Unit) {
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    Row(Modifier.padding(horizontal = DS.Space.xl), Arrangement.spacedBy(DS.Space.m), Alignment.CenterVertically) {
        MediaImage(item, TILE, Modifier.size(TILE).clip(DS.Shape.m).background(DS.Palette.surfaceMuted).border(3.dp, DS.Palette.accent, DS.Shape.m))
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
            BasicTextField(
                title, onChange, Modifier.fillMaxWidth().focusRequester(focus), singleLine = true,
                textStyle = DS.Type.rounded(20, FontWeight.SemiBold).copy(color = DS.Palette.textPrimary),
                cursorBrush = SolidColor(DS.Palette.accent),
                keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { onDone() }),
                decorationBox = { field ->
                    Box(Modifier.background(DS.Palette.surfaceMuted, DS.Shape.m).padding(DS.Space.m), Alignment.CenterStart) {
                        if (title.isEmpty()) DSText(stringResource(R.string.name), DS.Type.rounded(20, FontWeight.SemiBold), color = DS.Palette.textTertiary)
                        field()
                    }
                },
            )
            DSText(stringResource(R.string.this_photo_will_be_the_first), DS.Type.caption, color = DS.Palette.textSecondary)
        }
    }
}

@Composable
private fun AlbumTile(tile: Tile, isSelected: Boolean, onClick: () -> Unit) {
    val scale by animateFloatAsState(if (isSelected) 1f else 0.96f, DS.Motion.springOf(0.3f, 0.7f), label = "tile")
    val edge by animateColorAsState(if (isSelected) DS.Palette.accent else DS.Palette.hairline, label = "edge")
    Column(Modifier.width(TILE).dsPressable(pressedScale = 0.94f, onClick = onClick), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
        Box(
            Modifier.size(TILE).graphicsLayer { scaleX = scale; scaleY = scale }.clip(DS.Shape.m)
                .background(if (tile.isSuggestion) Swatch.Gold.fill else DS.Palette.surfaceMuted)
                .border(if (isSelected) 3.dp else 1.dp, edge, DS.Shape.m),
            Alignment.Center,
        ) {
            if (tile.cover != null) {
                MediaImage(tile.cover, TILE, Modifier.fillMaxSize())
            } else {
                DSIcon(
                    if (tile.isSuggestion) DSGlyph.StarFill else DSGlyph.Images, size = 36.dp,
                    color = if (tile.isSuggestion) Swatch.Gold.onFill else DS.Palette.textTertiary,
                )
            }
            if (isSelected) DSSelectionCheck(true, Modifier.align(Alignment.TopEnd).padding(6.dp), size = 24.dp)
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            DSFittingText(tile.title, DS.Type.rounded(15, FontWeight.SemiBold), align = TextAlign.Center, minScale = 0.8f)
            DSFittingText(
                tile.detail, DS.Type.caption, color = if (tile.isMember) Swatch.Keep.ink else DS.Palette.textSecondary, align = TextAlign.Center,
            )
        }
    }
}
