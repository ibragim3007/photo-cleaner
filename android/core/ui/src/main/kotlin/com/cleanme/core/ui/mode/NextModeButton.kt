package com.cleanme.core.ui.mode

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.analytics.HomeEvents
import com.cleanme.core.data.advice.HomeAdvisor
import com.cleanme.core.data.advice.HomeRecommendation
import com.cleanme.core.data.swipe.DailySwipeQuota
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.data.swipe.SwipeUpNext
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.model.AppLimits
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.LocalAppNavigator
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine

/** Where to go from a mode that has nothing left to do. */
data class NextMode(val mode: AppMode, val period: SwipePeriod? = null, val title: String) {
    companion object {
        /**
         * Home's best suggestion but for the mode itself; then the photos still waiting for a swipe;
         * then a tournament, for a library already in order.
         */
        fun choose(deck: List<HomeRecommendation>, current: AppMode, canSwipePhotos: Boolean, cupPhotos: Int, strings: Strings): NextMode? {
            val best = deck.firstOrNull { it.mode != current }
            return when {
                best != null -> NextMode(best.mode, best.kind.period, best.title)
                canSwipePhotos && current != AppMode.SwipePhotos -> NextMode(AppMode.SwipePhotos, title = strings.get(R.string.sort_photos_with_swipes))
                cupPhotos >= AppLimits.SMALLEST_CUP && current != AppMode.Tournament -> NextMode(AppMode.Tournament, title = strings.get(R.string.hold_a_photo_tournament))
                else -> null
            }
        }
    }
}

@HiltViewModel
class NextModeViewModel @Inject constructor(
    private val advisor: HomeAdvisor,
    private val upNext: SwipeUpNext,
    private val quota: DailySwipeQuota,
    private val events: HomeEvents,
    private val strings: Strings,
) : ViewModel() {
    fun next(current: AppMode): Flow<NextMode?> = combine(advisor.advice, upNext.hand) { advice, hand ->
        val estimate = advice.numbers?.estimate ?: return@combine null
        if (hand == null) return@combine null
        NextMode.choose(
            advice.deck, current, hand.ids.isNotEmpty() && !quota.current.isExhausted, estimate.photoCount - estimate.screenshots.count, strings,
        )
    }

    fun refresh() {
        advisor.refresh()
        upNext.refresh()
    }

    fun opened(mode: AppMode) {
        events.modeOpened(mode, HomeEvents.Origin.EmptyMode)
        advisor.didOpen(mode)
    }
}

/**
 * The main button of a mode's empty state: takes the user to [NextMode] in place of this screen, so
 * “Back” leads home. Nothing until the library is measured, or with nowhere to go.
 */
@Composable
fun NextModeButton(current: AppMode, modifier: Modifier = Modifier) {
    val model = hiltViewModel<NextModeViewModel>()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val next by remember(current) { model.next(current) }.collectAsStateWithLifecycle(null)
    LaunchedEffect(Unit) { model.refresh() }
    AnimatedVisibility(next != null, modifier, fadeIn(), fadeOut()) {
        val shown = next ?: return@AnimatedVisibility
        DSPrimaryButton(shown.title, {
            haptics.play(DSHaptics.Pattern.Tap)
            model.opened(shown.mode)
            navigator.switchMode(shown.mode, shown.period)
        })
    }
}
