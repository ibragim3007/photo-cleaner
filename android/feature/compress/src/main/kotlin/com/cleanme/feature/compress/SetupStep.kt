package com.cleanme.feature.compress

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSBottomBar
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressBar
import com.cleanme.core.designsystem.component.DSSegmentedPicker
import com.cleanme.core.designsystem.component.DSSlider
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToggle
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.LocalIsPremium
import com.cleanme.core.ui.compare.CompareDivider
import com.cleanme.core.ui.compare.CompareTag
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.mode.title
import com.cleanme.core.ui.premium.CompressCreditsBar
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** How to compress, with the size card updating live as the settings change. */
@Composable
internal fun SetupStep(model: CompressViewModel, state: CompressUiState, onBack: () -> Unit) {
    val haptics = LocalHaptics.current
    val navigator = LocalAppNavigator.current
    val settings = state.settings
    val removesMotion = !state.isVideo && settings.preset == PhotoPreset.RemoveMotion
    val count = state.runCount
    val balance by model.credits.balance.collectAsStateWithLifecycle()
    val isLocked = !LocalIsPremium.current && count > balance
    if (!state.isVideo) {
        LaunchedEffect(state.sampleItem?.id, settings.photo) {
            // Slider drags settle first; a new value cancels the previous render.
            delay(220)
            model.renderSample()
        }
    }
    Column(Modifier.fillMaxSize()) {
        DSTopBar(stringResource(if (state.isMotion) state.mode.title else R.string.settings), onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xl),
            Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally,
        ) {
            if (state.isVideo) VideoFan(state.selected.map { it.media }) else SamplePreview(state, model::showSample)
            SizeComparisonCard(state.before, state.after, isCounting = !state.isEstimateReady)
            if (state.isVideo) VideoSettings(state, model::change) else PhotoSettings(state, model::change)
            Row(Modifier.fillMaxWidth().padding(horizontal = DS.Space.xs), Arrangement.spacedBy(DS.Space.s)) {
                DSIcon(DSGlyph.Shield, size = 20.dp, color = Swatch.Keep.ink)
                DSText(
                    stringResource(
                        when {
                            state.isVideo -> R.string.compressed_copies_appear_in_your_library
                            removesMotion -> R.string.photos_without_live_will_replace_the
                            else -> R.string.compressed_photos_will_replace_the_originals
                        },
                    ),
                    DS.Type.caption, color = DS.Palette.textSecondary,
                )
            }
        }
        DSBottomBar(spacing = DS.Space.s) {
            // The files the run would replace, and what it would free.
            val subject = PaywallSubject.of(state.selected.map { it.media }, (state.before - state.after).coerceAtLeast(0), removesMotion)
            CompressCreditsBar(model.credits, count, Swatch.Ocean, subject)
            DSPrimaryButton(
                runTitle(state, count, removesMotion),
                {
                    if (isLocked) {
                        haptics.play(DSHaptics.Pattern.Tap)
                        navigator.openPaywall(PaywallSource.Compress, subject)
                    } else {
                        haptics.play(DSHaptics.Pattern.Deal)
                        model.start()
                    }
                },
                icon = if (isLocked) DSGlyph.Lock else if (state.isVideo) DSGlyph.Squeeze else settings.preset.glyph, enabled = count > 0,
            )
        }
    }
}

private val PhotoPreset.title: Int
    get() = when (this) {
        PhotoPreset.Gentle -> R.string.gentle
        PhotoPreset.Compact -> R.string.compact
        PhotoPreset.RemoveMotion -> R.string.no_live
    }

private val PhotoPreset.glyph: DSGlyph
    get() = when (this) {
        PhotoPreset.Gentle -> DSGlyph.Shield
        PhotoPreset.Compact -> DSGlyph.Squeeze
        PhotoPreset.RemoveMotion -> DSGlyph.Live
    }

