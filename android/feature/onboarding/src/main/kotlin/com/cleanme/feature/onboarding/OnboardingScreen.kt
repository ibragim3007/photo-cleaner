package com.cleanme.feature.onboarding

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.feature.onboarding.demo.FeaturesPage
import com.cleanme.feature.onboarding.intro.WelcomePage
import com.cleanme.feature.onboarding.library.LibraryPage
import com.cleanme.feature.onboarding.privacy.PrivacyPage

/**
 * First launch: welcome → features → privacy → photo access → library report → ten swipes on the
 * user's own photos → Premium → notifications → Home. Closed halfway, it carries on from the same step.
 *
 * The swipes and Premium are other features' screens, so the app passes them in.
 */
@Composable
fun OnboardingScreen(tour: @Composable (onFinish: () -> Unit) -> Unit, paywall: @Composable (onClose: () -> Unit) -> Unit) {
    val model = hiltViewModel<OnboardingViewModel>()
    val step by model.step.collectAsStateWithLifecycle()
    val haptics = LocalHaptics.current
    Column(Modifier.dsScreen()) {
        AnimatedVisibility(step.showsProgress, enter = fadeIn(), exit = fadeOut()) {
            OnboardingProgress(step.progressIndex, OnboardingStep.PROGRESS_COUNT, Modifier.statusBarsPadding().onboardingTopBar())
        }
        // A calm cross-fade in place: the old page goes quickly, the new one fades in right after.
        AnimatedContent(step, Modifier.weight(1f), { fadeIn(tween(300, 120)) togetherWith fadeOut(tween(150)) }, label = "step") { shown ->
            val next = {
                haptics.play(DSHaptics.Pattern.Tap)
                model.next(shown)
            }
            when (shown) {
                OnboardingStep.Welcome -> WelcomePage(next)
                OnboardingStep.Features -> FeaturesPage({ model.events.demoDone(it) }, next)
                OnboardingStep.Privacy -> PrivacyPage(next)
                OnboardingStep.Photos -> PhotosPage(model, next)
                OnboardingStep.Library -> LibraryPage(model, next)
                OnboardingStep.Tour -> tour(next)
                OnboardingStep.Paywall -> paywall(next)
                OnboardingStep.Notifications -> NotificationsPage(model, next)
            }
        }
    }
}
