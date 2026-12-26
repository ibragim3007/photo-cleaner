package com.cleanme.core.designsystem

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.VibrationEffect.Composition.PRIMITIVE_CLICK
import android.os.VibrationEffect.Composition.PRIMITIVE_QUICK_FALL
import android.os.VibrationEffect.Composition.PRIMITIVE_TICK
import android.os.Vibrator
import android.os.VibratorManager
import androidx.compose.runtime.staticCompositionLocalOf

/**
 * The app's tactile language: one pattern per meaning. Use `haptics.play(Keep)` instead of ad-hoc
 * vibrations.
 */
class DSHaptics(context: Context) {
    enum class Pattern {
        /** Swipe deck: one light, short tap as the card is thrown. Weight tells the directions apart. */
        SwipeDelete, SwipeKeep, SwipeSave,

        /** Swipe deck: the card comes back. */
        SwipeUndo,

        /** Thrown to trash: a firm thud with a short decaying rumble. */
        Delete,

        /** Kept: a soft “heartbeat” double tap. */
        Keep,

        /** Undo: quick rising “rewind” ticks. */
        Undo,

        /** Saved to an album: a bright rising sparkle. */
        Save,

        /** Cards dealt onto the table. */
        Deal,

        /** Generic light confirmation. */
        Tap,

        /** A step of a slider, a selection. */
        Select,

        /** Video timeline picked up or let go. */
        Scrub,
    }

    /** One beat of a longer track that runs along an animation. */
    data class Beat(val atMs: Int, val intensity: Float, val durationMs: Int = 12)

    private val vibrator: Vibrator? = (
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Vibrator::class.java)
        }
        )?.takeIf { it.hasVibrator() }

    private val hasPrimitives = vibrator?.areAllPrimitivesSupported(PRIMITIVE_CLICK, PRIMITIVE_TICK, PRIMITIVE_QUICK_FALL) == true

    fun play(pattern: Pattern) {
        val vibrator = vibrator ?: return
        // Haptics are decoration: never fail loudly.
        runCatching { vibrator.vibrate(if (hasPrimitives) composed(pattern) else simple(pattern)) }
    }

    /** Plays a whole timed track at once, so it stays in sync with an animation started with it. */
    fun play(beats: List<Beat>) {
        val vibrator = vibrator ?: return
        if (beats.isEmpty()) return
        val timings = mutableListOf<Long>()
        val amplitudes = mutableListOf<Int>()
        var time = 0
        for (beat in beats.sortedBy { it.atMs }) {
            timings += (beat.atMs - time).coerceAtLeast(0).toLong()
            amplitudes += 0
            timings += beat.durationMs.toLong()
            amplitudes += (beat.intensity * 255).toInt().coerceIn(1, 255)
            time = maxOf(time, beat.atMs) + beat.durationMs
        }
        runCatching { vibrator.vibrate(VibrationEffect.createWaveform(timings.toLongArray(), amplitudes.toIntArray(), -1)) }
    }

    fun stop() {
        vibrator?.cancel()
    }

    private fun composed(pattern: Pattern): VibrationEffect {
        val c = VibrationEffect.startComposition()
        when (pattern) {
            Pattern.SwipeDelete -> c.addPrimitive(PRIMITIVE_CLICK, 0.5f)
            Pattern.SwipeKeep -> c.addPrimitive(PRIMITIVE_CLICK, 0.35f)
            Pattern.SwipeSave -> c.addPrimitive(PRIMITIVE_TICK, 0.7f)
            Pattern.SwipeUndo -> c.addPrimitive(PRIMITIVE_TICK, 0.5f)
            Pattern.Delete -> c.addPrimitive(PRIMITIVE_CLICK, 1f).addPrimitive(PRIMITIVE_QUICK_FALL, 0.7f, 15)
            Pattern.Keep -> c.addPrimitive(PRIMITIVE_CLICK, 0.8f).addPrimitive(PRIMITIVE_CLICK, 0.5f, 120)
            Pattern.Undo -> rising(c, 0.35f, 0.5f, 0.7f)
            Pattern.Save -> rising(c, 0.45f, 0.6f, 0.9f)
            Pattern.Deal -> rising(c, 0.3f, 0.4f, 0.55f)
            Pattern.Tap -> c.addPrimitive(PRIMITIVE_CLICK, 0.45f)
            Pattern.Select, Pattern.Scrub -> c.addPrimitive(PRIMITIVE_TICK, 0.4f)
        }
        return c.compose()
    }

    private fun rising(c: VibrationEffect.Composition, vararg scales: Float) =
        scales.forEachIndexed { index, scale -> c.addPrimitive(PRIMITIVE_TICK, scale, if (index == 0) 0 else 55) }

    private fun simple(pattern: Pattern): VibrationEffect = VibrationEffect.createPredefined(
        when (pattern) {
            Pattern.Delete -> VibrationEffect.EFFECT_HEAVY_CLICK
            Pattern.Keep -> VibrationEffect.EFFECT_DOUBLE_CLICK
            Pattern.SwipeDelete, Pattern.Save, Pattern.Undo, Pattern.Deal, Pattern.Tap -> VibrationEffect.EFFECT_CLICK
            else -> VibrationEffect.EFFECT_TICK
        },
    )
}

val LocalHaptics = staticCompositionLocalOf<DSHaptics> { error("DSTheme isn't applied") }
