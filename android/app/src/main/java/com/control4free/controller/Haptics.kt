package com.control4free.controller

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/** Phone vibration: a light tick for button presses and the game's rumble from the PS4. */
class Haptics(context: Context) {
    private val vibrator: Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    private val usable: Vibrator? get() = vibrator?.takeIf { it.hasVibrator() }

    fun tick() {
        val v = usable ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                v.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK))
            } else {
                v.vibrate(VibrationEffect.createOneShot(10, 80))
            }
        } catch (e: Exception) { /* ignore */ }
    }

    /** `large` and `small` are the PS4's two motor strengths, 0...255. */
    fun rumble(large: Int, small: Int) {
        if (large <= 0 && small <= 0) { stop(); return }
        val v = usable ?: return
        val amplitude = maxOf(large, small).coerceIn(1, 255)
        try {
            val effect = if (v.hasAmplitudeControl()) VibrationEffect.createOneShot(400, amplitude)
            else VibrationEffect.createOneShot(400, VibrationEffect.DEFAULT_AMPLITUDE)
            v.vibrate(effect)
        } catch (e: Exception) { /* ignore */ }
    }

    fun stop() {
        try { vibrator?.cancel() } catch (e: Exception) { /* ignore */ }
    }
}
