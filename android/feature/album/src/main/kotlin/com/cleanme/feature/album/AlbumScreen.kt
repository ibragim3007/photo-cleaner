package com.cleanme.feature.album

import com.cleanme.core.resources.R
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.cleanme.core.data.album.Album
import com.cleanme.core.data.album.AlbumStore
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSConfirmDialog
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.MediaItem
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.media.MediaThumb
import com.cleanme.core.ui.media.MediaViewer
import com.cleanme.core.ui.media.MediaViewerAction
import com.cleanme.core.ui.media.rememberMediaSharer
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class AlbumViewModel @Inject constructor(
    handle: SavedStateHandle,
    private val store: AlbumStore,
    library: MediaLibrary,
    val links: AppLinks,
) : ViewModel() {
    data class State(val album: Album, val items: List<MediaItem>)

    private val id: String = checkNotNull(handle[ARG_ID])

    /** `null` while loading, and once the album is gone. */
    val state: StateFlow<State?> = combine(store.albums, library.revision) { albums, _ ->
        albums.firstOrNull { it.id == id }?.let { State(it, library.snapshot().items(it.items)) }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), null)

    fun remove(item: MediaItem) = store.remove(item.id, id)
    fun delete() = store.delete(id)

    companion object {
        const val ARG_ID = "albumId"
    }
}

/** An album's photos in a tight grid. Tap to look closer. */
@Composable
fun AlbumScreen() {
    val model = hiltViewModel<AlbumViewModel>()
    val state by model.state.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val sharer = rememberMediaSharer()
    val scope = rememberCoroutineScope()
    var opened by rememberSaveable { mutableStateOf<Long?>(null) }
    var confirmsDelete by remember { mutableStateOf(false) }
    val album = state?.album
    val items = state?.items.orEmpty()

    Column(Modifier.fillMaxSize().background(DS.Palette.background)) {
        DSTopBar(
            "", navigator::back, backGlyph = DSGlyph.Cross,
            titleContent = {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    DSText(album?.title.orEmpty(), DS.Type.headline, maxLines = 1, align = TextAlign.Center)
                    if (state != null) DSText(summary(items), DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1)
                }
            },
        ) {
            if (album != null) DSIconButton(DSGlyph.Trash, stringResource(R.string.delete_album), { confirmsDelete = true })
        }
        if (album != null && items.isEmpty()) {
            Box(Modifier.fillMaxSize(), Alignment.Center) {
                DSEmptyState(
                    if (album.isMoments) DSGlyph.Star else DSGlyph.Images, stringResource(R.string.nothing_here_yet),
                    stringResource(if (album.isMoments) R.string.swipe_a_photo_or_video_down else R.string.add_photos_with_the_album_button),
                    swatch = if (album.isMoments) Swatch.Gold else Swatch.Keep,
                )
            }
        } else {
            LazyVerticalGrid(
                GridCells.Fixed(3), Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 3.dp, end = 3.dp, bottom = DS.Space.xxxl),
                horizontalArrangement = Arrangement.spacedBy(3.dp), verticalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                items(items, key = { it.id }) { item ->
                    MediaThumb(
                        item, Modifier.animateItem().clickable { haptics.play(DSHaptics.Pattern.Tap); opened = item.id }, radius = 6.dp,
                    )
                }
            }
        }
    }
    opened?.let { id ->
        DSCover({ opened = null }) {
            MediaViewer(
                items, id, { opened = null },
                listOf(
                    MediaViewerAction(DSGlyph.Share, R.string.share_2) { scope.launch { sharer.share(it) } },
                    MediaViewerAction(DSGlyph.Minus, R.string.remove_from_album) { haptics.play(DSHaptics.Pattern.Tap); model.remove(it) },
                ),
            )
        }
    }
    if (confirmsDelete) {
        DSConfirmDialog(
            stringResource(R.string.delete_this_album), stringResource(R.string.the_photos_stay_in_your_library), stringResource(R.string.delete_album),
            { model.delete(); navigator.back() }, { confirmsDelete = false },
        )
    }
}

@Composable
private fun summary(items: List<MediaItem>): String {
    val videos = items.count { it.isVideo }
    val photos = items.size - videos
    return listOfNotNull(
        if (photos > 0) pluralStringResource(R.plurals.photos, photos, photos) else null,
        if (videos > 0) pluralStringResource(R.plurals.videos, videos, videos) else null,
    ).joinToString(" · ").ifEmpty { stringResource(R.string.empty) }
}
