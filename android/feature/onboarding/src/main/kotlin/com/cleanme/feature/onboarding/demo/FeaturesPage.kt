package com.cleanme.feature.onboarding.demo

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R
import com.cleanme.feature.onboarding.PageFooter
import com.cleanme.feature.onboarding.ProgressSegment
import com.cleanme.feature.onboarding.onboardingTopBar
import kotlinx.coroutines.delay

/** One feature to try: what to do, and what it shows once done. */
private class Story(val mode: AppMode, val title: Int, val task: Int, val done: Int)

private val stories = listOf(
    Story(AppMode.SwipePhotos, R.string.swipe_photos, R.string.try_it_swipe_left_to_delete, R.string.your_own_photos_sort_the_same),
    Story(AppMode.SimilarPhotos, R.string.similar_2, R.string.the_best_shot_is_already_picked, R.string.one_shot_is_left_instead_of),
    Story(AppMode.CompressVideos, R.string.video_compression_2, R.string.tap_compress, R.string.drag_the_divider_same_quality),
)

/**
 * The tools as playable demos on sample pictures, one per segment. A finished one shows its result
 * for a moment and hands over to the next by itself; only the last ends with “Continue”. Nothing here
 * touches the library, and a tag above every title says so.
 */
@Composable
internal fun FeaturesPage(onDemoDone: (AppMode) -> Unit, onContinue: () -> Unit) {
    var index by rememberSaveable { mutableIntStateOf(0) }
    var progress by rememberSaveable(index) { mutableFloatStateOf(0f) }
    val isDone = progress >= 1
    val isLast = index == stories.lastIndex
    LaunchedEffect(index, isDone) {
        if (!isDone) return@LaunchedEffect
        onDemoDone(stories[index].mode)
        if (isLast) return@LaunchedEffect
        delay(2000)
        index++
    }
    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            val description = stringResource(R.string.feature_of, index + 1, stories.size)
            Row(Modifier.onboardingTopBar().fillMaxWidth().clearAndSetSemantics { contentDescription = description }, Arrangement.spacedBy(6.dp)) {
                repeat(stories.size) { segment ->
                    val fill by animateFloatAsState(if (segment < index) 1f else if (segment > index) 0f else progress, DS.Motion.springOf(0.5f, 0.85f), label = "segment")
                    ProgressSegment({ fill }, Modifier.weight(1f))
                }
            }
            Column(Modifier.fillMaxWidth().padding(horizontal = DS.Space.l).padding(top = DS.Space.l), Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally) {
                DSIconText(
                    DSGlyph.Hand, stringResource(R.string.demo_this_isnt_your_gallery), DS.Type.caption,
                    Modifier.background(Swatch.Ocean.soft, CircleShape).padding(horizontal = DS.Space.s, vertical = 6.dp), Swatch.Ocean.ink, iconSize = 14.dp, gap = 6.dp, maxLines = 1,
                )
                Captions(index, isDone)
            }
            AnimatedContent(
                index, Modifier.weight(1f).fillMaxWidth().padding(horizontal = DS.Space.screen).padding(top = DS.Space.l).navigationBarsPadding().padding(bottom = DS.Space.xs), label = "demo",
                transitionSpec = { fadeIn(tween(350)) + scaleIn(tween(350), 0.96f) togetherWith fadeOut(tween(250)) },
            ) { shown ->
                val report = { value: Float -> if (shown == index) progress = value }
                when (shown) {
                    0 -> SwipeDemo(report)
                    1 -> SimilarDemo(report)
                    else -> VideoDemo(report)
                }
            }
        }
        AnimatedVisibility(isLast && isDone, Modifier.align(Alignment.BottomCenter), fadeIn() + slideInVertically { it / 5 }, fadeOut()) {
            PageFooter(stringResource(R.string.text_continue), onContinue)
        }
    }
}

/** Every title and line is laid out at once: the hidden ones keep the height steady. */
@Composable
private fun Captions(index: Int, isDone: Boolean) {
    Box(contentAlignment = Alignment.TopCenter) {
        stories.forEachIndexed { offset, story ->
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                Caption(stringResource(story.title), DS.Type.display, offset == index, DS.Palette.textPrimary)
                Box(contentAlignment = Alignment.TopCenter) {
                    Caption(stringResource(story.task), DS.Type.body, offset == index && !isDone, DS.Palette.textSecondary)
                    Caption(stringResource(story.done), DS.Type.body, offset == index && isDone, DS.Palette.textSecondary)
                }
            }
        }
    }
}

@Composable
private fun Caption(text: String, style: TextStyle, isShown: Boolean, color: Color) {
    val shown by animateFloatAsState(if (isShown) 1f else 0f, DS.Motion.springOf(0.45f, 0.85f), label = "caption")
    DSText(text, style, Modifier.graphicsLayer { alpha = shown.coerceIn(0f, 1f) }.then(if (isShown) Modifier else Modifier.clearAndSetSemantics { }), color, TextAlign.Center)
}
