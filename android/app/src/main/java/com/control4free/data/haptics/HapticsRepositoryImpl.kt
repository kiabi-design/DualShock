package com.control4free.data.haptics

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.control4free.domain.repository.HapticsRepository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Haptics implementation using Android Vibrator API.
 * Matches iOS Haptics.swift: light tick for buttons, rumble from PS4.
 */
class HapticsRepositoryImpl(private val context: Context) : HapticsRepository {

    private val vibrator: Vibrator by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = context.getSystemService(VibratorManager::class.java)
            manager.getDefaultVibrator()
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
    }

    private val lightGenerator = android.view.HapticFeedbackConstants.LONG_PRESS

    override fun tick() {
        // Light tap feedback for button presses
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createOneShot(10, VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(10)
        }
    }

    override fun rumble(large: Int, small: Int) {
        if (large <= 0 && small <= 0) {
            stop()
            return
        }

        // Map PS4 motor values (0-255) to vibration intensity
        val intensity = maxOf(large, small) / 255f
        val sharpness = if (large + small > 0) small.toFloat() / (large + small) else 0f

        // Duration: PS4 repeats rumble every ~200ms, we'll vibrate for 400ms
        val duration = 400

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Create waveform with amplitude based on intensity
            val amplitude = (intensity * 255).toInt().coerceIn(1, 255)
            val effect = VibrationEffect.createWaveform(
                longArrayOf(0, duration.toLong()),
                intArrayOf(0, amplitude),
                -1 // don't repeat
            )
            vibrator.vibrate(effect)
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(duration.toLong())
        }
    }

    override fun stop() {
        vibrator.cancel()
    }
}