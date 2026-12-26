package com.cleanme.app

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.IntOffset
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.toRoute
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.feature.album.AlbumScreen
import com.cleanme.feature.compress.CompressScreen
import com.cleanme.feature.home.HomeScreen
import com.cleanme.feature.junk.JunkScreen
import com.cleanme.feature.onboarding.OnboardingScreen
import com.cleanme.feature.paywall.PaywallScreen
import com.cleanme.feature.settings.SettingsScreen
import com.cleanme.feature.settings.SwipeGesturesScreen
import com.cleanme.feature.settings.statistics.StatisticsScreen
import com.cleanme.feature.similar.SimilarScreen
import com.cleanme.feature.swipe.SwipeScreen
import com.cleanme.feature.swipe.SwipeTourScreen
import com.cleanme.feature.tournament.TournamentScreen
import com.cleanme.feature.vault.VaultScreen

private const val MOVE = 340

/** Screens slide in from the side; what stands over everything else rises from below. */
@Composable
internal fun AppNavHost(controller: NavHostController, start: Route, /** Home may ask its questions. */ isCalm: Boolean, onMode: (AppMode) -> Unit) {
    val spec = tween<IntOffset>(MOVE, easing = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f))
    NavHost(
        controller, start, Modifier.fillMaxSize(),
        enterTransition = { slideInHorizontally(spec) { it } },
        exitTransition = { if (targetState.isCover) fadeOut(tween(MOVE)) else slideOutHorizontally(spec) { -it / 4 } + fadeOut(tween(MOVE), 0.6f) },
        popEnterTransition = { if (initialState.isCover) fadeIn(tween(MOVE)) else slideInHorizontally(spec) { -it / 4 } + fadeIn(tween(MOVE), 0.6f) },
        popExitTransition = { slideOutHorizontally(spec) { it } },
    ) {
        composable<Route.Onboarding>(enterTransition = { fadeIn(tween(500)) }, exitTransition = { fadeOut(tween(300)) }) {
            OnboardingScreen(tour = { SwipeTourScreen(it) }, paywall = { onClose -> PaywallScreen(PaywallSource.Onboarding, onClose = onClose) })
        }
        composable<Route.Home>(
            enterTransition = { fadeIn(tween(500)) + scaleIn(tween(500), 1.04f) },
        ) { HomeScreen(isCalm) }
        composable<Route.Mode> { entry ->
            val route = entry.toRoute<Route.Mode>()
            LaunchedEffect(Unit) { onMode(route.mode) }
            ModeScreen(route)
        }
        composable<Route.Settings> { SettingsScreen() }
        composable<Route.Statistics> { StatisticsScreen() }
        composable<Route.SwipeGestures> { SwipeGesturesScreen() }
        cover<Route.Album> { AlbumScreen() }
        cover<Route.Vault> { VaultScreen() }
        cover<Route.Paywall> { entry ->
            val route = entry.toRoute<Route.Paywall>()
            val navigator = LocalAppNavigator.current
            PaywallScreen(route.source, route.subject, navigator::back)
        }
    }
}

@Composable
private fun ModeScreen(route: Route.Mode) = when (route.mode) {
    AppMode.SwipePhotos -> SwipeScreen(MediaKind.Photo, route.period)
    AppMode.SwipeVideos -> SwipeScreen(MediaKind.Video)
    AppMode.CompressPhotos, AppMode.CompressVideos, AppMode.LivePhotos -> CompressScreen(route.mode, route.isHandedOver)
    AppMode.SimilarPhotos -> SimilarScreen()
    AppMode.JunkPhotos -> JunkScreen()
    AppMode.Tournament -> TournamentScreen()
}

private val NavBackStackEntry.isCover: Boolean
    get() = destination.hasRoute<Route.Album>() || destination.hasRoute<Route.Vault>() || destination.hasRoute<Route.Paywall>()

private inline fun <reified T : Route> NavGraphBuilder.cover(noinline content: @Composable (NavBackStackEntry) -> Unit) {
    val spec = tween<IntOffset>(MOVE, easing = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f))
    composable<T>(
        enterTransition = { slideInVertically(spec) { it } },
        exitTransition = { fadeOut(tween(MOVE)) },
        popEnterTransition = { fadeIn(tween(MOVE)) },
        popExitTransition = { slideOutVertically(spec) { it } },
    ) { content(it) }
}
