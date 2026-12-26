package com.cleanme.app

import com.cleanme.core.common.AppJson
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.PaywallSource
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer

/** Every place in the app. Arguments are plain text, so a route survives a restart of the process. */
@Serializable
sealed interface Route {
    @Serializable
    data object Onboarding : Route

    @Serializable
    data object Home : Route

    /** One of the cleaning modes. [isHandedOver]: compression of items picked on another screen. */
    @Serializable
    data class Mode(val modeId: String, val periodJson: String? = null, val isHandedOver: Boolean = false) : Route {
        constructor(mode: AppMode, period: SwipePeriod? = null, isHandedOver: Boolean = false) :
            this(mode.id, period?.let { AppJson.encodeToString(SwipePeriod.serializer(), it) }, isHandedOver)

        val mode: AppMode get() = checkNotNull(AppMode.of(modeId))
        val period: SwipePeriod? get() = periodJson?.let { AppJson.decodeFromString(SwipePeriod.serializer(), it) }
    }

    @Serializable
    data class Album(val albumId: String) : Route

    @Serializable
    data class Paywall(val sourceId: String, val count: Int? = null) : Route {
        constructor(source: PaywallSource, count: Int? = null) : this(source.id, count)

        val source: PaywallSource get() = PaywallSource.entries.first { it.id == sourceId }
    }

    @Serializable
    data object Vault : Route

    @Serializable
    data object Settings : Route

    @Serializable
    data object Statistics : Route

    @Serializable
    data object SwipeGestures : Route
}
