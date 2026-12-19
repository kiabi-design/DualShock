package com.control4free.controller

/**
 * Swipe-to-look: the free area on the right part of the screen turns finger speed into camera speed
 * (the right stick on the PS4), like in mobile shooters. Port of TouchCamera from the iOS app.
 * Values live in Prefs (same key names as iOS) and are read live.
 */
object TouchCamera {
    data class Settings(
        val enabled: Boolean,
        val zone: Float,        // share of the screen width, measured from the right edge
        val sensX: Float,
        val sensY: Float,
        val accel: Float,       // 0 = linear ... 1 = strong acceleration curve
        val smoothing: Float,   // 0 = raw ... 0.9 = soft
        val deadzone: Float,    // how far past the game's own stick deadzone the camera starts
        val maxOutput: Float,   // cap of the stick deflection
    )

    private fun key(name: String) = "touchCamera.$name"

    val settings: Settings
        get() = Settings(
            enabled = Prefs.bool(key("enabled"), true),
            zone = Prefs.float(key("zone"), 0.5f).coerceIn(0.3f, 0.8f),
            sensX = Prefs.float(key("sensX"), 1f).coerceIn(0.2f, 4f),
            sensY = Prefs.float(key("sensY"), 1f).coerceIn(0.2f, 4f),
            accel = Prefs.float(key("accel"), 0.35f).coerceIn(0f, 1f),
            smoothing = Prefs.float(key("smoothing"), 0.2f).coerceIn(0f, 0.9f),
            deadzone = Prefs.float(key("deadzone"), 0.18f).coerceIn(0f, 0.4f),
            maxOutput = Prefs.float(key("maxOutput"), 1f).coerceIn(0.4f, 1f),
        )

    fun value(name: String, fallback: Float): Float = Prefs.float(key(name), fallback)
    fun set(name: String, value: Float) = Prefs.putFloat(key(name), value)
    fun setEnabled(on: Boolean) = Prefs.putBool(key("enabled"), on)

    fun reset() {
        for (name in listOf("enabled", "zone", "sensX", "sensY", "accel", "smoothing", "deadzone", "maxOutput")) {
            Prefs.remove(key(name))
        }
    }
}