@Composable
private fun PhotoSettings(state: CompressUiState, onChange: (CompressSettings.() -> CompressSettings) -> Unit) {
    val settings = state.settings
    val sample = state.selected.firstOrNull()?.photo
    val from = sample?.let { dsFormat.megapixels(it.megapixels) }
    val to = sample?.let { dsFormat.megapixels(settings.photo.outputMegapixels(it)) }
    Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
        if (state.presets.size > 1) {
            PresetPicker(settings.preset, state.presets, { it.title }, { it.glyph }) { preset -> onChange { copy(preset = preset) } }
        }
        SettingsCard(settings.preset) { preset ->
            when (preset) {
                PhotoPreset.Gentle -> {
                    FeatureRow(DSGlyph.Frame, stringResource(R.string.original_resolution), stringResource(R.string.every_pixel_stays_put), from)
                    FeatureRow(DSGlyph.Chip, stringResource(R.string.heic_format), stringResource(R.string.modern_compression_same_shot_less_space))
                    FeatureRow(DSGlyph.Shield, stringResource(R.string.no_compromises), stringResource(R.string.metadata_hdr_and_depth_are_kept))
                    if (state.skipCount > 0 && state.isEstimateReady) {
                        SkipBanner(
                            if (state.skipCount == state.selection.size) stringResource(R.string.these_photos_are_already_efficiently_compressed)
                            else stringResource(R.string.about_of_photos_are_already_efficiently, state.skipCount, state.selection.size),
                        )
                    }
                }
                PhotoPreset.Compact -> {
                    StrengthSlider(settings.strength, { "${(it * 100).roundToInt()}%" }) { strength -> onChange { copy(strength = strength) } }
                    val zone = Zone.of(settings.strength)
                    FeatureRow(zone.glyph, stringResource(zone.title), stringResource(zone.photoDetail))
                    if (from != null && to != null) {
                        FeatureRow(
                            DSGlyph.Frame, stringResource(R.string.resolution), stringResource(if (from == to) R.string.stays_the_same else R.string.plenty_for_a_phone_screen),
                            if (from == to) from else "$from → $to",
                        )
                    }
                }
                PhotoPreset.RemoveMotion -> {
                    val plain = state.selection.size - state.selectedMotion
                    FeatureRow(
                        DSGlyph.Live, stringResource(R.string.motion_only), stringResource(R.string.well_remove_the_video_from_the), "${state.selectedMotion}",
                    )
                    FeatureRow(
                        DSGlyph.Shield, stringResource(R.string.photo_stays_the_same), stringResource(R.string.same_file_quality_resolution_format_and),
                    )
                    if (plain > 0) SkipBanner(stringResource(R.string.regular_photos_without_live_in_the, plain))
                }
            }
        }
        if (state.selectedMotion > 0 && settings.preset != PhotoPreset.RemoveMotion) {
            Row(Modifier.fillMaxWidth().dsSurface().padding(DS.Space.l), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
                val title = stringResource(R.string.keep_motion_photo)
                DSGlyphBadge(DSGlyph.Live, size = 40.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    DSText(title, DS.Type.callout, weight = FontWeight.SemiBold)
                    DSText(
                        stringResource(if (settings.keepsMotion) R.string.the_motion_stays_and_only_the else R.string.youll_keep_a_regular_photo_and),
                        DS.Type.caption, color = DS.Palette.textSecondary,
                    )
                }
                DSToggle(settings.keepsMotion, { isOn -> onChange { copy(keepsMotion = isOn) } }, label = title)
            }
        }
    }
}

@Composable
private fun VideoSettings(state: CompressUiState, onChange: (CompressSettings.() -> CompressSettings) -> Unit) {
    val settings = state.settings
    Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
        PresetPicker(
            settings.isLossless, listOf(true, false), { if (it) R.string.lossless else R.string.compact }, { if (it) DSGlyph.Shield else DSGlyph.Squeeze },
        ) { isLossless -> onChange { copy(isLossless = isLossless) } }
        SettingsCard(settings.isLossless) { isLossless ->
            if (isLossless) {
                FeatureRow(DSGlyph.Frame, stringResource(R.string.original_resolution), stringResource(R.string.same_frame_size_and_frame_rate))
                FeatureRow(DSGlyph.Chip, stringResource(R.string.hevc_codec), stringResource(R.string.modern_compression_same_picture_less_space))
                FeatureRow(DSGlyph.Shield, stringResource(R.string.no_compromises), stringResource(R.string.already_compressed_videos_are_skipped_so))
                if (state.skipCount > 0 && state.isEstimateReady) {
                    SkipBanner(
                        if (state.skipCount == state.selection.size) stringResource(R.string.these_videos_are_already_compressed_efficiently)
                        else stringResource(R.string.of_videos_are_already_compressed_efficiently, state.skipCount, state.selection.size),
                    )
                }
            } else {
                val names = Zone.entries.associateWith { stringResource(it.title) }
                StrengthSlider(settings.reduction, { names.getValue(Zone.of(it)) }, showsValue = false) { share -> onChange { copy(reduction = share) } }
                val zone = Zone.of(settings.reduction)
                FeatureRow(zone.glyph, stringResource(zone.title), stringResource(zone.videoDetail))
                val video = state.selected.firstOrNull()?.media
                val plan = video?.let(state::plan)
                if (video != null && plan != null) {
                    val from = DSFormat.resolution(state.probes[video.id]?.shortSide ?: minOf(video.width, video.height))
                    val to = DSFormat.resolution(plan.shortSide)
                    FeatureRow(
                        DSGlyph.Frame, stringResource(R.string.resolution), stringResource(if (from == to) R.string.stays_the_original else R.string.so_the_picture_doesnt_break_up),
                        if (from == to) from else "$from → $to",
                    )
                }
            }
        }
    }
}

