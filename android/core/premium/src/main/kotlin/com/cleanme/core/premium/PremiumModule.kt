package com.cleanme.core.premium

import android.content.Context
import com.cleanme.core.common.BuildInfo
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
object PremiumModule {
    @Provides
    @Singleton
    fun billing(@ApplicationContext context: Context, build: BuildInfo): BillingGateway =
        if (build.revenueCatKey.isEmpty()) UnavailableBilling else RevenueCatBilling(context, build.revenueCatKey, build.isDebug)

    @Provides
    fun status(access: PremiumAccess): PremiumStatus = access
}
