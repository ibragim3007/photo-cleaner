package com.cleanme.core.analysis

import android.content.Context
import com.cleanme.core.common.JsonFile
import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.serialization.builtins.serializer

/** Where the scanners keep what they learned. Findings live in the cache folder, decisions don't. */
@Singleton
class AnalysisFiles @Inject constructor(@ApplicationContext context: Context) {
    internal val similar = SimilarCache(context.cacheDir.resolve("similar-photos.bin"))
    internal val similarScan = JsonFile(context.cacheDir.resolve("similar-scan.json"), StoredScan.serializer())
    internal val similarDecisions = JsonFile(context.filesDir.resolve("similar-decisions.json"), SimilarDecisions.serializer())
    internal val junk = JsonFile(context.cacheDir.resolve("junk-photos.json"), JunkCache.serializer())

    /** “Delete Account”: forget everything. */
    fun clear() {
        similar.delete()
        similarScan.delete()
        similarDecisions.delete()
        junk.delete()
    }
}

@Module
@InstallIn(SingletonComponent::class)
abstract class AnalysisModule {
    @Binds
    abstract fun thermals(thermals: PhoneThermals): ScanThermals

    @Binds
    abstract fun faces(faces: MlKitFaceQuality): FaceQuality
}
