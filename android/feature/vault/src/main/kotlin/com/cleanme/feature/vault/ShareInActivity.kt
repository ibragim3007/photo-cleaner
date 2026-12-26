package com.cleanme.feature.vault

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.core.content.FileProvider
import androidx.core.content.IntentCompat
import androidx.fragment.app.FragmentActivity
import com.cleanme.core.compress.MediaShrinker
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.DSTheme
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressRing
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.premium.message
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.SystemPromptHost
import com.cleanme.core.ui.media.rememberMediaSharer
import com.cleanme.core.vault.ui.VaultSetup
import dagger.hilt.android.AndroidEntryPoint
import kotlinx.coroutines.launch

/** “Share → CleanMe” from any gallery: hide what was shared in the vault, or make it lighter. */
@AndroidEntryPoint
class ShareInActivity : FragmentActivity() {
    private val model by viewModels<ShareInViewModel>()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        model.load(sharedUris())
        setContent {
            DSTheme {
                SystemPromptHost(model.prompts)
                Box(Modifier.dsScreen()) { ShareInScreen(model, ::finish) }
            }
        }
    }

    private fun sharedUris(): List<Uri> = when (intent.action) {
        Intent.ACTION_SEND -> listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
        Intent.ACTION_SEND_MULTIPLE -> IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
        else -> emptyList()
    }
}

@Composable
private fun ShareInScreen(model: ShareInViewModel, onDone: () -> Unit) {
    val haptics = LocalHaptics.current
    BackHandler { if (model.step == ShareStep.CompressSetup) model.step = ShareStep.Choose else onDone() }
    AnimatedContent(
        model.step, contentKey = { it::class }, label = "share", transitionSpec = { fadeIn() togetherWith fadeOut() },
        modifier = Modifier.fillMaxSize(),
    ) { step ->
        when (step) {
            ShareStep.Loading -> Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner(size = 28.dp) }
            ShareStep.Choose -> Choose(model, onDone)
            ShareStep.Setup -> VaultSetup(model.lock, setupMessage(model.files)) { isDone -> if (isDone) model.hide() else model.step = ShareStep.Choose }
            ShareStep.Hiding -> Working(stringResource(R.string.hiding_in_your_vault), stringResource(R.string.encrypting_on_this_phone), Swatch.Vault, null)
            is ShareStep.Hidden -> {
                LaunchedEffect(Unit) { haptics.play(DSHaptics.Pattern.Save) }
                val one = model.files.size == 1
                Result(
                    DSGlyph.Lock, Swatch.Vault, hiddenTitle(model.files),
                    stringResource(
                        when {
                            step.stayed -> if (one) R.string.the_original_is_still_in_your else R.string.the_originals_are_still_in_your
                            one -> R.string.removed_from_your_library_the_original
                            else -> R.string.removed_from_your_library_the_originals
                        },
                    ),
                ) { DSPrimaryButton(stringResource(R.string.done), onDone) }
            }
            ShareStep.CompressSetup -> CompressSetup(model)
            is ShareStep.Compressing -> Working(stringResource(R.string.compressing), stringResource(R.string.dont_close_this_window), Swatch.Grape, step.progress)
            is ShareStep.Compressed -> Compressed(model, step, onDone)
            is ShareStep.Failed -> Box(Modifier.fillMaxSize(), Alignment.Center) {
                DSEmptyState(DSGlyph.Warning, stringResource(R.string.something_went_wrong), stringResource(step.message), swatch = Swatch.Delete) {
                    DSSecondaryButton(stringResource(R.string.close), onDone)
                }
            }
        }
    }
}

@Composable
private fun countText(files: List<SharedFile>): String {
    val videoCount = files.count { it.isVideo }
    val photoCount = files.size - videoCount
    val photos = pluralStringResource(R.plurals.photos, photoCount, photoCount)
    val videos = pluralStringResource(R.plurals.videos, videoCount, videoCount)
    return if (videoCount == 0) photos else if (photoCount == 0) videos else stringResource(R.string.and, photos, videos)
}

@Composable
private fun setupMessage(files: List<SharedFile>): String {
    val one = files.size == 1
    return stringResource(
        when {
            files.none { it.isVideo } -> if (one) R.string.create_a_passcode_and_the_photo else R.string.create_a_passcode_and_the_photos
            files.all { it.isVideo } -> if (one) R.string.create_a_passcode_and_the_video else R.string.create_a_passcode_and_the_videos
            else -> R.string.create_a_passcode_and_the_files
        },
    )
}

