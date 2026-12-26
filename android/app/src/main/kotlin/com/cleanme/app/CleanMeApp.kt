package com.cleanme.app

import android.app.Application
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.BuildInfo
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.HiltAndroidApp
import dagger.hilt.components.SingletonComponent
import javax.inject.Inject
import javax.inject.Singleton

@HiltAndroidApp
class CleanMeApp : Application() {
    @Inject lateinit var lifecycle: AppLifecycle

    override fun onCreate() {
        super.onCreate()
        lifecycle.install()
    }
}

@Module
@InstallIn(SingletonComponent::class)
object BuildModule {
    @Provides
    @Singleton
    fun build() = BuildInfo(
        isDebug = BuildConfig.DEBUG,
        forcePremium = BuildConfig.FORCE_PREMIUM,
        versionName = BuildConfig.VERSION_NAME,
        versionCode = BuildConfig.VERSION_CODE,
        applicationId = BuildConfig.APPLICATION_ID,
        revenueCatKey = BuildConfig.REVENUECAT_KEY,
        analyticsUrl = BuildConfig.ANALYTICS_URL,
    )
}
