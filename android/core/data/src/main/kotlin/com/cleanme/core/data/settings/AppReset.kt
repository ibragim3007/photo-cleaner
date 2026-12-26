package com.cleanme.core.data.settings

import android.content.Context
import androidx.work.WorkManager
import com.cleanme.core.analysis.AnalysisFiles
import com.cleanme.core.analytics.AppAnalytics
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.album.AlbumStore
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.data.swipe.CompressCredits
import com.cleanme.core.data.swipe.CompressGift
import com.cleanme.core.data.swipe.DailySwipeQuota
import com.cleanme.core.data.swipe.SwipeGestures
import com.cleanme.core.data.swipe.SwipeStores
import com.cleanme.core.data.swipe.SwipeUpNext
import com.cleanme.core.premium.PremiumAccess
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Provider
import javax.inject.Singleton

/** Something a feature keeps on the phone and has to forget with the account. */
fun interface Erasable {
    fun erase()
}

/**
 * The app keeps no server account: “Delete Account” erases everything it stored on this phone, the
 * vault included, and starts over from onboarding. Photos and videos in the library stay.
 */
@Singleton
class AppReset @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val store: KeyValueStore,
    private val stores: SwipeStores,
    private val upNext: SwipeUpNext,
    private val gestures: SwipeGestures,
    private val albums: AlbumStore,
    private val progress: CleanupProgress,
    private val quota: DailySwipeQuota,
    private val credits: CompressCredits,
    private val compressGift: CompressGift,
    private val activity: ActivityLog,
    private val analysis: AnalysisFiles,
    private val analytics: AppAnalytics,
    private val premium: PremiumAccess,
    private val onboarding: OnboardingStore,
    /** What the features keep themselves. */
    private val features: Provider<Set<@JvmSuppressWildcards Erasable>>,
) {
    fun eraseEverything() {
        features.get().forEach(Erasable::erase)
        stores.clear()
        upNext.clear()
        gestures.reset()
        albums.clear()
        analysis.clear()
        WorkManager.getInstance(context).cancelAllWork()
        store.clear()
        progress.reset()
        activity.reset()
        quota.reset()
        credits.reset()
        compressGift.refresh()
        analytics.reset()
        premium.linkAnalytics()
        // Last: the root goes back to onboarding.
        onboarding.reset()
    }
}
