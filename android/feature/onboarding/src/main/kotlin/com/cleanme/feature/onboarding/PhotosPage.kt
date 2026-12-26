package com.cleanme.feature.onboarding

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.analytics.OnboardingEvents
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.mountainPath
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.PhotoAccess
import com.cleanme.core.resources.R
import com.cleanme.core.ui.gift.rememberSeconds
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.media.rememberAccessRequest
import com.cleanme.core.ui.showcase.AccessSettingsGuide
import kotlinx.coroutines.delay

private const val GRID = 9
private const val CELL = 70

/** Photo library access. Once granted, the grid fills with the user's latest photos. */
@Composable
internal fun PhotosPage(model: OnboardingViewModel, onContinue: () -> Unit) {
    val haptics = LocalHaptics.current
    val access by model.access.access.collectAsStateWithLifecycle()
    var isRequesting by remember { mutableStateOf(false) }
    var isAnswered by remember { mutableStateOf(false) }
    /** What access was when the page opened. */
    val before = remember { model.access.current }
    var photos by remember { mutableStateOf<List<MediaItem>>(emptyList()) }
    val shown = remember { mutableStateListOf<MediaItem>() }
    val ask = rememberAccessRequest(model.access) { answer ->
        isRequesting = false
        isAnswered = true
        model.events.photoAccessAnswered(answer, OnboardingEvents.AccessOrigin.Prompt)
        // Refused: stays here and shows how to turn it on in the settings.
        if (!answer.isGranted) haptics.play(DSHaptics.Pattern.Tap)
    }
    val isBlocked = access == PhotoAccess.Denied
    LaunchedEffect(access.isGranted) {
        if (!access.isGranted) return@LaunchedEffect
        if (!before.isGranted && !isAnswered) model.events.photoAccessAnswered(access, OnboardingEvents.AccessOrigin.Settings)
        model.measure()
        photos = model.recentPhotos(GRID)
        for (photo in photos) {
            shown += photo
            delay(60)
        }
        haptics.play(DSHaptics.Pattern.Save)
        if (before.isGranted) return@LaunchedEffect
        // Lets the real photos land before moving on.
        delay(1300)
        onContinue()
    }
    Column(Modifier.fillMaxSize()) {
        PageTitle(
            stringResource(R.string.photo_access), if (isBlocked) stringResource(R.string.access_is_turned_off_turn_it) else null, Modifier.dsAppear(1),
        )
        FittedArt(340.dp, 330.dp, Modifier.weight(1f).fillMaxWidth().padding(horizontal = DS.Space.screen, vertical = DS.Space.l)) {
            PhotoGrid(shown, isDone = access.isGranted && shown.size == photos.size)
        }
        AnimatedContent(isBlocked, Modifier.padding(horizontal = DS.Space.l).padding(bottom = DS.Space.xl), label = "blocked", transitionSpec = { fadeIn() togetherWith fadeOut() }) { blocked ->
            if (blocked) AccessSettingsGuide(stringResource(R.string.allow_access)) else {
                Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                    PointRow(DSGlyph.Shield, stringResource(R.string.analysis_happens_only_on_your_phone), Modifier.dsAppear(2))
                    PointRow(DSGlyph.Check, stringResource(R.string.nothing_is_deleted_without_your_ok), Modifier.dsAppear(3))
                }
            }
        }
        PageFooter(
            stringResource(if (access.isGranted) R.string.text_continue else R.string.allow_access),
            {
                when {
                    isRequesting -> Unit
                    access.isGranted -> {
                        if (before.isGranted) model.events.photoAccessAnswered(access, OnboardingEvents.AccessOrigin.Earlier)
                        onContinue()
                    }
                    isBlocked -> model.links.openAppSettings()
                    else -> {
                        isRequesting = true
                        ask()
                    }
                }
            },
            Modifier.dsAppear(4), isRequesting,
        ) {
            if (access == PhotoAccess.NotDetermined) {
                DSText(stringResource(R.string.in_the_ios_prompt_choose_allow), DS.Type.caption, color = DS.Palette.textSecondary, align = TextAlign.Center)
            } else if (isBlocked) DSPlainButton(stringResource(R.string.continue_without_access), onContinue, ink = DS.Palette.textSecondary)
        }
    }
}

@Composable
private fun BoxScope.PhotoGrid(photos: List<MediaItem>, isDone: Boolean) {
    Box(Modifier.pop(50, 0.85f).dsSurface(DS.Radius.xl).padding(DS.Space.s)) {
        Column(Modifier.clip(DS.Shape.m), Arrangement.spacedBy(6.dp)) {
            repeat(GRID / 3) { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    repeat(3) { column ->
                        val hill = DS.Palette.accentSoft
                        Box(Modifier.size(CELL.dp).clip(DS.Shape.m).background(DS.Palette.accentSoft).drawBehind { drawPath(mountainPath(size, 0.35f, 0.55f, 0.6f), hill) }) {
                            val photo = photos.getOrNull(row * 3 + column)
                            androidx.compose.animation.AnimatedVisibility(photo != null, enter = fadeIn() + scaleIn(DS.Motion.springOf(0.45f, 0.8f), 1.15f)) {
                                if (photo != null) MediaImage(photo, CELL.dp, Modifier.fillMaxSize())
                            }
                        }
                    }
                }
            }
        }
        // A line that sweeps down while the library is being "looked at".
        val seconds = rememberSeconds(!isDone)
        val accent = DS.Palette.accent
        if (!isDone && !LocalReduceMotion.current) {
            Canvas(Modifier.matchParentSize()) {
                val y = size.height * EaseInOut.transform(seconds.value % 2.4f / 2.4f)
                drawRoundRect(accent, Offset(0f, y - 1.5.dp.toPx()), Size(size.width, 3.dp.toPx()), CornerRadius(1.5.dp.toPx()))
            }
        }
    }
    GlyphChip(DSGlyph.Copies, Swatch.Lagoon, stringResource(R.string.duplicates), Modifier.offset((-112).dp, (-118).dp).pop(500))
    GlyphChip(DSGlyph.PlayFill, Swatch.Sunset, stringResource(R.string.large_videos), Modifier.offset(104.dp, (-8).dp).pop(750))
    SolidBadge(DSGlyph.Shield, Swatch.Ocean, 58.dp, Modifier.offset((-104).dp, 126.dp).pop(1000))
    if (isDone) SolidBadge(DSGlyph.Check, Swatch.Keep, 54.dp, Modifier.offset(110.dp, 120.dp).pop(0, 0.3f))
}
