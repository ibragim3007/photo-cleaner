package com.cleanme.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavHostController
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.LocalIsPremium
import com.cleanme.core.ui.LocalSeenFlags
import com.cleanme.core.ui.LocalVaultHidden
import com.cleanme.core.ui.job.BackgroundJobHost
import com.cleanme.core.ui.media.SystemPromptHost
import com.cleanme.core.vault.VaultLibrary
import com.cleanme.core.vault.ui.VaultSetup
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first

/** Onboarding on the first launch, then Home and everything it leads to. */
@Composable
internal fun AppRoot(model: AppViewModel) {
    val controller = rememberNavController()
    val navigator = remember(controller) { RouteNavigator(controller) }
    val isOnboarded by model.isOnboarded.collectAsStateWithLifecycle()
    val isPremium by model.isPremium.collectAsStateWithLifecycle()
    val vault by model.vault.lock.flow.collectAsStateWithLifecycle()
    val request by model.request.collectAsStateWithLifecycle()
    val start = remember { if (isOnboarded) Route.Home else Route.Onboarding }
    /** Home settles first, so the paywall rises over it rather than with it. */
    var awaitsPaywall by remember { mutableStateOf(model.claimLaunchPaywall()) }

    CompositionLocalProvider(
        LocalAppNavigator provides navigator, LocalSeenFlags provides model.seen, LocalIsPremium provides isPremium, LocalVaultHidden provides vault.isHidden,
    ) {
        AppFrame(controller, model.jobs) {
            AppNavHost(controller, start, isCalm = !awaitsPaywall, onMode = model::modeShown)
        }
        SystemPromptHost(model.prompts)
        VaultSetupHost(model.vault)
    }

    LaunchedEffect(Unit) {
        if (!awaitsPaywall) return@LaunchedEffect
        delay(600)
        if (!model.isPremium.value && model.request.value == null) navigator.openPaywall(PaywallSource.Launch)
        awaitsPaywall = false
    }
    LaunchedEffect(isOnboarded) {
        val isInside = controller.currentBackStackEntryFlow.first().destination.hasRoute<Route.Onboarding>().not()
        if (isOnboarded != isInside) navigator.restart(if (isOnboarded) Route.Home else Route.Onboarding)
    }
    LaunchedEffect(request) {
        val route = request ?: return@LaunchedEffect
        navigator.follow(route)
        model.requestTaken()
    }
}

/** The screens, with the bar of a job that runs off screen under them. */
@Composable
private fun AppFrame(controller: NavHostController, jobs: BackgroundJobs, content: @Composable () -> Unit) {
    val entry by controller.currentBackStackEntryAsState()
    val job by jobs.offScreen.collectAsStateWithLifecycle(null)
    // Only under Home and the modes: the vault, a paywall and onboarding stand alone.
    val allowsBar = entry?.destination?.let { it.hasRoute<Route.Home>() || it.hasRoute<Route.Mode>() } == true
    val showsBar = allowsBar && job != null
    Column(Modifier.fillMaxSize().background(DS.Palette.background)) {
        // The bar stands on the system's own one, so the screen above doesn't make room for it twice.
        Box(Modifier.weight(1f).then(if (showsBar) Modifier.consumeWindowInsets(WindowInsets.navigationBars) else Modifier)) { content() }
        if (allowsBar) BackgroundJobHost(jobs, if (showsBar) Modifier.navigationBarsPadding() else Modifier)
    }
}

/** The first “Hide” before the vault exists: it's set up, then the hiding carries on. */
@Composable
private fun VaultSetupHost(vault: VaultLibrary) {
    val request by vault.setupRequest.collectAsStateWithLifecycle()
    request?.let { answer ->
        DSCover({ answer.complete(false) }) {
            Box(Modifier.dsScreen()) { VaultSetup(vault.lock, stringResource(R.string.first_create_a_passcode_and_the)) { answer.complete(it) } }
        }
    }
}