@Composable
private fun hiddenTitle(files: List<SharedFile>): String {
    val one = files.size == 1
    return stringResource(
        when {
            files.none { it.isVideo } -> if (one) R.string.photo_is_in_your_vault else R.string.photos_are_in_your_vault
            files.all { it.isVideo } -> if (one) R.string.video_is_in_your_vault else R.string.videos_are_in_your_vault
            else -> R.string.files_are_in_your_vault
        },
    )
}

@Composable
private fun Page(content: @Composable ColumnScope.() -> Unit) = Column(
    Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.s, bottom = DS.Space.l),
    horizontalAlignment = Alignment.CenterHorizontally, content = content,
)

@Composable
private fun Choose(model: ShareInViewModel, onClose: () -> Unit) {
    val haptics = LocalHaptics.current
    val format = dsFormat
    val total = model.files.sumOf { it.bytes }
    Page {
        DSIconButton(DSGlyph.Cross, stringResource(R.string.close), onClose, Modifier.align(Alignment.Start), ground = DS.Palette.surfaceMuted)
        Box(Modifier.height(190.dp).padding(top = DS.Space.s), Alignment.Center) {
            model.files.take(3).forEachIndexed { index, file ->
                val side = if (index % 2 == 0) 1 else -1
                Box(
                    Modifier.zIndex(-index.toFloat()).offset((index * 22 * side).dp, (index * 4).dp).graphicsLayer { rotationZ = index * 8f * side }
                        .background(DS.Palette.background, DS.Shape.xl).padding(3.dp).size(110.dp, 140.dp).clip(DS.Shape.l).background(DS.Palette.surfaceMuted),
                ) { file.thumbnail?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
            }
        }
        DSText(countText(model.files), DS.Type.title, align = TextAlign.Center)
        DSText(format.bytes(total), DS.Type.callout, Modifier.padding(top = DS.Space.xxs, bottom = DS.Space.xl), DS.Palette.textSecondary)
        Choice(DSGlyph.Lock, Swatch.Vault, stringResource(R.string.hide_in_vault), stringResource(R.string.encrypted_behind_your_passcode_and_removed)) {
            haptics.play(DSHaptics.Pattern.Tap)
            model.hide()
        }
        val saved = total - model.estimate(MediaShrinker.Level.Gentle)
        Choice(
            DSGlyph.Squeeze, Swatch.Grape, stringResource(R.string.compress_2),
            if (saved > 0) stringResource(R.string.frees_up_looks_just_the_same, format.bytes(saved)) else stringResource(R.string.smaller_files_with_almost_no_loss),
            Modifier.padding(top = DS.Space.s),
        ) {
            haptics.play(DSHaptics.Pattern.Tap)
            model.step = ShareStep.CompressSetup
        }
    }
}

@Composable
private fun Choice(glyph: DSGlyph, swatch: Swatch, title: String, detail: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Row(
        modifier.dsPressable(onClick = onClick).fillMaxWidth().dsSurface(DS.Radius.xl).padding(DS.Space.m), Arrangement.spacedBy(DS.Space.m), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(56.dp).dsTile(swatch, DS.Radius.l), Alignment.Center) { DSIcon(glyph, size = 28.dp, weight = 0.12f, color = swatch.onFill) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            DSText(title, DS.Type.cardTitle)
            DSText(detail, DS.Type.callout, color = DS.Palette.textSecondary)
        }
        DSIcon(DSGlyph.ChevronRight, size = 15.dp, weight = 0.15f, color = DS.Palette.textTertiary)
    }
}

@Composable
private fun CompressSetup(model: ShareInViewModel) {
    val haptics = LocalHaptics.current
    Page {
        DSIconButton(DSGlyph.ChevronLeft, stringResource(R.string.back), { model.step = ShareStep.Choose }, Modifier.align(Alignment.Start), ground = DS.Palette.surfaceMuted)
        Emblem(DSGlyph.Squeeze, Swatch.Grape, 88)
        DSText(stringResource(R.string.compress_3, countText(model.files)), DS.Type.title, Modifier.padding(vertical = DS.Space.l), align = TextAlign.Center)
        LevelPicker(model.level, model.files.sumOf { it.bytes } to model.estimate(model.level)) { model.level = it }
        Spacer(Modifier.weight(1f))
        DSPrimaryButton(stringResource(R.string.compress_2), { haptics.play(DSHaptics.Pattern.Deal); model.compress() }, icon = DSGlyph.Squeeze)
    }
}

