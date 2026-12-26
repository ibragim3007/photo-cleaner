package com.cleanme.feature.home

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import com.cleanme.core.analytics.AppEvents
import com.cleanme.core.data.review.FeedbackReason
import com.cleanme.core.data.review.ReviewPrompt
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSChip
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastState
import com.cleanme.core.designsystem.illustration.DSGlossyBadge
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.Picture
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.PictureImage
import com.google.android.play.core.ktx.launchReview
import com.google.android.play.core.ktx.requestReview
import com.google.android.play.core.review.ReviewManagerFactory
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * “Do you like CleanMe?” after a cleanup: “Yes” leads to Google Play's rating card, “Not really” to
 * the feedback sheet. [isCalm]: Home is in front with nothing over it and nothing to open.
 */
@Composable
internal fun ReviewPromptHost(model: HomeViewModel, isCalm: Boolean, toast: DSToastState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val haptics = LocalHaptics.current
    var asks by remember { mutableStateOf(false) }
    var showsFeedback by remember { mutableStateOf(false) }
    LaunchedEffect(isCalm) {
        if (!isCalm || asks || showsFeedback) return@LaunchedEffect
        // Home settles first and shows its new figure.
        delay(1200)
        asks = model.claimReview()
    }
    if (asks) {
        ReviewQuestion { answer ->
            asks = false
            model.reviewAnswered(answer)
            when (answer) {
                ReviewPrompt.Answer.Yes -> scope.launch { askForRating(context) }
                ReviewPrompt.Answer.No -> showsFeedback = true
                ReviewPrompt.Answer.Later -> Unit
            }
        }
    }
    val thanks = stringResource(R.string.thanks_well_read_it)
    if (showsFeedback) {
        FeedbackSheet({ showsFeedback = false }) { reasons, text ->
            showsFeedback = false
            model.sendFeedback(reasons, text)
            haptics.play(DSHaptics.Pattern.Save)
            toast.show(DSToast(DSGlyph.HeartFill, thanks))
        }
    }
}

/** Google Play decides whether its card shows; nothing tells the app the answer. */
private suspend fun askForRating(context: Context) {
    val activity = generateSequence(context) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<Activity>().firstOrNull() ?: return
    runCatching {
        val manager = ReviewManagerFactory.create(context)
        manager.launchReview(activity, manager.requestReview())
    }
}

/** The question in the middle of a dimmed screen. Doesn't mention stars or the store. */
@Composable
private fun ReviewQuestion(onAnswer: (ReviewPrompt.Answer) -> Unit) {
    val haptics = LocalHaptics.current
    val finish = { answer: ReviewPrompt.Answer -> haptics.play(DSHaptics.Pattern.Tap); onAnswer(answer) }
    Dialog({ finish(ReviewPrompt.Answer.Later) }) {
        Box(Modifier.widthIn(max = 400.dp).background(DS.Palette.sheet, DS.Shape.xl)) {
            Column(
                Modifier.verticalScroll(rememberScrollState()).padding(DS.Space.l).padding(top = DS.Space.m),
                Arrangement.spacedBy(DS.Space.xl), Alignment.CenterHorizontally,
            ) {
                Box {
                    Box(Modifier.size(DS.Size.iconBadgeLarge).clip(DS.Shape.of(DS.Size.iconBadgeLarge * 0.26f))) {
                        PictureImage(Picture.Bundled("brand_mark"), DS.Size.iconBadgeLarge, Modifier.fillMaxSize())
                    }
                    DSGlossyBadge(DSGlyph.HeartFill, Swatch.Sunset, 32.dp, Modifier.align(Alignment.BottomEnd).offset(10.dp, 8.dp))
                }
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                    DSText(stringResource(R.string.do_you_like_cleanme), DS.Type.title, align = TextAlign.Center)
                    DSText(
                        stringResource(R.string.tell_us_how_its_going_it), DS.Type.callout,
                        color = DS.Palette.textSecondary, align = TextAlign.Center,
                    )
                }
                Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                    DSPrimaryButton(stringResource(R.string.yes_i_like_it), { finish(ReviewPrompt.Answer.Yes) })
                    DSSecondaryButton(stringResource(R.string.not_really), { finish(ReviewPrompt.Answer.No) })
                }
            }
            DSIconButton(
                DSGlyph.Cross, stringResource(R.string.close), { finish(ReviewPrompt.Answer.Later) }, Modifier.align(Alignment.TopEnd).padding(DS.Space.s),
                32.dp, DS.Palette.surfaceMuted, DS.Palette.textSecondary, 13.dp,
            )
        }
    }
}

/** What's wrong, in a tap or two: common reasons as chips, one's own words below; either is enough. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FeedbackSheet(onDismiss: () -> Unit, onSend: (Set<FeedbackReason>, String) -> Unit) {
    var reasons by remember { mutableStateOf(emptySet<FeedbackReason>()) }
    /** The last chip picked: the input asks about it. */
    var latest by remember { mutableStateOf<FeedbackReason?>(null) }
    var text by remember { mutableStateOf("") }
    DSSheet(onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).imePadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs, bottom = DS.Space.m),
            Arrangement.spacedBy(DS.Space.l),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
                DSText(stringResource(R.string.what_went_wrong), DS.Type.title)
                DSText(stringResource(R.string.pick_a_reason_or_write_your), DS.Type.callout, color = DS.Palette.textSecondary)
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                for (reason in FeedbackReason.entries) {
                    DSChip(stringResource(reason.title), reason in reasons, {
                        if (reason in reasons) {
                            reasons = reasons - reason
                            if (latest == reason) latest = reasons.lastOrNull()
                        } else {
                            reasons = reasons + reason
                            latest = reason
                        }
                    })
                }
            }
            Feedback(text, stringResource(latest?.question ?: R.string.what_would_you_change)) { text = it }
            DSPrimaryButton(stringResource(R.string.send), { onSend(reasons, text) }, enabled = reasons.isNotEmpty() || text.isNotBlank())
            DSText(
                stringResource(R.string.photos_are_never_sent_leave_out), DS.Type.caption, Modifier.fillMaxWidth(),
                DS.Palette.textSecondary, TextAlign.Center,
            )
        }
    }
}

@Composable
private fun Feedback(text: String, prompt: String, onChange: (String) -> Unit) {
    var isFocused by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxWidth().background(DS.Palette.surfaceMuted, DS.Shape.m)
            .border(DS.Line.emphasis, if (isFocused) DS.Palette.accent else Color.Transparent, DS.Shape.m).padding(DS.Space.m),
        horizontalAlignment = Alignment.End,
    ) {
        BasicTextField(
            text, { onChange(AppEvents.clip(it)) }, Modifier.fillMaxWidth().onFocusChanged { isFocused = it.isFocused },
            textStyle = DS.Type.body.copy(color = DS.Palette.textPrimary), cursorBrush = SolidColor(DS.Palette.accent), minLines = 2, maxLines = 4,
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
        ) { field ->
            Box {
                if (text.isEmpty()) DSText(prompt, DS.Type.body, color = DS.Palette.textSecondary)
                field()
            }
        }
        // Only once the end is near.
        if (text.length > AppEvents.TEXT_LIMIT - 50) DSText("${text.length}/${AppEvents.TEXT_LIMIT}", DS.Type.caption, color = DS.Palette.textSecondary)
    }
}