/** What the chosen strength means in plain words. */
private enum class Zone(val title: Int, val photoDetail: Int, val videoDetail: Int, val glyph: DSGlyph) {
    Subtle(R.string.barely_noticeable, R.string.youll_only_see_a_difference_when, R.string.youll_only_see_a_difference_side, DSGlyph.Shield),
    Balanced(R.string.balanced, R.string.great_quality_for_viewing_and_printing, R.string.great_quality_for_watching_on_a, DSGlyph.Sparkle),
    Compact(R.string.much_lighter, R.string.fine_details_get_softer_but_photos, R.string.softer_details_but_much_lighter_videos, DSGlyph.Squeeze),
    Maximum(R.string.maximum, R.string.for_archiving_and_sending_in_messaging, R.string.for_archiving_and_sending_in_messaging, DSGlyph.Feather),
    ;

    companion object {
        fun of(share: Float) = when {
            share < 0.34f -> Subtle
            share < 0.6f -> Balanced
            share < 0.8f -> Compact
            else -> Maximum
        }
    }
}

@Composable
private fun <T> PresetPicker(selection: T, options: List<T>, title: (T) -> Int, glyph: (T) -> DSGlyph, onSelect: (T) -> Unit) {
    DSSegmentedPicker(selection, options, onSelect) { option, _, ink ->
        Row(Modifier.padding(horizontal = DS.Space.xxs), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            DSIcon(glyph(option), size = 18.dp, color = ink)
            DSFittingText(stringResource(title(option)), DS.Type.rounded(15), color = ink, minScale = 0.7f)
        }
    }
}

@Composable
private fun <T> SettingsCard(key: T, content: @Composable ColumnScope.(T) -> Unit) {
    AnimatedContent(key, Modifier.fillMaxWidth().dsSurface(), label = "settings", transitionSpec = { fadeIn() togetherWith fadeOut() }) { shown ->
        Column(Modifier.fillMaxWidth().padding(DS.Space.l), Arrangement.spacedBy(DS.Space.m)) { content(shown) }
    }
}

@Composable
private fun StrengthSlider(value: Float, valueText: (Float) -> String, showsValue: Boolean = true, onChange: (Float) -> Unit) {
    val title = stringResource(R.string.compression_level_2)
    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
        DSText(title, DS.Type.headline)
        if (showsValue) DSText(valueText(value), DS.Type.title.copy(fontFeatureSettings = "tnum"), color = DS.Palette.accentInk)
    }
    Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
        DSSlider(value, onChange, range = CompressSettings.STRENGTH, step = 0.05f, marks = listOf(0.1f, 0.3f, 0.5f, 0.7f, 0.9f), label = title, valueText = valueText)
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            DSText(stringResource(R.string.quality), DS.Type.caption, color = DS.Palette.textTertiary)
            DSText(stringResource(R.string.size), DS.Type.caption, color = DS.Palette.textTertiary)
        }
    }
    Box(Modifier.fillMaxWidth().height(1.dp).background(DS.Palette.hairline))
}

@Composable
private fun FeatureRow(glyph: DSGlyph, title: String, detail: String, trailing: String? = null) {
    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
        DSGlyphBadge(glyph, size = 40.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSText(title, DS.Type.callout, weight = FontWeight.SemiBold)
            DSText(detail, DS.Type.caption, color = DS.Palette.textSecondary)
        }
        if (trailing != null) DSText(trailing, DS.Type.callout.copy(fontFeatureSettings = "tnum"), maxLines = 1, weight = FontWeight.SemiBold)
    }
}

