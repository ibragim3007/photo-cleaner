package com.cleanme.feature.onboarding

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.analytics.OnboardingEvents
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import com.cleanme.core.ui.gift.rememberSeconds
import com.cleanme.core.ui.media.bundledPicture
import kotlin.math.PI
import kotlin.math.sin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private class Banner(val title: String, val text: String)

/** Last step, after Premium: the notification permission, with a ringing bell and sample banners. */
@Composable
internal fun NotificationsPage(model: OnboardingViewModel, onContinue: () -> Unit) {
    val haptics = LocalHaptics.current
    val tips by model.banners.collectAsStateWithLifecycle()
    var isRequesting by remember { mutableStateOf(false) }
    /** Before Android 13 notifications are on without asking. */
    val canAsk = remember { Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !model.notificationsAllowed() }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { isGranted ->
        isRequesting = false
        model.notificationsAnswered(if (isGranted) OnboardingEvents.NotificationsAnswer.Allowed else OnboardingEvents.NotificationsAnswer.Denied)
        if (isGranted) haptics.play(DSHaptics.Pattern.Save)
        onContinue()
    }
    // The samples are up right away; the user's real numbers swap in when they're ready.
    val fallback = listOf(
        Banner(stringResource(R.string.you_can_free_up_1_8), stringResource(R.string.text_6_videos_take_up_the)),
        // No number here: it may sit next to the user's real ones.
        Banner(stringResource(R.string.space_isnt_back_yet), stringResource(R.string.empty_trash)),
    )
    val real = tips.orEmpty().map { Banner(it.title, it.body) }
    // One real tip and one sample on another topic keep the stack looking full.
    val banners = if (real.size == 1) real + fallback[1] else real.ifEmpty { fallback }
    LaunchedEffect(Unit) { model.measure() }
    Column(Modifier.fillMaxSize()) {
        PageTitle(stringResource(R.string.well_warn_you_before_storage_runs), null, Modifier.dsAppear(1))
        FittedArt(350.dp, 330.dp, Modifier.weight(1f).fillMaxWidth().padding(horizontal = DS.Space.screen, vertical = DS.Space.l)) {
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally) {
                RingingBell(Modifier.pop(50, 0.5f))
                Column(Modifier.heightIn(min = 170.dp), Arrangement.spacedBy(DS.Space.xs)) {
                    banners.take(2).forEachIndexed { index, banner ->
                        BannerCard(banner, stringResource(if (index == 0) R.string.now else R.string.tomorrow), index)
                    }
                }
            }
        }
        PageFooter(
            stringResource(if (canAsk) R.string.turn_on_notifications else R.string.text_continue),
            {
                if (canAsk && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    if (!isRequesting) {
                        isRequesting = true
                        launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
                    }
                } else {
                    model.notificationsAnswered(if (model.notificationsAllowed()) OnboardingEvents.NotificationsAnswer.Allowed else OnboardingEvents.NotificationsAnswer.Denied)
                    onContinue()
                }
            },
            Modifier.dsAppear(3), isRequesting,
        ) {
            if (canAsk) {
                DSPlainButton(stringResource(R.string.not_now), {
                    model.notificationsAnswered(OnboardingEvents.NotificationsAnswer.Skipped)
                    onContinue()
                }, ink = DS.Palette.textSecondary)
            }
        }
    }
}

/** Slides down from above like a fresh notification. */
@Composable
private fun BannerCard(banner: Banner, time: String, index: Int) {
    val shown = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        delay(index * 120L)
        shown.animateTo(1f, DS.Motion.springOf(0.6f, 0.75f))
    }
    Row(
        Modifier.padding(horizontal = if (index == 0) 0.dp else DS.Space.s).graphicsLayer {
            translationY = -28.dp.toPx() * (1 - shown.value)
            scaleX = 0.94f + 0.06f * shown.value
            scaleY = scaleX
            alpha = shown.value.coerceIn(0f, 1f) * if (index == 0) 1f else 0.85f
        }.fillMaxWidth().dsSurface().padding(horizontal = 14.dp, vertical = DS.Space.s),
        Arrangement.spacedBy(DS.Space.s),
    ) {
        Image(painterResource(bundledPicture("brand_mark")), null, Modifier.size(38.dp).clip(DS.Shape.of(9.dp)))
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                DSText(banner.title, DS.Type.caption, Modifier.weight(1f), maxLines = 1, weight = FontWeight.SemiBold)
                DSText(time, DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1)
            }
            DSText(banner.text, DS.Type.callout, maxLines = 2)
        }
    }
}

/** A flat blue bell that rings every few seconds, with a red count badge. */
@Composable
private fun RingingBell(modifier: Modifier) {
    val seconds = rememberSeconds()
    Box(modifier.size(112.dp).background(DS.Palette.accent, CircleShape), Alignment.Center) {
        DSIcon(
            DSGlyph.Bell,
            Modifier.graphicsLayer {
                val t = seconds.value % 2.6f
                rotationZ = if (t < 1) sin(t * 2 * PI.toFloat() * 3.5f) * 13 * (1 - t) else 0f
                transformOrigin = TransformOrigin(0.5f, 0.1f)
            },
            54.dp, 0.09f, DS.Palette.onAccent,
        )
        Box(Modifier.offset(40.dp, (-40).dp).pop(600).background(DS.Palette.background, CircleShape).padding(3.dp).size(27.dp).background(Swatch.Delete.fill, CircleShape), Alignment.Center) {
            DSText("2", DS.Type.rounded(15, FontWeight.ExtraBold), color = Swatch.Delete.onFill)
        }
    }
}
