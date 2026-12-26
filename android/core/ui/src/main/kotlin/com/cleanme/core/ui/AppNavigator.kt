package com.cleanme.core.ui

import androidx.compose.runtime.staticCompositionLocalOf
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject

/**
 * Where screens can lead. Features never see each other: they ask for a place, the app module knows
 * the screen behind it.
 */
interface AppNavigator {
    fun back()

    /** Home from any depth. */
    fun goHome()

    /** Opens a mode over the current screen. [period]: the deck the photo swiper opens with. */
    fun openMode(mode: AppMode, period: SwipePeriod? = null)

    /** Leaves the mode on screen for another one, with Home right behind it. */
    fun switchMode(mode: AppMode, period: SwipePeriod? = null)

    /** [subject]: what the user was about to do, for a paywall over a locked action. */
    fun openPaywall(source: PaywallSource, subject: PaywallSubject? = null)
    fun openAlbum(id: String)
    fun openVault()
    fun openSettings()
    fun openStatistics()
    fun openSwipeGestures()

    /** The compression of photos picked elsewhere (see `CompressHandoff`). */
    fun openPhotoCompression()
    fun openVideoCompression()
}

val LocalAppNavigator = staticCompositionLocalOf<AppNavigator> { error("No navigator") }

/** One-time tips and guides that were already shown. */
class SeenFlags(private val store: KeyValueStore) {
    fun isSeen(key: String): Boolean = store.boolean("seen.$key") == true
    fun markSeen(key: String) = store.put("seen.$key", true)
    fun reset(vararg keys: String) = keys.forEach { store.remove("seen.$it") }
}

val LocalSeenFlags = staticCompositionLocalOf<SeenFlags> { error("No flags") }

/** Whether the user has Premium, for locks and badges. */
val LocalIsPremium = staticCompositionLocalOf { false }

/** The vault leaves no trace on other screens while it's hidden. */
val LocalVaultHidden = staticCompositionLocalOf { false }
