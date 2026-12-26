package com.cleanme.app

import androidx.lifecycle.Lifecycle
import androidx.navigation.NavHostController
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.ui.AppNavigator

/** The features' way around, on top of the navigation library. */
internal class RouteNavigator(private val controller: NavHostController) : AppNavigator {
    override fun back() {
        // A second tap while the screen is leaving changes nothing.
        if (controller.currentBackStackEntry?.lifecycle?.currentState?.isAtLeast(Lifecycle.State.STARTED) == true) controller.popBackStack()
    }

    override fun goHome() {
        controller.popBackStack<Route.Home>(inclusive = false)
    }

    override fun openMode(mode: AppMode, period: SwipePeriod?) = open(Route.Mode(mode, period))

    override fun switchMode(mode: AppMode, period: SwipePeriod?) =
        controller.navigate(Route.Mode(mode, period)) { popUpTo<Route.Home>() }

    override fun openPaywall(source: PaywallSource, subject: PaywallSubject?) = open(Route.Paywall(source, subject))
    override fun openAlbum(id: String) = open(Route.Album(id))
    override fun openVault() = open(Route.Vault)
    override fun openSettings() = open(Route.Settings)
    override fun openStatistics() = open(Route.Statistics)
    override fun openSwipeGestures() = open(Route.SwipeGestures)
    override fun openPhotoCompression() = open(Route.Mode(AppMode.CompressPhotos, isHandedOver = true))
    override fun openVideoCompression() = open(Route.Mode(AppMode.CompressVideos, isHandedOver = true))

    private fun open(route: Route) = controller.navigate(route) { launchSingleTop = true }

    /** Onboarding is over, or everything was erased: nothing stays behind the new start. */
    fun restart(route: Route) = controller.navigate(route) {
        popUpTo(controller.graph.id) { inclusive = true }
    }

    fun follow(request: Route) = if (request is Route.Mode) switchMode(request.mode, request.period) else goHome()
}