@Composable
private fun SkipBanner(text: String) {
    Row(Modifier.fillMaxWidth().background(Swatch.Gold.soft, DS.Shape.m).padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s)) {
        DSIcon(DSGlyph.Sparkle, size = 18.dp, color = Swatch.Gold.ink)
        DSText(text, DS.Type.caption)
    }
}

/** “Now / After” bars with the expected saving as the headline. */
@Composable
private fun SizeComparisonCard(before: Long, after: Long, isCounting: Boolean) {
    val format = dsFormat
    val saved = (before - after).coerceAtLeast(0)
    val share = if (before > 0) saved.toDouble() / before else 0.0
    Column(Modifier.fillMaxWidth().dsSurface().padding(DS.Space.l), Arrangement.spacedBy(DS.Space.m)) {
        Row {
            Column(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.xxs)) {
                DSText(stringResource(R.string.will_free_up), DS.Type.overline, color = DS.Palette.textSecondary)
                if (isCounting) Placeholder(148.dp, 41.dp) else {
                    DSFittingText(
                        (if (saved > 0) "≈ " else "") + format.bytes(saved), DS.Type.display.copy(fontFeatureSettings = "tnum"),
                        color = if (saved > 0) Swatch.Ocean.ink else DS.Palette.textTertiary,
                    )
                }
            }
            if (share >= 0.01 && !isCounting) {
                DSText(
                    DSFormat.reduction(share), DS.Type.headline.copy(fontFeatureSettings = "tnum"),
                    Modifier.background(Swatch.Keep.soft, CircleShape).padding(horizontal = DS.Space.s, vertical = 6.dp), Swatch.Keep.ink, maxLines = 1,
                )
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
            for (isAfter in listOf(false, true)) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                        DSText(stringResource(if (isAfter) R.string.after else R.string.now_2), DS.Type.caption, color = DS.Palette.textSecondary)
                        if (isAfter && isCounting) Placeholder(56.dp, 17.dp)
                        else DSText(format.bytes(if (isAfter) after else before), DS.Type.caption.copy(fontFeatureSettings = "tnum"), weight = FontWeight.SemiBold)
                    }
                    DSProgressBar(
                        if (!isAfter) 1f else if (isCounting || before == 0L) 0f else (1 - share).toFloat(), Modifier.fillMaxWidth(), 10.dp,
                        if (isAfter) DS.Palette.accent else DS.Palette.textTertiary,
                    )
                }
            }
        }
    }
}

@Composable
private fun Placeholder(width: Dp, height: Dp) = Box(Modifier.padding(vertical = 2.dp).size(width, height - 4.dp).background(DS.Palette.surfaceMuted, DS.Shape.s))

/** Up to three selected videos as a loose fan of framed cards, with a count badge. */
@Composable
private fun VideoFan(videos: List<MediaItem>) {
    Box(Modifier.fillMaxWidth().height(136.dp), Alignment.Center) {
        videos.take(3).forEachIndexed { index, video ->
            val side = listOf(0, -1, 1)[index]
            Box(
                Modifier.zIndex(-index.toFloat()).offset((side * 36).dp, if (index == 0) 0.dp else 6.dp).graphicsLayer {
                    rotationZ = side * 9f
                    scaleX = if (index == 0) 1f else 0.92f
                    scaleY = scaleX
                }.background(DS.Palette.background, DS.Shape.of(17.dp)).padding(3.dp).size(84.dp, 112.dp).clip(DS.Shape.m).background(DS.Palette.surfaceMuted),
            ) {
                MediaImage(video, 140.dp, Modifier.fillMaxSize())
                DSText(
                    DSFormat.duration(video.durationMs), DS.Type.rounded(11, digits = true),
                    Modifier.align(Alignment.BottomStart).padding(6.dp).background(DS.Palette.scrim, CircleShape).padding(horizontal = 6.dp, vertical = 2.dp), Color.White, maxLines = 1,
                )
            }
        }
        DSText(
            "${videos.size}", DS.Type.headline.copy(fontFeatureSettings = "tnum"),
            Modifier.zIndex(1f).offset(46.dp, 48.dp).background(DS.Palette.background, CircleShape).padding(3.dp).background(DS.Palette.accent, CircleShape)
                .defaultMinSize(32.dp, 32.dp).padding(horizontal = 11.dp, vertical = 5.dp),
            Color.White, maxLines = 1,
        )
    }
}

