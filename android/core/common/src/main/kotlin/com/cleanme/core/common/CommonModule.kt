package com.cleanme.core.common

import android.content.Context
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
object CommonModule {
    @Provides
    @Singleton
    fun dispatchers() = AppDispatchers()

    @Provides
    @Singleton
    @ApplicationScope
    fun applicationScope(dispatchers: AppDispatchers): CoroutineScope =
        CoroutineScope(SupervisorJob() + dispatchers.main)

    @Provides
    @Singleton
    fun time() = AppTime()

    @Provides
    @Singleton
    fun launchFlags() = LaunchFlags()

    @Provides
    @Singleton
    fun keyValueStore(@ApplicationContext context: Context): KeyValueStore =
        PreferencesStore(context.getSharedPreferences("cleanme", Context.MODE_PRIVATE))
}