@Composable
private fun Emblem(glyph: DSGlyph, swatch: Swatch, size: Int) =
    Box(Modifier.size(size.dp).dsTile(swatch, DS.Radius.xl), Alignment.Center) { DSIcon(glyph, size = (size / 2).dp, weight = 0.11f, color = swatch.onFill) }

@Composable
private fun Working(title: String, detail: String, swatch: Swatch, progress: Float?) {
    Column(Modifier.fillMaxSize(), Arrangement.spacedBy(DS.Space.l, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        DSProgressRing(progress ?: 0.92f, Modifier.size(150.dp), swatch, 12.dp) {
            if (progress == null) DSIcon(DSGlyph.Lock, size = 40.dp, weight = 0.12f, color = swatch.ink)
            else DSText("${(progress * 100).toInt()}%", DS.Type.rounded(28, FontWeight.ExtraBold, digits = true))
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
            DSText(title, DS.Type.title)
            DSText(detail, DS.Type.callout, color = DS.Palette.textSecondary)
        }
    }
}

@Composable
private fun Result(glyph: DSGlyph, swatch: Swatch, title: String, detail: String, actions: @Composable ColumnScope.() -> Unit) = Page {
    Spacer(Modifier.weight(1f))
    Box(Modifier.dsAppear(0)) {
        Emblem(glyph, swatch, 96)
        Box(
            Modifier.align(Alignment.BottomEnd).offset(8.dp, 8.dp).background(DS.Palette.background, CircleShape).padding(3.dp).size(28.dp).background(Swatch.Keep.fill, CircleShape),
            Alignment.Center,
        ) { DSIcon(DSGlyph.Check, size = 15.dp, weight = 0.17f, color = Swatch.Keep.onFill) }
    }
    DSFittingText(title, DS.Type.display, Modifier.padding(top = DS.Space.xl), align = TextAlign.Center, maxLines = 2)
    DSText(detail, DS.Type.callout, Modifier.padding(top = DS.Space.xs), DS.Palette.textSecondary, TextAlign.Center)
    Spacer(Modifier.weight(1f))
    Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s), content = actions)
}

@Composable
private fun Compressed(model: ShareInViewModel, step: ShareStep.Compressed, onDone: () -> Unit) {
    val context = LocalContext.current
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val sharer = rememberMediaSharer()
    val format = dsFormat
    LaunchedEffect(step.isSaved) { haptics.play(if (step.after > 0) DSHaptics.Pattern.Save else DSHaptics.Pattern.Tap) }
    if (step.after == 0L) {
        Result(DSGlyph.Sparkle, Swatch.Grape, stringResource(R.string.already_light), stringResource(R.string.they_cant_get_smaller_without_losing)) {
            DSPrimaryButton(stringResource(R.string.done), onDone)
        }
        return
    }
    val count = model.resultFiles.size
    val one = count == 1
    val sizes = "${format.bytes(step.before)} → ${format.bytes(step.after)}"
    Result(
        DSGlyph.Squeeze, Swatch.Grape, "−${format.bytes(step.before - step.after)}",
        when {
            step.isSaved -> stringResource(
                if (model.canReplace) { if (one) R.string.the_compressed_version_replaced_the_original else R.string.the_compressed_versions_replaced_the_originals }
                else if (one) R.string.the_compressed_copy_was_saved_to else R.string.the_compressed_copies_were_saved_to,
            )
            count < model.files.size -> stringResource(R.string.the_rest_are_already_light, format.bytes(step.before), format.bytes(step.after))
            else -> sizes
        },
    ) {
        if (step.isSaved) {
            DSPrimaryButton(stringResource(R.string.done), onDone)
        } else {
            DSPrimaryButton(stringResource(if (model.canReplace) R.string.replace_in_library else R.string.save_to_library), { haptics.play(DSHaptics.Pattern.Tap); model.save() })
            DSSecondaryButton(stringResource(if (one) R.string.send_compressed_file else R.string.send_compressed_files), {
                scope.launch {
                    val files = model.resultFiles
                    sharer.share(
                        files.map { FileProvider.getUriForFile(context, "${context.packageName}.files", it) },
                        files.map { if (it.extension == "mp4") "video/mp4" else "image/jpeg" },
                    )
                }
            }, icon = DSGlyph.Share)
        }
    }
}
