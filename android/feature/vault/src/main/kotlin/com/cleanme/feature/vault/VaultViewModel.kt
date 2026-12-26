package com.cleanme.feature.vault

import android.graphics.Bitmap
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.compress.MediaShrinker
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastState
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.vault.VaultAlbum
import com.cleanme.core.vault.VaultItem
import com.cleanme.core.vault.VaultLibrary
import com.cleanme.core.vault.VaultLock
import dagger.hilt.android.lifecycle.HiltViewModel
import java.io.File
import javax.inject.Inject
import kotlinx.coroutines.launch

/** What part of the vault the grid shows. */
sealed interface VaultFilter {
    data object All : VaultFilter
    data object Photos : VaultFilter
    data object Videos : VaultFilter
    data object Motion : VaultFilter
    data object Favorites : VaultFilter
    data class Album(val id: String) : VaultFilter

    fun matches(item: VaultItem): Boolean = when (this) {
        All -> true
        Photos -> !item.isVideo
        Videos -> item.isVideo
        Motion -> item.isMotion
        Favorites -> item.isFavorite
        is Album -> id in item.albums
    }

    companion object {
        /** Chips worth showing for what's inside: no “Videos” in a vault of photos. */
        fun fixed(items: List<VaultItem>): List<VaultFilter> = buildList {
            add(All)
            if (items.any { it.isVideo } && items.any { !it.isVideo }) addAll(listOf(Photos, Videos))
            if (items.any { it.isMotion }) add(Motion)
            if (items.any { it.isFavorite }) add(Favorites)
        }
    }
}

@HiltViewModel
class VaultViewModel @Inject constructor(
    private val vault: VaultLibrary,
    private val media: MediaLibrary,
    private val store: KeyValueStore,
    private val strings: Strings,
) : ViewModel() {
    val lock: VaultLock get() = vault.lock
    val state = vault.flow
    val toast = DSToastState()

    var filter by mutableStateOf<VaultFilter>(VaultFilter.All)
    var selection by mutableStateOf(emptySet<String>())
    var isSelecting by mutableStateOf(false)
        private set
    var sortsByAdded by mutableStateOf(store.boolean(SORT) == true)
        private set

    fun visible(items: List<VaultItem>): List<VaultItem> =
        items.filter(filter::matches).let { shown -> if (sortsByAdded) shown.sortedByDescending { it.addedAt } else shown }

    fun date(item: VaultItem): Long = if (sortsByAdded) item.addedAt else item.sortDate
    fun load() = viewModelScope.launch { vault.load() }

    fun sort(byAdded: Boolean) {
        store.put(SORT, byAdded)
        sortsByAdded = byAdded
    }

    fun select(isOn: Boolean) {
        isSelecting = isOn
        selection = emptySet()
    }

    fun toggle(id: String) {
        selection = if (id in selection) selection - id else selection + id
    }

    fun toggleAll(visible: List<VaultItem>) {
        val ids = visible.mapTo(HashSet()) { it.id }
        selection = if (selection.containsAll(ids)) emptySet() else ids
    }

    // Actions

    fun restore(items: List<VaultItem>, onDone: () -> Unit) = viewModelScope.launch {
        val count = vault.restore(items)
        if (count == 0) return@launch show(DSGlyph.Warning, strings.get(R.string.couldnt_restore_to_your_library), Swatch.Delete)
        select(false)
        onDone()
        show(DSGlyph.ArrowUpRight, if (count == 1) strings.get(R.string.restored_to_your_library_2) else strings.get(R.string.restored_to_your_library, count), Swatch.Keep)
    }

    fun delete(items: List<VaultItem>, onDone: () -> Unit) = viewModelScope.launch {
        vault.delete(items)
        select(false)
        onDone()
        show(DSGlyph.Trash, if (items.size == 1) strings.get(R.string.deleted_forever_2) else strings.get(R.string.deleted_forever, items.size), Swatch.Delete)
    }

    fun toggleFavorite(items: List<VaultItem>) = viewModelScope.launch { vault.toggleFavorite(items) }

    fun toggleAlbum(items: List<VaultItem>, album: VaultAlbum) = viewModelScope.launch {
        val isAdded = vault.toggleAlbum(items, album.id)
        show(if (isAdded) DSGlyph.Images else DSGlyph.Minus, strings.get(if (isAdded) R.string.added_to else R.string.removed_from, album.title), Swatch.Vault)
    }

    fun createAlbum(title: String, items: List<VaultItem>) = viewModelScope.launch {
        val album = vault.createAlbum(title) ?: return@launch
        if (items.isEmpty()) filter = VaultFilter.Album(album.id) else {
            toggleAlbum(items, album)
            select(false)
        }
    }

    fun renameAlbum(id: String, title: String) = viewModelScope.launch { vault.renameAlbum(id, title) }
    fun deleteAlbum(id: String) = viewModelScope.launch {
        if (filter == VaultFilter.Album(id)) filter = VaultFilter.All
        vault.deleteAlbum(id)
    }

    fun estimate(items: List<VaultItem>, level: MediaShrinker.Level) = vault.estimate(items, level)

    fun compress(items: List<VaultItem>, level: MediaShrinker.Level, onDone: () -> Unit) = viewModelScope.launch {
        val saved = vault.compress(items, level)
        onDone()
        select(false)
        if (saved > 0) show(DSGlyph.Squeeze, strings.get(R.string.compressed, strings.format.bytes(saved)), Swatch.Grape)
        else show(DSGlyph.Check, strings.get(R.string.already_small_so_we_left_them), Swatch.Vault)
    }

    suspend fun thumbnail(id: String): Bitmap? = vault.thumbnail(id)
    suspend fun picture(item: VaultItem, side: Int): Bitmap? = vault.picture(item, side)
    suspend fun plainFiles(items: List<VaultItem>): List<File> = vault.plainFiles(items)

    // Adding from the library

    suspend fun libraryItems(): List<MediaItem> = media.snapshot().items

    fun add(items: List<MediaItem>) = viewModelScope.launch {
        when (vault.hide(items)) {
            VaultLibrary.HideOutcome.Hidden -> show(
                DSGlyph.Lock,
                if (items.size > 1) strings.plural(R.plurals.items_in_your_vault, items.size, items.size) else strings.get(if (items.first().isVideo) R.string.video_is_in_your_vault else R.string.photo_is_in_your_vault),
                Swatch.Vault,
            )
            VaultLibrary.HideOutcome.Failed -> show(DSGlyph.Warning, strings.get(R.string.couldnt_hide_it_the_photo_is), Swatch.Delete)
            VaultLibrary.HideOutcome.Declined -> Unit
        }
    }

    fun codeChanged() = show(DSGlyph.Lock, strings.get(R.string.vault_passcode_changed), Swatch.Vault)
    private fun show(glyph: DSGlyph, text: String, swatch: Swatch) = toast.show(DSToast(glyph, text, swatch))

    private companion object {
        const val SORT = "vault.sortByAdded"
    }
}
