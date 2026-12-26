package com.cleanme.core.analysis

import android.graphics.Bitmap
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.abs

/** How good the faces of a shot came out. */
interface FaceQuality {
    /** 0…1, averaged over the faces; `null` when there are none. Blocks; background threads only. */
    fun score(bitmap: Bitmap): Float?
}

/** Open eyes, a smile and a face turned to the camera, by ML Kit's on-device detector. */
@Singleton
class MlKitFaceQuality @Inject constructor() : FaceQuality {
    private val detector by lazy {
        FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setClassificationMode(FaceDetectorOptions.CLASSIFICATION_MODE_ALL)
                .setMinFaceSize(0.08f)
                .build(),
        )
    }

    override fun score(bitmap: Bitmap): Float? = runCatching {
        val faces = Tasks.await(detector.process(InputImage.fromBitmap(bitmap, 0)), 5, TimeUnit.SECONDS)
        if (faces.isEmpty()) null else faces.map(::quality).average().toFloat()
    }.getOrNull()

    private fun quality(face: Face): Float {
        val eyes = listOfNotNull(face.leftEyeOpenProbability, face.rightEyeOpenProbability)
        val open = if (eyes.isEmpty()) 0.5f else eyes.average().toFloat()
        val smile = face.smilingProbability ?: 0.3f
        val turn = 1 - (abs(face.headEulerAngleY) / 60f).coerceAtMost(1f)
        return 0.55f * open + 0.2f * smile + 0.25f * turn
    }
}
