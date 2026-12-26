package com.cleanme.core.analytics

import android.content.Context
import android.os.SystemClock
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.BuildInfo
import com.cleanme.core.common.JsonFile
import com.cleanme.core.common.KeyValueStore
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import kotlinx.coroutines.CoroutineScope
import kotlinx.serialization.builtins.ListSerializer
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
object AnalyticsModule {
    @Provides
    @Singleton
    fun analytics(
        @ApplicationContext context: Context,
        store: KeyValueStore,
        build: BuildInfo,
        dispatchers: AppDispatchers,
        @ApplicationScope scope: CoroutineScope,
        time: AppTime,
    ) = AppAnalytics(
        store = store,
        file = JsonFile(context.filesDir.resolve("analytics-queue.json"), ListSerializer(AnalyticsEvent.serializer())),
        // Without an address nothing is collected.
        transport = build.analyticsUrl.takeIf { it.isNotEmpty() }?.let { HttpTransport(it, dispatchers) },
        firebase = FirebaseSink.create(context),
        device = DeviceFacts(build.versionName, if (build.isDebug) "debug" else "googleplay"),
        scope = scope,
        time = time,
        uptime = SystemClock::elapsedRealtime,
    )

    @Provides
    fun tracker(analytics: AppAnalytics): Tracker = analytics
}
