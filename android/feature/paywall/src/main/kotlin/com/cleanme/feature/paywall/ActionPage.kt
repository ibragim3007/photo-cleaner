package com.cleanme.feature.paywall

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.resources.R
import com.cleanme.core.ui.showcase.FanCard
import com.cleanme.core.ui.showcase.PhotoFan
import com.cleanme.core.ui.showcase.PhotoMark
import kotlinx.coroutines.delay

/**
 * Over a locked action, built around what the user was about to do: the photos they picked with the
 * mark they'd get, the action itself as the headline, then what else Premium does. A shorter screen
 * gets smaller photos.
 */
@Composable
internal fun ActionPage(state: PaywallUiState, subject: PaywallSubject, credits: Int, freeDaily: Int, footer: @Composable () -> Unit) {
    val insights = state.insights
    val mark = subject.mark(state.source)
    val cards = state.subjectPhotos.map { FanCard(it, mark, subject.isVideo) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        BoxWithConstraints(Modifier.weight(1f)) {
            val isTight = maxHeight < 400.dp
            val room = when { maxHeight >= 520.dp -> 144.dp; maxHeight >= 470.dp -> 116.dp; maxHeight >= 400.dp -> 88.dp; else -> 60.dp }
            // Five photos at full size would run off the screen's edges.
            val photoWidth = if (cards.size > 3) minOf(room, 116.dp) else room
            Column(
                // Clear of the cross in the corner.
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(horizontal = DS.Space.screen)
                    .padding(top = if (isTight) DS.Space.m else DS.Space.xxl, bottom = DS.Space.s),
                Arrangement.spacedBy(if (isTight) DS.Space.m else DS.Space.xl, Alignment.CenterVertically), Alignment.CenterHorizontally,
            ) {
                if (cards.isNotEmpty()) MarkedFan(cards, photoWidth, Modifier.dsAppear(0))
                Column(Modifier.dsAppear(1), Arrangement.spacedBy(DS.Space.xxs), Alignment.CenterHorizontally) {
                    DSText(reason(state.source, subject, credits), DS.Type.headline, color = DS.Palette.textSecondary, align = TextAlign.Center)
                    DSText(headline(state.source, subject), DS.Type.display, align = TextAlign.Center)
                }
                // Its place is held while the library is being measured.
                Benefits(insights ?: PaywallInsights(), freeDaily, Modifier.alpha(if (insights == null) 0f else 1f).dsAppear(2))
            }
        }
        footer()
    }
}

/** The fan with its marks landing once the photos are in place. */
@Composable
private fun MarkedFan(cards: List<FanCard>, width: Dp, modifier: Modifier) {
    var isMarked by remember { mutableStateOf(false) }
    val marked by animateFloatAsState(if (isMarked) 1f else 0f, spring(0.55f, Spring.StiffnessMediumLow), label = "marks")
    LaunchedEffect(Unit) { delay(600); isMarked = true }
    PhotoFan(
        // The fan grows to both sides in turn: an even number of photos leans to one.
        cards, width, modifier.fillMaxWidth().height(width * 4 / 3 + DS.Space.m).offset(x = if (cards.size % 2 == 0) width * SPREAD / 2 else 0.dp),
        spread = SPREAD, tilt = 7f, marked = { marked }, rim = DS.Palette.background,
    )
}

private const val SPREAD = 0.56f

/** What Premium would do with the photos; none when they just wait to be sorted. */
private fun PaywallSubject.mark(source: PaywallSource): PhotoMark? = when (source) {
    PaywallSource.JunkDelete, PaywallSource.SimilarDelete, PaywallSource.TournamentDelete, PaywallSource.VideoDelete -> PhotoMark.Delete
    PaywallSource.Compress -> if (removesMotion) PhotoMark.Still else PhotoMark.Compress
    else -> null
}

/** Why the paywall is up. */
@Composable
private fun reason(source: PaywallSource, subject: PaywallSubject, credits: Int): String = when (source) {
    PaywallSource.JunkDelete, PaywallSource.SimilarDelete, PaywallSource.TournamentDelete, PaywallSource.VideoDelete -> stringResource(R.string.already_picked_one_step_left)
    PaywallSource.DailyLimit, PaywallSource.DailyDone, PaywallSource.VideoLimit, PaywallSource.VideoDone -> stringResource(R.string.todays_limit_is_used_up)
    PaywallSource.Period -> stringResource(R.string.any_week_any_month)
    PaywallSource.Similar -> pluralStringResource(R.plurals.more_similar_photos_are_locked, subject.count, subject.count)
    PaywallSource.Compress ->
        if (credits > 0) stringResource(R.string.free_compressions_left, credits) else stringResource(R.string.no_free_compressions_left_today)
    PaywallSource.Home, PaywallSource.Launch, PaywallSource.Onboarding -> stringResource(R.string.cleanme_premium)
}

/** The action itself, with the user's own numbers. */
@Composable
private fun headline(source: PaywallSource, subject: PaywallSubject): AnnotatedString {
    val count = subject.count
    val amount = dsFormat.bytes(subject.bytes)
    val isNamed = subject.isWorthNaming
    val period = subject.period.orEmpty()
    val text = when (source) {
        PaywallSource.VideoDelete ->
            if (isNamed) pluralStringResource(R.plurals.delete_videos_and_get_back, count, count, amount) else pluralStringResource(R.plurals.delete_videos, count, count)
        PaywallSource.JunkDelete, PaywallSource.SimilarDelete, PaywallSource.TournamentDelete ->
            if (isNamed) pluralStringResource(R.plurals.delete_photos_and_get_back, count, count, amount) else pluralStringResource(R.plurals.delete_photos, count, count)
        PaywallSource.DailyLimit, PaywallSource.DailyDone -> pluralStringResource(R.plurals.photos_still_to_sort, count, count)
        PaywallSource.VideoLimit, PaywallSource.VideoDone -> pluralStringResource(R.plurals.videos_still_to_sort, count, count)
        PaywallSource.Period -> if (count > 0) pluralStringResource(R.plurals.photos_to_sort, count, period, count) else stringResource(R.string.opens_with_premium, period)
        PaywallSource.Similar -> if (isNamed) stringResource(R.string.get_back_more_from_similar_photos, amount) else stringResource(R.string.the_other_groups_are_locked)
        PaywallSource.Compress -> when {
            !isNamed -> stringResource(R.string.compress_photos_and_videos_without_limits)
            subject.removesMotion -> pluralStringResource(R.plurals.remove_motion_from_photos_and_get, count, count, amount)
            subject.isVideo -> pluralStringResource(R.plurals.compress_videos_and_get_back, count, count, amount)
            else -> pluralStringResource(R.plurals.compress_photos_and_get_back, count, count, amount)
        }
        PaywallSource.Home, PaywallSource.Launch, PaywallSource.Onboarding -> stringResource(R.string.clean_without_limits)
    }
    return accented(text, period.ifEmpty { amount })
}

/** [text] with [piece] of it in the accent color. */
@Composable
internal fun accented(text: String, piece: String): AnnotatedString {
    val style = SpanStyle(color = DS.Palette.accentInk)
    return buildAnnotatedString {
        append(text)
        val start = text.indexOf(piece)
        if (piece.isNotEmpty() && start >= 0) addStyle(style, start, start + piece.length)
    }
}
