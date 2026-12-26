package com.cleanme.feature.vault

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSMenuItem
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.ActionCapsule
import com.cleanme.core.ui.media.CapsuleAction
import com.cleanme.core.ui.media.ZoomBox
import com.cleanme.core.ui.video.VideoSurface
import com.cleanme.core.ui.video.rememberVideoPlayer
import com.cleanme.core.vault.VaultItem
import java.io.File

internal class VaultViewerActions(
    val onRestore: (VaultItem) -> Unit,
    val onShare: (VaultItem) -> Unit,
    val onFavorite: (VaultItem) -> Unit,
    val onAlbum: (VaultItem) -> Unit,
    val onCompress: (VaultItem) -> Unit,
    val onDelete: (VaultItem) -> Unit,
)

/** Full-screen pager over the vault: pinch to zoom, videos play, a tap hides the controls. */
@Composable
internal fun VaultViewer(model: VaultViewModel, items: List<VaultItem>, startId: String, onClose: () -> Unit, actions: VaultViewerActions) {
    if (items.isEmpty()) {
        LaunchedEffect(Unit) { onClose() }
        return
    }
    val pager = rememberPagerState(items.indexOfFirst { it.id == startId }.coerceAtLeast(0)) { items.size }
    var showsChrome by remember { mutableStateOf(true) }
    var showsMore by remember { mutableStateOf(false) }
    val current = items.getOrNull(pager.currentPage) ?: items.last()
    val format = dsFormat
    BackHandler(onBack = onClose)
    Box(Modifier.fillMaxSize().background(if (showsChrome) DS.Palette.background else Color.Black)) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { items.getOrNull(it)?.id ?: it }) { page ->
            val item = items.getOrNull(page) ?: return@HorizontalPager
            if (item.isVideo) VaultVideo(model, item, page == pager.settledPage) else VaultPhoto(model, item) { showsChrome = !showsChrome }
        }
        AnimatedVisibility(showsChrome, enter = fadeIn(), exit = fadeOut()) {
            DSTopBar("", onClose, titleContent = {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    DSText(item(current, format), DS.Type.rounded(16, FontWeight.SemiBold), maxLines = 1)
                    DSText(
                        listOfNotNull(
                            if (current.isVideo) stringResource(R.string.video_3, DSFormat.duration(current.durationMs)) else if (current.isMotion) stringResource(R.string.motion_photo) else null,
                            format.bytes(current.bytes), if (items.size > 1) stringResource(R.string.of_2, pager.currentPage + 1, items.size) else null,
                        ).joinToString(" · "),
                        DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1,
                    )
                }
            })
        }
        AnimatedVisibility(showsChrome, Modifier.align(Alignment.BottomCenter), fadeIn(), fadeOut()) {
            ActionCapsule(
                listOf(
                    CapsuleAction(DSGlyph.Share, stringResource(R.string.share_2)) { actions.onShare(current) },
                    CapsuleAction(DSGlyph.HeartFill, stringResource(if (current.isFavorite) R.string.favorited else R.string.favorite_2), current.isFavorite) { actions.onFavorite(current) },
                    CapsuleAction(DSGlyph.Restore, stringResource(R.string.restore)) { actions.onRestore(current) },
                    CapsuleAction(DSGlyph.More, stringResource(R.string.more_2)) { showsMore = true },
                    CapsuleAction(DSGlyph.Trash, stringResource(R.string.delete_2), isDestructive = true) { actions.onDelete(current) },
                ),
            )
        }
    }
    if (showsMore) {
        ActionsSheet(
            { showsMore = false },
            listOf(
                DSMenuItem(stringResource(R.string.add_to_album_2), DSGlyph.Images) { showsMore = false; actions.onAlbum(current) },
                DSMenuItem(stringResource(R.string.compress_2), DSGlyph.Squeeze) { showsMore = false; actions.onCompress(current) },
            ),
        )
    }
}

@Composable
private fun item(item: VaultItem, format: DSFormat): String = item.takenAt?.let(format::shortDate) ?: stringResource(R.string.no_date)

/** Decrypts only once it's on (or next to) the screen; the thumbnail stands in meanwhile. */
@Composable
private fun VaultPhoto(model: VaultViewModel, item: VaultItem, onTap: () -> Unit) {
    val window = LocalWindowInfo.current.containerSize
    // Twice the screen: room to zoom without decoding all 48 MP.
    val image by produceState<ImageBitmap?>(null, item.id, item.bytes) { value = model.picture(item, maxOf(window.width, window.height) * 2)?.asImageBitmap() }
    ZoomBox(onTap) {
        val shown = image
        if (shown != null) Image(shown, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
        else VaultThumbnail(model, item.id, item.bytes, Modifier.fillMaxSize(), ContentScale.Fit)
    }
}

@Composable
private fun VaultVideo(model: VaultViewModel, item: VaultItem, isActive: Boolean) {
    val file by produceState<File?>(null, item.id, item.bytes) { value = model.plainFiles(listOf(item)).firstOrNull() }
    // The decrypted copy lives only while its page does.
    DisposableEffect(file) { onDispose { file?.parentFile?.deleteRecursively() } }
    val shown = file
    if (shown == null) {
        Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner(size = 28.dp, color = Swatch.Vault.ink) }
    } else {
        val player = rememberVideoPlayer(Uri.fromFile(shown), isActive = isActive, isMuted = false, loops = false)
        VideoSurface(player, Modifier.fillMaxSize(), showsControls = true)
    }
}