@Composable
private fun SamplePreview(state: CompressUiState, onStep: (Int) -> Unit) {
    val item = state.sampleItem ?: return
    val haptics = LocalHaptics.current
    Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
        key(item.id) { PhotoCompareCard(state.sample, item.media.bytes) }
        Row(Modifier.padding(horizontal = DS.Space.xxs), Arrangement.spacedBy(DS.Space.xxs), Alignment.CenterVertically) {
            DSIconText(DSGlyph.Hand, stringResource(R.string.double_tap_to_zoom), DS.Type.caption, Modifier.weight(1f), DS.Palette.textTertiary)
            if (state.selection.size > 1) {
                val step = { by: Int -> haptics.play(DSHaptics.Pattern.Select); onStep(by) }
                DSIconButton(DSGlyph.ChevronLeft, stringResource(R.string.previous_photo), { step(-1) }, size = 34.dp, ground = DS.Palette.surfaceMuted, ink = DS.Palette.accentInk)
                DSText(
                    stringResource(R.string.of_2, state.sample.index + 1, state.selection.size), DS.Type.caption.copy(fontFeatureSettings = "tnum"), Modifier.widthIn(min = 52.dp),
                    DS.Palette.textSecondary, TextAlign.Center,
                )
                DSIconButton(DSGlyph.ChevronRight, stringResource(R.string.next_photo), { step(1) }, size = 34.dp, ground = DS.Palette.surfaceMuted, ink = DS.Palette.accentInk)
            }
        }
    }
}

/**
 * Before and after of one real photo: drag the divider to compare, double-tap to zoom in. Both halves
 * are the same picture, the right one truly re-encoded, and the size over it is the real result.
 */
@Composable
private fun PhotoCompareCard(sample: Sample, bytes: Long) {
    val haptics = LocalHaptics.current
    val format = dsFormat
    val scope = rememberCoroutineScope()
    var split by remember { mutableFloatStateOf(0.5f) }
    var origin by remember { mutableStateOf(TransformOrigin.Center) }
    val zoom = remember { Animatable(1f) }
    val description = stringResource(R.string.before_and_after_comparison)
    val before = remember(sample.original) { sample.original?.asImageBitmap() }
    val after = remember(sample.compressed) { sample.compressed?.asImageBitmap() }
    Box(
        Modifier.fillMaxWidth().aspectRatio(4 / 2.6f).clip(DS.Shape.xl).background(DS.Palette.surfaceMuted).border(1.dp, DS.Palette.hairline, DS.Shape.xl)
            .semantics { contentDescription = description }
            .pointerInput(Unit) {
                detectTapGestures(onDoubleTap = { at ->
                    haptics.play(DSHaptics.Pattern.Select)
                    if (zoom.value == 1f) origin = TransformOrigin(at.x / size.width, at.y / size.height)
                    scope.launch { zoom.animateTo(if (zoom.targetValue > 1f) 1f else 2.6f, DS.Motion.springOf(0.45f, 0.82f)) }
                })
            }
            .pointerInput(Unit) {
                detectHorizontalDragGestures(onDragStart = { haptics.play(DSHaptics.Pattern.Tap) }) { change, _ ->
                    change.consume()
                    split = (change.position.x / size.width).coerceIn(0.04f, 0.96f)
                }
            },
        Alignment.Center,
    ) {
        val zoomed = Modifier.fillMaxSize().graphicsLayer { scaleX = zoom.value; scaleY = zoom.value; transformOrigin = origin }
        (after ?: before)?.let { Image(it, null, zoomed, contentScale = ContentScale.Crop, alpha = if (sample.isRendering && after != null) 0.8f else 1f) }
        Box(Modifier.fillMaxSize().drawWithContent { clipRect(right = size.width * split) { this@drawWithContent.drawContent() } }) {
            before?.let { Image(it, null, zoomed, contentScale = ContentScale.Crop) }
        }
        if (before == null) DSSpinner(size = 26.dp) else {
            CompareDivider(split)
            val size = sample.bytes
            CompareTag(stringResource(R.string.before), format.bytes(bytes), isAccent = false, Modifier.align(Alignment.TopStart).alpha(if (split > 0.18f) 1f else 0f))
            CompareTag(
                stringResource(R.string.after),
                if (size == null || sample.isRendering) null else if (com.cleanme.core.compress.PhotoSettings.isWorthReplacing(bytes, size)) format.bytes(size) else stringResource(R.string.not_smaller),
                isAccent = true, Modifier.align(Alignment.TopEnd).alpha(if (split < 0.82f) 1f else 0f),
            )
        }
    }
}
