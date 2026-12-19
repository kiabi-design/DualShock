package com.control4free.controller

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.input.InputManager as SystemInputManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Manages all external input sources (gamepad, keyboard, mouse, motion sensors) and merges them with touch input. */
object InputManager {
    private lateinit var appContext: Context
    private val main = Handler(Looper.getMainLooper())

    // MARK: - Public state
    var connectedGamepad: InputDevice? = null
        private set
    var connectedKeyboard: InputDevice? = null
        private set
    var connectedMouse: InputDevice? = null
        private set

    // Callbacks
    var onGamepadStateChange: ((InputDevice?) -> Unit)? = null
    var onKeyboardStateChange: ((InputDevice?) -> Unit)? = null
    var onMouseStateChange: ((InputDevice?) -> Unit)? = null
    var onMergedInput: ((PadState) -> Unit)? = null

    /** When set, the next key press goes here instead of the game (the "add key mapping" row). */
    var keyCapture: ((String) -> Unit)? = null

    // Per-source input
    private var touchInput = PadState()
    private var gamepadInput = PadState()
    private var keyboardInput = PadState()
    private var mouseInputState = PadState()
    val mouseInput: PadState get() = mouseInputState
    private var gyroSteeringInput = PadState()

    // Gyro steering (phone tilt -> a whole stick)
    private var sensorManager: SensorManager? = null
    private var gravitySensor: Sensor? = null
    private var accelSensor: Sensor? = null
    private var gyroSensor: Sensor? = null
    private val gravityRaw = DoubleArray(3)   // Android convention (m/s^2, +9.8 up on the axis pointing up)
    private val rotationRaw = DoubleArray(3)  // rad/s
    private var gotGravity = false
    private var gyroTickRunning = false

    private var _gyroSteeringEnabled = false
    private var _gyroSteeringSensitivity = 1.0   // multiplier
    private var _gyroSteeringDeadzone = 0.05     // radians (~3 degrees)
    private var _gyroSteeringSmoothing = 0.85    // low-pass filter (0-1)
    private var gyroSteeringZeroRoll = 0.0       // calibrated zero offset
    private var gyroSteeringLastLX = 128.0       // smoothed output
    private var gyroSteeringCurrentAngle: Double? = null  // latest wheel angle (for calibration)
    private var _gyroSteeringTarget = GyroTarget.LEFT     // which stick the gyro replaces
    private var gyroSteeringZeroPitch = 0.0      // calibrated forward/back tilt
    private var gyroSteeringLastLY = 128.0       // smoothed output Y
    private var gyroSteeringCurrentPitch: Double? = null  // latest forward/back tilt (for calibration)
    // Right stick (camera) works on how fast the phone moves, not on how far it is tilted
    private var gyroRateBiasWheel = 0.0          // calibrated sensor drift
    private var gyroRateBiasTilt = 0.0
    private var gyroRateWheelAvg = 0.0           // slow average of the raw rates (for calibration)
    private var gyroRateTiltAvg = 0.0

    // Gamepad's own gyroscope (DualShock 4 / DualSense motion sensors, Android 12+) drives the right stick
    private var _gamepadGyroEnabled = false
    private var _gamepadGyroInvertX = false
    private var _gamepadGyroInvertY = false
    private var gamepadGyroInput = PadState()
    private var gamepadGyroLastX = 128.0
    private var gamepadGyroLastY = 128.0
    private var gamepadSensorManager: SensorManager? = null

    // Camera inversion: applies to everything that moves the right stick (gyro, mouse, sticks)
    private var _cameraInvertX = false
    private var _cameraInvertY = false

    // Keyboard: WASD as the left stick, GTA-style vehicle mode
    private var _keyboardWASDStick = true
    private var kbUp = false
    private var kbDown = false
    private var kbLeft = false
    private var kbRight = false
    private var mappedL2 = 0
    private var mappedR2 = 0
    private val pressedKinds = HashMap<String, Kind>()

    // Mouse look: accumulated movement is turned into stick deflection 60 times a second
    private var mouseAccumX = 0.0
    private var mouseAccumY = 0.0
    // Touch camera (swipe on the right part of the screen): added on top of every other camera source
    private var swipeRX = 128
    private var swipeRY = 128
    private var mouseTimerRunning = false
    private var scrollClear: Runnable? = null
    private var mouseButtonsDown = 0

    // Key mapping: key code string ("KeyW", "ArrowUp", "Space", ...) -> Kind
    private val keyMapping = LinkedHashMap<String, Kind>()

    enum class GyroTarget(val raw: String) { LEFT("left"), RIGHT("right") }

    /** Mouse mode: shooter (mouse = right stick + L2/R2) or racing (mouse = right stick only). */
    enum class MouseMode(val raw: String) {
        SHOOTER("shooter"), RACING("racing");

        val title: String get() = if (this == SHOOTER) "Shooter" else "Racing"
        fun select() = Prefs.putString("mouseMode", raw)

        companion object {
            val current: MouseMode
                get() = if (Prefs.string("mouseMode") == "racing") RACING else SHOOTER
        }
    }

    private val mouseMode: MouseMode get() = MouseMode.current

    // Public getters
    var onGyroSteeringChange: ((Boolean) -> Unit)? = null
    val isGyroSteeringEnabled: Boolean get() = _gyroSteeringEnabled
    val gyroSteeringTarget: GyroTarget get() = _gyroSteeringTarget
    val gyroSteeringEnabled: Boolean get() = _gyroSteeringEnabled
    val cameraInvertX: Boolean get() = _cameraInvertX
    val cameraInvertY: Boolean get() = _cameraInvertY
    val keyboardWASDStick: Boolean get() = _keyboardWASDStick
    val gamepadGyroEnabled: Boolean get() = _gamepadGyroEnabled
    val gamepadGyroInvertX: Boolean get() = _gamepadGyroInvertX
    val gamepadGyroInvertY: Boolean get() = _gamepadGyroInvertY
    val gyroSteeringSensitivity: Double get() = _gyroSteeringSensitivity
    val gyroSteeringDeadzone: Double get() = _gyroSteeringDeadzone
    val gyroSteeringSmoothing: Double get() = _gyroSteeringSmoothing

    /** True when the connected gamepad reports rotation rate (DualShock 4, DualSense, ... on Android 12+). */
    val gamepadHasMotion: Boolean
        get() {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
            return try { connectedGamepad?.sensorManager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null } catch (e: Exception) { false }
        }
    private val gamepadGyroActive: Boolean get() = _gamepadGyroEnabled && gamepadHasMotion

    fun init(context: Context) {
        appContext = context.applicationContext
        loadGyroSteeringSettings()
        loadExtraSettings()
        loadKeyMapping()
        if (keyMapping.isEmpty()) setupDefaultKeyMapping()
        setupDeviceObservers()
    }

    private fun loadExtraSettings() {
        _cameraInvertX = Prefs.bool("cameraInvertX")
        _cameraInvertY = Prefs.bool("cameraInvertY")
        _keyboardWASDStick = if (Prefs.has("keyboardWASDStick")) Prefs.bool("keyboardWASDStick") else true
    }

    /** Global camera inversion for every camera source (gyro, gamepad gyro, mouse, sticks). */
    /**
     * Touch camera: the deflection is summed with whatever else drives the right stick (gyro, the mouse or a
     * physical stick), so they all work together.
     */
    fun setCameraSwipe(rx: Int, ry: Int) {
        if (rx == swipeRX && ry == swipeRY) return
        swipeRX = rx
        swipeRY = ry
        mergeAndEmit()
    }

    fun setCameraInvert(x: Boolean, y: Boolean) {
        _cameraInvertX = x
        _cameraInvertY = y
        Prefs.putBool("cameraInvertX", x)
        Prefs.putBool("cameraInvertY", y)
        mergeAndEmit()
    }

    /** WASD = left stick (default) or WASD = D-pad. */
    fun setKeyboardWASDStick(on: Boolean) {
        _keyboardWASDStick = on
        Prefs.putBool("keyboardWASDStick", on)
        kbUp = false; kbDown = false; kbLeft = false; kbRight = false
        applyWASDMapping()
        saveKeyMapping()
        updateKeyboardMovement()
    }

    private fun applyWASDMapping() {
        val dpad = listOf("KeyW" to Kind.UP, "KeyA" to Kind.LEFT, "KeyS" to Kind.DOWN, "KeyD" to Kind.RIGHT)
        for ((code, kind) in dpad) {
            if (_keyboardWASDStick) keyMapping.remove(code) else keyMapping[code] = kind
        }
    }

    // MARK: - Gyro Steering

    private fun loadGyroSteeringSettings() {
        _gyroSteeringEnabled = Prefs.bool("gyroSteeringEnabled")
        // A stored 0 is a legitimate value (e.g. zero deadzone), so only fall back when nothing was saved.
        _gyroSteeringSensitivity = if (Prefs.has("gyroSteeringSensitivity")) Prefs.double("gyroSteeringSensitivity") else 1.0
        _gyroSteeringDeadzone = if (Prefs.has("gyroSteeringDeadzone")) Prefs.double("gyroSteeringDeadzone") else 0.05
        _gyroSteeringSmoothing = if (Prefs.has("gyroSteeringSmoothing")) Prefs.double("gyroSteeringSmoothing") else 0.85
        gyroSteeringZeroRoll = Prefs.double("gyroSteeringZeroAngle")
        gyroSteeringZeroPitch = Prefs.double("gyroSteeringZeroPitch")
        _gyroSteeringTarget = if (Prefs.string("gyroSteeringTarget") == "right") GyroTarget.RIGHT else GyroTarget.LEFT
        _gamepadGyroEnabled = Prefs.bool("gamepadGyroEnabled")
        _gamepadGyroInvertX = Prefs.bool("gamepadGyroInvertX")
        _gamepadGyroInvertY = Prefs.bool("gamepadGyroInvertY")
        if (_gyroSteeringEnabled) startGyroSteering()
    }

    private fun saveGyroSteeringSettings() {
        Prefs.putBool("gyroSteeringEnabled", _gyroSteeringEnabled)
        Prefs.putDouble("gyroSteeringSensitivity", _gyroSteeringSensitivity)
        Prefs.putDouble("gyroSteeringDeadzone", _gyroSteeringDeadzone)
        Prefs.putDouble("gyroSteeringSmoothing", _gyroSteeringSmoothing)
        Prefs.putDouble("gyroSteeringZeroAngle", gyroSteeringZeroRoll)
        Prefs.putDouble("gyroSteeringZeroPitch", gyroSteeringZeroPitch)
        Prefs.putString("gyroSteeringTarget", _gyroSteeringTarget.raw)
    }

    fun toggleGyroSteering() {
        _gyroSteeringEnabled = !_gyroSteeringEnabled
        onGyroSteeringChange?.invoke(_gyroSteeringEnabled)
        saveGyroSteeringSettings()
        if (_gyroSteeringEnabled) startGyroSteering() else stopGyroSteering()
    }

    /** null = gyro off, otherwise gyro replaces that stick completely (the other stick is untouched). */
    fun setGyroSteering(target: GyroTarget?) {
        if (target == null) {
            setGyroSteeringEnabled(false)
            onGyroSteeringChange?.invoke(false)
            return
        }
        if (target != _gyroSteeringTarget) { gyroRateBiasWheel = 0.0; gyroRateBiasTilt = 0.0 }
        _gyroSteeringTarget = target
        if (_gyroSteeringEnabled) {
            saveGyroSteeringSettings()
            mergeAndEmit() // the previously driven stick goes back to its normal sources immediately
        } else {
            setGyroSteeringEnabled(true)
        }
        onGyroSteeringChange?.invoke(true)
    }

    fun setGyroSteeringEnabled(enabled: Boolean) {
        if (_gyroSteeringEnabled == enabled) return
        _gyroSteeringEnabled = enabled
        saveGyroSteeringSettings()
        if (enabled) startGyroSteering() else stopGyroSteering()
    }

    fun setGyroSteeringSensitivity(value: Double) {
        _gyroSteeringSensitivity = max(0.1, min(3.0, value))
        saveGyroSteeringSettings()
    }

    fun setGyroSteeringDeadzone(value: Double) {
        _gyroSteeringDeadzone = max(0.0, min(0.3, value))
        saveGyroSteeringSettings()
    }

    fun setGyroSteeringSmoothing(value: Double) {
        _gyroSteeringSmoothing = max(0.0, min(0.99, value))
        saveGyroSteeringSettings()
    }

    fun setGamepadGyroEnabled(enabled: Boolean) {
        _gamepadGyroEnabled = enabled
        Prefs.putBool("gamepadGyroEnabled", enabled)
        applyGamepadMotion()
    }

    fun setGamepadGyroInvert(x: Boolean, y: Boolean) {
        _gamepadGyroInvertX = x
        _gamepadGyroInvertY = y
        Prefs.putBool("gamepadGyroInvertX", x)
        Prefs.putBool("gamepadGyroInvertY", y)
    }

    /** Back to factory values (used by "Reset All" in Settings so the cached values don't overwrite the reset). */
    fun resetGyroSteeringSettings() {
        val wasEnabled = _gyroSteeringEnabled
        _gyroSteeringEnabled = false
        _gyroSteeringSensitivity = 1.0
        _gyroSteeringDeadzone = 0.05
        _gyroSteeringSmoothing = 0.85
        gyroSteeringZeroRoll = 0.0
        gyroSteeringZeroPitch = 0.0
        _gyroSteeringTarget = GyroTarget.LEFT
        _gamepadGyroInvertX = false
        _gamepadGyroInvertY = false
        Prefs.putBool("gamepadGyroInvertX", false)
        Prefs.putBool("gamepadGyroInvertY", false)
        setGamepadGyroEnabled(false)
        saveGyroSteeringSettings()
        if (wasEnabled) stopGyroSteering()
        onGyroSteeringChange?.invoke(false)
    }

    fun calibrateGyroSteeringZero() {
        // Current hold position becomes the stick center (wheel angle and forward/back tilt)
        gyroSteeringCurrentAngle?.let { gyroSteeringZeroRoll = it }
        gyroSteeringCurrentPitch?.let { gyroSteeringZeroPitch = it }
        // Camera mode: hold the phone still while calibrating and the small constant drift of the sensor is removed
        if (abs(gyroRateWheelAvg) < 0.3 && abs(gyroRateTiltAvg) < 0.3) {
            gyroRateBiasWheel = gyroRateWheelAvg
            gyroRateBiasTilt = gyroRateTiltAvg
        }
        saveGyroSteeringSettings()
    }

    private val sensorListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            val v = event.values
            when (event.sensor.type) {
                Sensor.TYPE_GRAVITY -> {
                    gravityRaw[0] = v[0].toDouble(); gravityRaw[1] = v[1].toDouble(); gravityRaw[2] = v[2].toDouble()
                    gotGravity = true
                }
                Sensor.TYPE_ACCELEROMETER -> {
                    // Fallback when the phone has no fused gravity sensor: low-pass the accelerometer.
                    if (gravitySensor == null) {
                        val a = 0.9
                        if (!gotGravity) {
                            gravityRaw[0] = v[0].toDouble(); gravityRaw[1] = v[1].toDouble(); gravityRaw[2] = v[2].toDouble()
                        } else {
                            gravityRaw[0] = a * gravityRaw[0] + (1 - a) * v[0]
                            gravityRaw[1] = a * gravityRaw[1] + (1 - a) * v[1]
                            gravityRaw[2] = a * gravityRaw[2] + (1 - a) * v[2]
                        }
                        gotGravity = true
                    }
                }
                Sensor.TYPE_GYROSCOPE -> {
                    rotationRaw[0] = v[0].toDouble(); rotationRaw[1] = v[1].toDouble(); rotationRaw[2] = v[2].toDouble()
                }
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private val gyroTick = object : Runnable {
        override fun run() {
            if (!gyroTickRunning) return
            if (gotGravity && _gyroSteeringEnabled) processGyroSteering()
            main.postDelayed(this, 16) // ~60 Hz like CMMotionManager on iOS
        }
    }

    private fun startGyroSteering() {
        if (sensorManager != null) return
        val manager = appContext.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        val gyro = manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        val gravity = manager.getDefaultSensor(Sensor.TYPE_GRAVITY)
        val accel = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        if (gyro == null || (gravity == null && accel == null)) return // device motion not available
        sensorManager = manager
        gyroSensor = gyro
        gravitySensor = gravity
        accelSensor = accel
        gotGravity = false
        // Delivered on the main thread so all input state is touched from one thread.
        manager.registerListener(sensorListener, gyro, SensorManager.SENSOR_DELAY_GAME, main)
        if (gravity != null) manager.registerListener(sensorListener, gravity, SensorManager.SENSOR_DELAY_GAME, main)
        else if (accel != null) manager.registerListener(sensorListener, accel, SensorManager.SENSOR_DELAY_GAME, main)
        gyroTickRunning = true
        main.removeCallbacks(gyroTick)
        main.postDelayed(gyroTick, 16)
    }

    private fun stopGyroSteering() {
        gyroTickRunning = false
        main.removeCallbacks(gyroTick)
        sensorManager?.unregisterListener(sensorListener)
        sensorManager = null
        gyroSensor = null; gravitySensor = null; accelSensor = null
        gyroSteeringCurrentAngle = null
        gyroSteeringCurrentPitch = null
        gyroRateBiasWheel = 0.0; gyroRateBiasTilt = 0.0; gyroRateWheelAvg = 0.0; gyroRateTiltAvg = 0.0
        // Reset the stick to center when disabled
        gyroSteeringLastLX = 128.0
        gyroSteeringLastLY = 128.0
        gyroSteeringInput.lx = 128
        gyroSteeringInput.ly = 128
        mergeAndEmit()
    }

    /**
     * Steering-wheel angle in radians (positive = turned right / clockwise as seen by the player),
     * taken from the gravity vector: rotation of the phone around the screen normal. Works in both
     * landscape orientations; null when the phone lies flat. Gravity is in the iOS/CoreMotion convention
     * (the direction gravity pulls, in g).
     */
    private fun wheelAngle(gx: Double, gy: Double): Double? {
        if (hypot(gx, gy) <= 0.35) return null
        return if (gx < 0) atan2(-gy, -gx) else atan2(gy, gx)
    }

    /** Forward/back tilt in radians (positive = top edge tilted away from the player), also from gravity. */
    private fun tiltPitch(gx: Double, gy: Double, gz: Double): Double = atan2(-gz, hypot(gx, gy))

    /** Angle difference wrapped into -pi...pi so crossing +-180 degrees can't flip the stick. */
    private fun wrapped(angle: Double): Double {
        var a = angle
        while (a > Math.PI) a -= 2 * Math.PI
        while (a < -Math.PI) a += 2 * Math.PI
        return a
    }

    /**
     * Deadzone is removed from the range (the stick starts at 0, no jump); full deflection at ~30 degrees,
     * scaled by sensitivity. Result is -1...1.
     */
    private fun normalizedAxis(delta: Double): Double {
        val magnitude = abs(delta)
        if (magnitude <= _gyroSteeringDeadzone) return 0.0
        val signed = (if (delta < 0) -1.0 else 1.0) * (magnitude - _gyroSteeringDeadzone)
        val fullLock = 0.52
        return max(-1.0, min(1.0, signed / fullLock * _gyroSteeringSensitivity))
    }

    /**
     * Rotation speed (rad/s) to stick deflection -1...1. Full deflection at ~2 rad/s (115 deg/s) with sensitivity 1.0;
     * the deadzone is a speed threshold here (small movements and sensor noise are ignored).
     */
    private fun normalizedRate(rate: Double): Double {
        val magnitude = abs(rate)
        if (magnitude <= _gyroSteeringDeadzone) return 0.0
        val fullRate = 2.0
        val signed = (if (rate < 0) -1.0 else 1.0) * (magnitude - _gyroSteeringDeadzone)
        return max(-1.0, min(1.0, signed / fullRate * _gyroSteeringSensitivity))
    }

    private fun processGyroSteering() {
        // Android's gravity sensor reports the opposite sign to CoreMotion's gravity vector.
        val g = SensorManager.GRAVITY_EARTH.toDouble()
        val gx = -gravityRaw[0] / g
        val gy = -gravityRaw[1] / g
        val gz = -gravityRaw[2] / g

        if (_gyroSteeringTarget == GyroTarget.RIGHT) {
            processPhoneAim(gx, gy, gz)
            return
        }

        // Left stick (wheel): the stick follows the tilt angle itself
        val angle = wheelAngle(gx, gy)
        if (angle == null) {
            // Flat on a table: behave as centered
            gyroSteeringCurrentAngle = null
            gyroSteeringCurrentPitch = null
            applySteering(0.0, 0.0, rateMode = false)
            return
        }
        val pitch = tiltPitch(gx, gy, gz)
        gyroSteeringCurrentAngle = angle
        gyroSteeringCurrentPitch = pitch

        val x = normalizedAxis(wrapped(angle - gyroSteeringZeroRoll))
        // Top edge toward the player = stick up, away = stick down (up = smaller Y on PS4)
        val y = normalizedAxis(pitch - gyroSteeringZeroPitch)
        applySteering(x, y, rateMode = false)
    }

    /**
     * Right stick: real gyro aiming (like a handheld console). Turning the whole phone left/right around the
     * vertical axis moves the camera horizontally, tipping it up/down moves it vertically. The stick follows how
     * fast the phone moves, so the camera stops the moment the phone stops. It does not matter how the phone is
     * held, and rotating it like a steering wheel (around the screen axis) does nothing special.
     */
    private fun processPhoneAim(gxIn: Double, gyIn: Double, gzIn: Double) {
        val wx = rotationRaw[0]; val wy = rotationRaw[1]; val wz = rotationRaw[2]
        val len = max(1e-6, sqrt(gxIn * gxIn + gyIn * gyIn + gzIn * gzIn))
        val gx = gxIn / len; val gy = gyIn / len; val gz = gzIn / len

        // Turning right (clockwise seen from above) = rotation along the gravity direction
        val turn = wx * gx + wy * gy + wz * gz

        // Left-right axis of the screen in landscape is the device y axis; make it horizontal
        val side = if (gx < 0) -1.0 else 1.0
        val dot = side * gy
        var lx = -dot * gx
        var ly = side - dot * gy
        var lz = -dot * gz
        val ll = sqrt(lx * lx + ly * ly + lz * lz)
        var pitchUp = 0.0
        if (ll > 0.2) {
            lx /= ll; ly /= ll; lz /= ll
            // Positive = top edge moving away from the player
            pitchUp = -(wx * lx + wy * ly + wz * lz)
        }

        gyroRateWheelAvg += (turn - gyroRateWheelAvg) * 0.1
        gyroRateTiltAvg += (pitchUp - gyroRateTiltAvg) * 0.1
        val x = normalizedRate(turn - gyroRateBiasWheel)
        val y = normalizedRate(pitchUp - gyroRateBiasTilt)
        applySteering(x, y, rateMode = true)
    }

    /** Both axes of the stick, -1...1 each. */
    private fun applySteering(x: Double, y: Double, rateMode: Boolean) {
        val targetX = min(255.0, max(1.0, 128 + x * 127))
        val targetY = min(255.0, max(1.0, 128 + y * 127))
        if (rateMode) {
            // No coasting: when the phone stops the stick is centered at once; only light smoothing while moving.
            val s = _gyroSteeringSmoothing * 0.3
            gyroSteeringLastLX = if (x == 0.0) 128.0 else gyroSteeringLastLX * s + targetX * (1 - s)
            gyroSteeringLastLY = if (y == 0.0) 128.0 else gyroSteeringLastLY * s + targetY * (1 - s)
        } else {
            gyroSteeringLastLX = gyroSteeringLastLX * _gyroSteeringSmoothing + targetX * (1 - _gyroSteeringSmoothing)
            gyroSteeringLastLY = gyroSteeringLastLY * _gyroSteeringSmoothing + targetY * (1 - _gyroSteeringSmoothing)
        }
        gyroSteeringInput.lx = Math.round(gyroSteeringLastLX).toInt()
        gyroSteeringInput.ly = Math.round(gyroSteeringLastLY).toInt()
        mergeAndEmit()
    }

    // MARK: - Devices (gamepad, keyboard, mouse)

    private fun isGamepad(d: InputDevice): Boolean {
        val s = d.sources
        return !d.isVirtual &&
            ((s and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
                (s and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK)
    }

    private fun isKeyboard(d: InputDevice): Boolean =
        !d.isVirtual && !isGamepad(d) &&
            (d.sources and InputDevice.SOURCE_KEYBOARD) == InputDevice.SOURCE_KEYBOARD &&
            d.keyboardType == InputDevice.KEYBOARD_TYPE_ALPHABETIC

    private fun isMouse(d: InputDevice): Boolean {
        if (d.isVirtual || isGamepad(d)) return false
        val name = d.name.lowercase()
        if (name.contains("touchpad") || name.contains("motion sensors")) return false // a gamepad's own pad
        return (d.sources and InputDevice.SOURCE_MOUSE) == InputDevice.SOURCE_MOUSE
    }

    private val deviceListener = object : SystemInputManager.InputDeviceListener {
        override fun onInputDeviceAdded(deviceId: Int) = refreshDevices()
        override fun onInputDeviceRemoved(deviceId: Int) = refreshDevices()
        override fun onInputDeviceChanged(deviceId: Int) = refreshDevices()
    }

    private fun setupDeviceObservers() {
        val sim = appContext.getSystemService(Context.INPUT_SERVICE) as? SystemInputManager
        sim?.registerInputDeviceListener(deviceListener, main)
        refreshDevices()
    }

    // A gamepad that has just been plugged in (cable) or paired (Bluetooth), or that the player has just pressed
    // a button on, takes over from the one used before. -1 = nobody asked for a switch.
    private var preferredPadId = -1
    private val knownPadIds = HashSet<Int>()
    private var padsSeeded = false

    /** Looks at every attached input device and keeps one gamepad / keyboard / mouse. The newest gamepad wins. */
    fun refreshDevices() {
        var pad: InputDevice? = null
        var kb: InputDevice? = null
        var mouse: InputDevice? = null
        val ids = InputDevice.getDeviceIds()
        val padIds = HashSet<Int>()
        for (id in ids) {
            val d = InputDevice.getDevice(id) ?: continue
            if (isGamepad(d)) {
                padIds.add(id)
                if (pad == null) pad = d
            } else if (kb == null && isKeyboard(d)) kb = d
            else if (mouse == null && isMouse(d)) mouse = d
        }
        // Remember which gamepads were already there: one that appears now (Xbox pad on a cable or over
        // Bluetooth) is picked automatically. At app start nothing counts as new.
        if (padsSeeded) {
            for (id in padIds) if (id !in knownPadIds) preferredPadId = id
        }
        knownPadIds.retainAll(padIds)
        knownPadIds.addAll(padIds)
        padsSeeded = true
        if (preferredPadId !in padIds) preferredPadId = -1

        val preferred = if (preferredPadId >= 0) InputDevice.getDevice(preferredPadId) else null
        if (preferred != null && isGamepad(preferred)) {
            pad = preferred
        } else {
            // Keep the gamepad that is already active as long as it is still attached.
            val currentPad = connectedGamepad
            if (currentPad != null) {
                val still = ids.firstOrNull { it == currentPad.id }?.let { InputDevice.getDevice(it) }
                if (still != null && isGamepad(still)) pad = still
            }
        }

        if (pad?.id != connectedGamepad?.id) {
            val old = connectedGamepad
            if (old != null) clearGamepadInputs()
            connectedGamepad = pad
            if (pad != null) applyGamepadMotion()
            onGamepadStateChange?.invoke(pad)
        }
        if (kb?.id != connectedKeyboard?.id) {
            if (connectedKeyboard != null) clearKeyboardInputs()
            connectedKeyboard = kb
            onKeyboardStateChange?.invoke(kb)
        }
        if (mouse?.id != connectedMouse?.id) {
            if (connectedMouse != null) clearMouseInputs()
            connectedMouse = mouse
            if (mouse != null) startMouseTimer()
            onMouseStateChange?.invoke(mouse)
        }
    }

    fun forgetGamepad() {
        if (connectedGamepad != null) {
            clearGamepadInputs()
            connectedGamepad = null
            onGamepadStateChange?.invoke(null)
        }
    }

    // MARK: - Gamepad

    private var gpLX = 0f
    private var gpLY = 0f
    private var gpRX = 0f
    private var gpRY = 0f
    private var gpHatX = 0f
    private var gpHatY = 0f
    private var gpLT = 0f
    private var gpRT = 0f
    private val gpKeys = HashSet<Int>()

    private fun clearGamepadInputs() {
        stopGamepadMotion()
        gpLX = 0f; gpLY = 0f; gpRX = 0f; gpRY = 0f; gpHatX = 0f; gpHatY = 0f; gpLT = 0f; gpRT = 0f
        gpKeys.clear()
        gamepadGyroLastX = 128.0
        gamepadGyroLastY = 128.0
        gamepadGyroInput = PadState()
        gamepadInput = PadState()
        mergeAndEmit()
    }

    private val gamepadMotionListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            processGamepadMotion(event.values[0].toDouble(), event.values[1].toDouble(), event.values[2].toDouble())
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private fun stopGamepadMotion() {
        gamepadSensorManager?.unregisterListener(gamepadMotionListener)
        gamepadSensorManager = null
    }

    /** Starts or stops the gamepad's own motion sensors depending on the setting. */
    private fun applyGamepadMotion() {
        stopGamepadMotion()
        val pad = connectedGamepad ?: return
        var gyro: Sensor? = null
        var manager: SensorManager? = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                manager = pad.sensorManager
                gyro = manager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
            } catch (e: Exception) { /* no sensors on this device */ }
        }
        if (_gamepadGyroEnabled && manager != null && gyro != null) {
            manager.registerListener(gamepadMotionListener, gyro, SensorManager.SENSOR_DELAY_GAME, main)
            gamepadSensorManager = manager
        } else {
            gamepadGyroLastX = 128.0
            gamepadGyroLastY = 128.0
            gamepadGyroInput.lx = 128
            gamepadGyroInput.ly = 128
            mergeAndEmit()
        }
    }

    /**
     * Gamepad gyro -> right stick, "aim" style: the stick follows how fast the controller is turned, so the
     * camera moves while the controller moves and stops when it stops. Uses the same sensitivity, deadzone and
     * smoothing as the phone gyroscope. Android gives no gravity for gamepad sensors, so the simple axis mapping is used.
     */
    private fun processGamepadMotion(wx: Double, wy: Double, @Suppress("UNUSED_PARAMETER") wz: Double) {
        var turn = -wy
        var pitchUp = wx
        if (_gamepadGyroInvertX) turn = -turn
        if (_gamepadGyroInvertY) pitchUp = -pitchUp

        val x = normalizedRate(turn)
        val y = -normalizedRate(pitchUp)
        val targetX = min(255.0, max(1.0, 128 + x * 127))
        val targetY = min(255.0, max(1.0, 128 + y * 127))
        // Same as the phone camera mode: centered at once when the controller stops
        val smoothing = _gyroSteeringSmoothing * 0.3
        gamepadGyroLastX = if (x == 0.0) 128.0 else gamepadGyroLastX * smoothing + targetX * (1 - smoothing)
        gamepadGyroLastY = if (y == 0.0) 128.0 else gamepadGyroLastY * smoothing + targetY * (1 - smoothing)
        gamepadGyroInput.lx = Math.round(gamepadGyroLastX).toInt()
        gamepadGyroInput.ly = Math.round(gamepadGyroLastY).toInt()
        mergeAndEmit()
    }

    /** Rebuilds the gamepad's PadState from the raw axes and held buttons. */
    private fun rebuildGamepad() {
        val s = PadState()

        // Left stick / right stick (Android: +Y is down, which is also the PS4 convention).
        // Xbox sticks rest a few percent off center; without a deadzone that drift would permanently
        // override the on-screen sticks, so the center is cut out and the rest is rescaled.
        val (lx, ly) = stickWithDeadzone(gpLX, gpLY)
        val (rx, ry) = stickWithDeadzone(gpRX, gpRY)
        s.lx = clamp255(128 + (lx * 127).toInt())
        s.ly = clamp255(128 + (ly * 127).toInt())
        s.rx = clamp255(128 + (rx * 127).toInt())
        s.ry = clamp255(128 + (ry * 127).toInt())

        // D-pad (hat axis or D-pad keys)
        if (gpHatY < -0.5f || KeyEvent.KEYCODE_DPAD_UP in gpKeys) s.buttons = s.buttons or Kind.UP.bit
        if (gpHatY > 0.5f || KeyEvent.KEYCODE_DPAD_DOWN in gpKeys) s.buttons = s.buttons or Kind.DOWN.bit
        if (gpHatX < -0.5f || KeyEvent.KEYCODE_DPAD_LEFT in gpKeys) s.buttons = s.buttons or Kind.LEFT.bit
        if (gpHatX > 0.5f || KeyEvent.KEYCODE_DPAD_RIGHT in gpKeys) s.buttons = s.buttons or Kind.RIGHT.bit

        // Face buttons (Android names them like an Xbox pad: A = Cross on a DualShock)
        if (KeyEvent.KEYCODE_BUTTON_A in gpKeys) s.buttons = s.buttons or Kind.CROSS.bit
        if (KeyEvent.KEYCODE_BUTTON_B in gpKeys) s.buttons = s.buttons or Kind.CIRCLE.bit
        if (KeyEvent.KEYCODE_BUTTON_X in gpKeys) s.buttons = s.buttons or Kind.SQUARE.bit
        if (KeyEvent.KEYCODE_BUTTON_Y in gpKeys) s.buttons = s.buttons or Kind.TRIANGLE.bit

        // Shoulders and triggers
        if (KeyEvent.KEYCODE_BUTTON_L1 in gpKeys) s.buttons = s.buttons or Kind.L1.bit
        if (KeyEvent.KEYCODE_BUTTON_R1 in gpKeys) s.buttons = s.buttons or Kind.R1.bit
        val l2Key = KeyEvent.KEYCODE_BUTTON_L2 in gpKeys
        val r2Key = KeyEvent.KEYCODE_BUTTON_R2 in gpKeys
        s.l2 = max((gpLT * 255).toInt(), if (l2Key) 255 else 0)
        s.r2 = max((gpRT * 255).toInt(), if (r2Key) 255 else 0)
        // Xbox triggers are analog only: the digital L2 / R2 bit is set once they are pressed a little
        if (l2Key || s.l2 > TRIGGER_PRESSED) s.buttons = s.buttons or Kind.L2.bit
        if (r2Key || s.r2 > TRIGGER_PRESSED) s.buttons = s.buttons or Kind.R2.bit

        // Stick clicks
        if (KeyEvent.KEYCODE_BUTTON_THUMBL in gpKeys) s.buttons = s.buttons or Kind.L3.bit
        if (KeyEvent.KEYCODE_BUTTON_THUMBR in gpKeys) s.buttons = s.buttons or Kind.R3.bit

        // Menu buttons
        if (KeyEvent.KEYCODE_BUTTON_START in gpKeys) s.buttons = s.buttons or Kind.OPTIONS.bit
        if (KeyEvent.KEYCODE_BUTTON_SELECT in gpKeys) s.buttons = s.buttons or Kind.SHARE.bit
        if (KeyEvent.KEYCODE_BUTTON_MODE in gpKeys) s.buttons = s.buttons or Kind.PS.bit
        // Xbox Series "Share" (capture) button -> touchpad click
        if (KeyEvent.KEYCODE_MEDIA_RECORD in gpKeys) s.buttons = s.buttons or Kind.TOUCHPAD.bit

        gamepadInput = s
        mergeAndEmit()
    }

    private const val STICK_DEADZONE = 0.12f
    private const val TRIGGER_PRESSED = 30

    /** Radial deadzone, the rest of the range is stretched back to 0...1 so the stick does not jump. */
    private fun stickWithDeadzone(x: Float, y: Float): Pair<Float, Float> {
        val len = hypot(x, y)
        if (len <= STICK_DEADZONE) return 0f to 0f
        val k = min(1f, (len - STICK_DEADZONE) / (1f - STICK_DEADZONE)) / len
        return (x * k) to (y * k)
    }

    private val padKeyCodes = setOf(
        KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_BUTTON_B, KeyEvent.KEYCODE_BUTTON_X, KeyEvent.KEYCODE_BUTTON_Y,
        KeyEvent.KEYCODE_BUTTON_L1, KeyEvent.KEYCODE_BUTTON_R1, KeyEvent.KEYCODE_BUTTON_L2, KeyEvent.KEYCODE_BUTTON_R2,
        KeyEvent.KEYCODE_BUTTON_THUMBL, KeyEvent.KEYCODE_BUTTON_THUMBR,
        KeyEvent.KEYCODE_BUTTON_START, KeyEvent.KEYCODE_BUTTON_SELECT, KeyEvent.KEYCODE_BUTTON_MODE,
        KeyEvent.KEYCODE_MEDIA_RECORD,
        KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT,
    )

    private fun adoptGamepad(device: InputDevice?) {
        if (device != null && connectedGamepad == null && isGamepad(device)) refreshDevices()
    }

    // MARK: - Event entry points (called by MainActivity)

    /** Returns true when the event was a gamepad / keyboard event that should be swallowed. */
    fun onKeyEvent(ev: KeyEvent, consume: Boolean): Boolean {
        if (ev.action != KeyEvent.ACTION_DOWN && ev.action != KeyEvent.ACTION_UP) return false
        val src = ev.source
        val padSource = (src and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
            (src and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK
        val fromPad = padSource || KeyEvent.isGamepadButton(ev.keyCode)
        if (fromPad) {
            // Some Xbox pads (older firmware over Bluetooth) send the View button as "Back": that is a gamepad
            // button for us, not a request to leave the app.
            val keyCode = if (padSource && ev.keyCode == KeyEvent.KEYCODE_BACK) KeyEvent.KEYCODE_BUTTON_SELECT else ev.keyCode
            adoptGamepad(ev.device)
            var active = connectedGamepad
            if (active != null && ev.deviceId != active.id) {
                // Pressing a button on another gamepad hands the control to it.
                val d = ev.device
                if (ev.action == KeyEvent.ACTION_DOWN && d != null && isGamepad(d)) {
                    preferredPadId = d.id
                    refreshDevices()
                    active = connectedGamepad
                }
                if (active != null && ev.deviceId != active.id) return false
            }
            if (keyCode !in padKeyCodes) return false
            if (ev.action == KeyEvent.ACTION_DOWN) gpKeys.add(keyCode) else gpKeys.remove(keyCode)
            rebuildGamepad()
            return consume
        }
        if ((src and InputDevice.SOURCE_KEYBOARD) == InputDevice.SOURCE_KEYBOARD) {
            if (connectedKeyboard == null) refreshDevices()
            val code = keyCodeString(ev.keyCode)
            val pressed = ev.action == KeyEvent.ACTION_DOWN
            val capture = keyCapture
            if (capture != null) {
                if (pressed && ev.repeatCount == 0) capture(code)
                return true
            }
            if (pressed && ev.repeatCount > 0) return consume
            processKey(code, pressed)
            return consume
        }
        return false
    }

    /** Joystick axes (sticks, triggers, hat) and wheel scrolling. */
    fun onGenericMotion(ev: MotionEvent, consume: Boolean): Boolean {
        val src = ev.source
        if ((src and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK && ev.action == MotionEvent.ACTION_MOVE) {
            val dev = ev.device ?: return false
            adoptGamepad(dev)
            val active = connectedGamepad
            if (active != null && dev.id != active.id) return false

            fun axis(a: Int): Float {
                val range = dev.getMotionRange(a, src) ?: return 0f
                val v = ev.getAxisValue(a)
                return if (abs(v) <= max(range.flat, 0.05f)) 0f else v
            }
            val hasZ = dev.getMotionRange(MotionEvent.AXIS_Z, src) != null && dev.getMotionRange(MotionEvent.AXIS_RZ, src) != null
            gpLX = axis(MotionEvent.AXIS_X)
            gpLY = axis(MotionEvent.AXIS_Y)
            gpRX = axis(if (hasZ) MotionEvent.AXIS_Z else MotionEvent.AXIS_RX)
            gpRY = axis(if (hasZ) MotionEvent.AXIS_RZ else MotionEvent.AXIS_RY)
            gpHatX = ev.getAxisValue(MotionEvent.AXIS_HAT_X)
            gpHatY = ev.getAxisValue(MotionEvent.AXIS_HAT_Y)
            gpLT = max(axis(MotionEvent.AXIS_LTRIGGER), axis(MotionEvent.AXIS_BRAKE))
            gpRT = max(axis(MotionEvent.AXIS_RTRIGGER), axis(MotionEvent.AXIS_GAS))
            rebuildGamepad()
            return consume
        }
        if ((src and InputDevice.SOURCE_MOUSE) == InputDevice.SOURCE_MOUSE && ev.action == MotionEvent.ACTION_SCROLL) {
            processMouseScroll(ev.getAxisValue(MotionEvent.AXIS_VSCROLL).toDouble())
            return consume
        }
        return false
    }

    /** Relative mouse events delivered while the controller view holds pointer capture. */
    fun onCapturedPointer(ev: MotionEvent) {
        if (connectedMouse == null) refreshDevices()
        when (ev.actionMasked) {
            MotionEvent.ACTION_MOVE, MotionEvent.ACTION_HOVER_MOVE -> {
                val dx = ev.getAxisValue(MotionEvent.AXIS_RELATIVE_X).toDouble()
                val dy = ev.getAxisValue(MotionEvent.AXIS_RELATIVE_Y).toDouble()
                if (dx != 0.0 || dy != 0.0) processMouseMove(dx, dy)
            }
            MotionEvent.ACTION_SCROLL -> processMouseScroll(ev.getAxisValue(MotionEvent.AXIS_VSCROLL).toDouble())
        }
        val state = ev.buttonState
        if (state != mouseButtonsDown || ev.actionMasked == MotionEvent.ACTION_UP || ev.actionMasked == MotionEvent.ACTION_BUTTON_RELEASE) {
            val effective = if (ev.actionMasked == MotionEvent.ACTION_UP) 0 else state
            processMouseButton(MouseButton.LEFT, effective and MotionEvent.BUTTON_PRIMARY != 0)
            processMouseButton(MouseButton.RIGHT, effective and MotionEvent.BUTTON_SECONDARY != 0)
            processMouseButton(MouseButton.MIDDLE, effective and MotionEvent.BUTTON_TERTIARY != 0)
            mouseButtonsDown = effective
        }
    }

    // MARK: - Mouse

    private fun clearMouseInputs() {
        mouseTimerRunning = false
        main.removeCallbacks(mouseTick)
        mouseAccumX = 0.0
        mouseAccumY = 0.0
        mouseButtonsDown = 0
        mouseInputState = PadState()
        mergeAndEmit()
    }

    /**
     * Mouse movement is collected and turned into stick deflection every 1/60 s. When the mouse stops the
     * stick returns to the center right away (before, the last movement stayed on the stick).
     */
    private fun processMouseMove(deltaX: Double, deltaY: Double) {
        mouseAccumX += deltaX
        mouseAccumY += deltaY
    }

    private val mouseTick = object : Runnable {
        override fun run() {
            if (!mouseTimerRunning) return
            mouseTickStep()
            main.postDelayed(this, 16)
        }
    }

    private fun startMouseTimer() {
        if (mouseTimerRunning) return
        mouseTimerRunning = true
        main.removeCallbacks(mouseTick)
        main.postDelayed(mouseTick, 16)
    }

    private fun mouseTickStep() {
        val scale = 0.015 * 127
        fun axis(delta: Double): Int {
            if (abs(delta) <= 0.01) return 128
            // Start above the usual in-game stick deadzone so slow movements are not swallowed
            val magnitude = min(127.0, 14.0 + abs(delta) * scale)
            return Math.round(128.0 + (if (delta < 0) -magnitude else magnitude)).toInt()
        }
        val rx = clamp255(axis(mouseAccumX))
        val ry = clamp255(axis(mouseAccumY))
        mouseAccumX = 0.0
        mouseAccumY = 0.0
        if (rx != mouseInputState.rx || ry != mouseInputState.ry) {
            mouseInputState.rx = rx
            mouseInputState.ry = ry
            mergeAndEmit()
        }
    }

    private enum class MouseButton { LEFT, RIGHT, MIDDLE }

    /** Same in every mode: left = R2 (fire / gas), right = L2 (aim / brake), middle = touchpad. */
    private fun processMouseButton(button: MouseButton, pressed: Boolean) {
        val m = mouseInputState
        when (button) {
            MouseButton.LEFT ->
                if (pressed) { m.buttons = m.buttons or Kind.R2.bit; m.r2 = 255 }
                else { m.buttons = m.buttons and Kind.R2.bit.inv(); m.r2 = 0 }
            MouseButton.RIGHT ->
                if (pressed) { m.buttons = m.buttons or Kind.L2.bit; m.l2 = 255 }
                else { m.buttons = m.buttons and Kind.L2.bit.inv(); m.l2 = 0 }
            MouseButton.MIDDLE ->
                if (pressed) m.buttons = m.buttons or Kind.TOUCHPAD.bit
                else m.buttons = m.buttons and Kind.TOUCHPAD.bit.inv()
        }
        mergeAndEmit()
    }

    private fun processMouseScroll(yValue: Double) {
        // Wheel notch = a short R1 / L1 pulse. Zero values are the wheel settling, not a new notch.
        if (yValue == 0.0) return
        val both = Kind.R1.bit or Kind.L1.bit
        val m = mouseInputState
        m.buttons = m.buttons and both.inv()
        m.buttons = m.buttons or (if (yValue > 0) Kind.R1.bit else Kind.L1.bit)
        scrollClear?.let { main.removeCallbacks(it) }
        val work = Runnable {
            mouseInputState.buttons = mouseInputState.buttons and both.inv()
            mergeAndEmit()
        }
        scrollClear = work
        main.postDelayed(work, 80)
        mergeAndEmit()
    }

    // MARK: - Keyboard

    private fun clearKeyboardInputs() {
        keyboardInput = PadState()
        kbUp = false; kbDown = false; kbLeft = false; kbRight = false
        mappedL2 = 0; mappedR2 = 0
        pressedKinds.clear()
        mergeAndEmit()
    }

    private fun movementDirection(code: String): Int? = when (code) {
        "KeyW" -> 0
        "KeyS" -> 1
        "KeyA" -> 2
        "KeyD" -> 3
        else -> null
    }

    private fun processKey(codeStr: String, pressed: Boolean) {
        // W A S D = left stick (movement), unless switched to D-pad in settings
        if (_keyboardWASDStick) {
            val direction = movementDirection(codeStr)
            if (direction != null) {
                when (direction) {
                    0 -> kbUp = pressed
                    1 -> kbDown = pressed
                    2 -> kbLeft = pressed
                    else -> kbRight = pressed
                }
                updateKeyboardMovement()
                return
            }
        }

        var kind: Kind
        if (pressed) {
            val mapped = keyMapping[codeStr] ?: return
            kind = mapped
            // Vehicle ("Racing") mode: Space is the handbrake (R1) instead of the jump
            if (mouseMode == MouseMode.RACING && codeStr == "Space" && kind == Kind.SQUARE) kind = Kind.R1
            pressedKinds[codeStr] = kind
        } else {
            // Release exactly what this key pressed, even if the mode changed meanwhile
            kind = pressedKinds.remove(codeStr) ?: keyMapping[codeStr] ?: return
        }

        keyboardInput.buttons = if (pressed) keyboardInput.buttons or kind.bit else keyboardInput.buttons and kind.bit.inv()
        if (kind == Kind.L2) mappedL2 = if (pressed) 255 else 0
        if (kind == Kind.R2) mappedR2 = if (pressed) 255 else 0
        updateKeyboardTriggers()
        mergeAndEmit()
    }

    /** Left stick from W A S D. In vehicle mode only A/D steer; W is the gas (R2) and S the brake (L2). */
    private fun updateKeyboardMovement() {
        var x = (if (kbRight) 1.0 else 0.0) - (if (kbLeft) 1.0 else 0.0)
        var y = (if (kbDown) 1.0 else 0.0) - (if (kbUp) 1.0 else 0.0)
        if (mouseMode == MouseMode.RACING) {
            y = 0.0
        } else if (x != 0.0 && y != 0.0) {
            x *= 0.7071
            y *= 0.7071
        }
        keyboardInput.lx = Math.round(128 + x * 127).toInt()
        keyboardInput.ly = Math.round(128 + y * 127).toInt()
        updateKeyboardTriggers()
        mergeAndEmit()
    }

    private fun updateKeyboardTriggers() {
        val racing = mouseMode == MouseMode.RACING
        val r2 = max(mappedR2, if (racing && kbUp) 255 else 0)
        val l2 = max(mappedL2, if (racing && kbDown) 255 else 0)
        keyboardInput.r2 = r2
        keyboardInput.l2 = l2
        keyboardInput.buttons = if (r2 > 0) keyboardInput.buttons or Kind.R2.bit else keyboardInput.buttons and Kind.R2.bit.inv()
        keyboardInput.buttons = if (l2 > 0) keyboardInput.buttons or Kind.L2.bit else keyboardInput.buttons and Kind.L2.bit.inv()
    }

    /** Android key code -> the same string identifiers the iOS app (and the web page) use. */
    fun keyCodeString(keyCode: Int): String = when (keyCode) {
        in KeyEvent.KEYCODE_A..KeyEvent.KEYCODE_Z -> "Key" + ('A' + (keyCode - KeyEvent.KEYCODE_A))
        in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9 -> "Digit" + (keyCode - KeyEvent.KEYCODE_0)
        KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> "Enter"
        KeyEvent.KEYCODE_DEL -> "Backspace"
        KeyEvent.KEYCODE_TAB -> "Tab"
        KeyEvent.KEYCODE_SPACE -> "Space"
        KeyEvent.KEYCODE_MINUS -> "Minus"
        KeyEvent.KEYCODE_EQUALS -> "Equal"
        KeyEvent.KEYCODE_LEFT_BRACKET -> "BracketLeft"
        KeyEvent.KEYCODE_RIGHT_BRACKET -> "BracketRight"
        KeyEvent.KEYCODE_BACKSLASH -> "Backslash"
        KeyEvent.KEYCODE_SEMICOLON -> "Semicolon"
        KeyEvent.KEYCODE_APOSTROPHE -> "Quote"
        KeyEvent.KEYCODE_GRAVE -> "Backquote"
        KeyEvent.KEYCODE_COMMA -> "Comma"
        KeyEvent.KEYCODE_PERIOD -> "Period"
        KeyEvent.KEYCODE_SLASH -> "Slash"
        KeyEvent.KEYCODE_CAPS_LOCK -> "CapsLock"
        in KeyEvent.KEYCODE_F1..KeyEvent.KEYCODE_F12 -> "F" + (keyCode - KeyEvent.KEYCODE_F1 + 1)
        KeyEvent.KEYCODE_CTRL_LEFT -> "ControlLeft"
        KeyEvent.KEYCODE_SHIFT_LEFT -> "ShiftLeft"
        KeyEvent.KEYCODE_ALT_LEFT -> "AltLeft"
        KeyEvent.KEYCODE_META_LEFT -> "MetaLeft"
        KeyEvent.KEYCODE_CTRL_RIGHT -> "ControlRight"
        KeyEvent.KEYCODE_SHIFT_RIGHT -> "ShiftRight"
        KeyEvent.KEYCODE_ALT_RIGHT -> "AltRight"
        KeyEvent.KEYCODE_META_RIGHT -> "MetaRight"
        KeyEvent.KEYCODE_DPAD_LEFT -> "ArrowLeft"
        KeyEvent.KEYCODE_DPAD_RIGHT -> "ArrowRight"
        KeyEvent.KEYCODE_DPAD_DOWN -> "ArrowDown"
        KeyEvent.KEYCODE_DPAD_UP -> "ArrowUp"
        KeyEvent.KEYCODE_ESCAPE -> "Escape"
        else -> "Key_$keyCode"
    }

    // MARK: - Key Mapping

    private fun loadKeyMapping() {
        val text = Prefs.string("keyMapping.v2") ?: return
        try {
            val json = org.json.JSONObject(text)
            for (code in json.keys()) {
                val kind = Kind.fromRaw(json.getString(code)) ?: continue
                keyMapping[code] = kind
            }
        } catch (e: Exception) { /* corrupt value: defaults are applied by init */ }
    }

    fun saveKeyMapping() {
        val json = org.json.JSONObject()
        for ((code, kind) in keyMapping) json.put(code, kind.raw)
        Prefs.putString("keyMapping.v2", json.toString())
    }

    fun setKeyMapping(keyCode: String, kind: Kind?) {
        if (kind != null) keyMapping[keyCode] = kind else keyMapping.remove(keyCode)
        saveKeyMapping()
    }

    fun getKeyMapping(): Map<String, Kind> = LinkedHashMap(keyMapping)

    /**
     * Default layout = GTA V on PC, translated to the PS4 button that does the same thing in the game.
     * W A S D (left stick), mouse (right stick, R2 fire, L2 aim) are handled separately.
     */
    fun setupDefaultKeyMapping() {
        val defaults = listOf(
            "Space" to Kind.SQUARE,       // Jump / dodge   (vehicle mode: handbrake = R1)
            "ShiftLeft" to Kind.CROSS,    // Sprint
            "KeyF" to Kind.TRIANGLE,      // Enter / exit vehicle
            "KeyR" to Kind.CIRCLE,        // Reload / melee
            "KeyQ" to Kind.R1,            // Take cover
            "ControlLeft" to Kind.L3,     // Stealth mode
            "KeyE" to Kind.L3,            // Horn (vehicle)
            "KeyC" to Kind.R3,            // Look behind
            "Tab" to Kind.L1,             // Weapon wheel
            "KeyH" to Kind.RIGHT,         // Headlights / next weapon
            "ArrowUp" to Kind.UP,         // Phone
            "ArrowDown" to Kind.DOWN,
            "ArrowLeft" to Kind.LEFT,
            "ArrowRight" to Kind.RIGHT,
            "AltLeft" to Kind.DOWN,       // Character switch
            "KeyV" to Kind.TOUCHPAD,      // Camera view
            "KeyM" to Kind.TOUCHPAD,      // Interaction menu
            "KeyP" to Kind.OPTIONS,       // Pause
            "Escape" to Kind.OPTIONS,
            "Enter" to Kind.CROSS,        // Menus: accept
            "Backspace" to Kind.CIRCLE,   // Menus: back
            "F12" to Kind.SHARE,
            "F1" to Kind.PS,
        )
        keyMapping.clear()
        for ((code, kind) in defaults) keyMapping[code] = kind
        applyWASDMapping()
        saveKeyMapping()
    }

    // MARK: - Touch input (from ControllerView)

    fun updateTouchInput(state: PadState) {
        touchInput = state.copy()
        mergeAndEmit()
    }

    // MARK: - Merge

    private fun mergeAndEmit() {
        // Start with touch
        val merged = touchInput.copy()

        // Merge gamepad: OR buttons, take analog values if non-centered
        merged.buttons = merged.buttons or gamepadInput.buttons
        if (gamepadInput.lx != 128 || gamepadInput.ly != 128) {
            merged.lx = gamepadInput.lx
            merged.ly = gamepadInput.ly
        }
        if (gamepadInput.rx != 128 || gamepadInput.ry != 128) {
            merged.rx = gamepadInput.rx
            merged.ry = gamepadInput.ry
        }
        merged.l2 = max(merged.l2, gamepadInput.l2)
        merged.r2 = max(merged.r2, gamepadInput.r2)

        // Merge keyboard: OR buttons, W A S D as the left stick
        merged.buttons = merged.buttons or keyboardInput.buttons
        if (keyboardInput.lx != 128 || keyboardInput.ly != 128) {
            merged.lx = keyboardInput.lx
            merged.ly = keyboardInput.ly
        }
        merged.l2 = max(merged.l2, keyboardInput.l2)
        merged.r2 = max(merged.r2, keyboardInput.r2)

        // Merge mouse: OR buttons, take analog (right stick)
        merged.buttons = merged.buttons or mouseInputState.buttons
        if (mouseInputState.rx != 128 || mouseInputState.ry != 128) {
            merged.rx = camX(mouseInputState.rx)
            merged.ry = camY(mouseInputState.ry)
        }
        merged.l2 = max(merged.l2, mouseInputState.l2)
        merged.r2 = max(merged.r2, mouseInputState.r2)

        // Gamepad gyro drives the right stick unless a stick/mouse is being used on that side
        if (gamepadGyroActive) {
            val rightInUse = gamepadInput.rx != 128 || gamepadInput.ry != 128 ||
                touchInput.rx != 128 || touchInput.ry != 128 ||
                mouseInputState.rx != 128 || mouseInputState.ry != 128
            if (!rightInUse) {
                merged.rx = camX(gamepadGyroInput.lx)
                merged.ry = camY(gamepadGyroInput.ly)
            }
        }

        // Gyro acts as one whole stick (X and Y): the one chosen in Settings. As soon as a physical stick,
        // the mouse or the on-screen stick of that same side is used, it takes over, so touch keeps working
        // while gyro is on. The other stick is never affected.
        if (gyroSteeringEnabled) {
            when (_gyroSteeringTarget) {
                GyroTarget.LEFT -> {
                    val inUse = gamepadInput.lx != 128 || gamepadInput.ly != 128 ||
                        touchInput.lx != 128 || touchInput.ly != 128 ||
                        keyboardInput.lx != 128 || keyboardInput.ly != 128
                    if (!inUse) {
                        merged.lx = gyroSteeringInput.lx
                        merged.ly = gyroSteeringInput.ly
                    }
                }
                GyroTarget.RIGHT -> {
                    // The gamepad's own gyro already owns the right stick when it is on
                    val inUse = gamepadGyroActive ||
                        gamepadInput.rx != 128 || gamepadInput.ry != 128 ||
                        touchInput.rx != 128 || touchInput.ry != 128 ||
                        mouseInputState.rx != 128 || mouseInputState.ry != 128
                    if (!inUse) {
                        merged.rx = camX(gyroSteeringInput.lx)
                        merged.ry = camY(gyroSteeringInput.ly)
                    }
                }
            }
        }

        // Touch camera (swipe to look): its deflection is summed with whatever else drives the right stick
        if (swipeRX != 128 || swipeRY != 128) {
            merged.rx = clamp255(merged.rx + (camX(swipeRX) - 128))
            merged.ry = clamp255(merged.ry + (camY(swipeRY) - 128))
        }

        // The GYRO on-screen button only toggles gyro locally. It is not a PS4 button, and sending its
        // custom bit made the PS4 side answer with an error notice.
        merged.buttons = merged.buttons and Kind.GYRO_TOGGLE.bit.inv()

        onMergedInput?.invoke(merged)
    }

    private fun clamp255(v: Int): Int = min(max(v, 0), 255)

    /** Camera inversion applies only to sources that aim the camera (gyro, mouse). The on-screen stick and a
     *  physical gamepad stick are passed through untouched, so "up" is always up. */
    private fun camX(v: Int): Int = if (_cameraInvertX) clamp255(256 - v) else v
    private fun camY(v: Int): Int = if (_cameraInvertY) clamp255(256 - v) else v

    // MARK: - Input test screen

    fun gamepadTestLines(): List<String> {
        val pad = connectedGamepad ?: return listOf(tr("Геймпад не подключен", "No gamepad connected"))
        val pressed = ArrayList<String>()
        fun add(name: String, on: Boolean) { if (on) pressed.add(name) }
        add("A", KeyEvent.KEYCODE_BUTTON_A in gpKeys)
        add("B", KeyEvent.KEYCODE_BUTTON_B in gpKeys)
        add("X", KeyEvent.KEYCODE_BUTTON_X in gpKeys)
        add("Y", KeyEvent.KEYCODE_BUTTON_Y in gpKeys)
        add("LB", KeyEvent.KEYCODE_BUTTON_L1 in gpKeys)
        add("RB", KeyEvent.KEYCODE_BUTTON_R1 in gpKeys)
        add("LT", gpLT > 0.1f || KeyEvent.KEYCODE_BUTTON_L2 in gpKeys)
        add("RT", gpRT > 0.1f || KeyEvent.KEYCODE_BUTTON_R2 in gpKeys)
        add("Up", gpHatY < -0.5f || KeyEvent.KEYCODE_DPAD_UP in gpKeys)
        add("Down", gpHatY > 0.5f || KeyEvent.KEYCODE_DPAD_DOWN in gpKeys)
        add("Left", gpHatX < -0.5f || KeyEvent.KEYCODE_DPAD_LEFT in gpKeys)
        add("Right", gpHatX > 0.5f || KeyEvent.KEYCODE_DPAD_RIGHT in gpKeys)
        add("L3", KeyEvent.KEYCODE_BUTTON_THUMBL in gpKeys)
        add("R3", KeyEvent.KEYCODE_BUTTON_THUMBR in gpKeys)
        add("Home", KeyEvent.KEYCODE_BUTTON_MODE in gpKeys)
        add("Menu", KeyEvent.KEYCODE_BUTTON_START in gpKeys)
        add("View", KeyEvent.KEYCODE_BUTTON_SELECT in gpKeys)
        add("Share", KeyEvent.KEYCODE_MEDIA_RECORD in gpKeys)
        return listOf(
            pad.name,
            "",
            "LX: $gpLX  LY: $gpLY",
            "RX: $gpRX  RY: $gpRY",
            "L2: $gpLT  R2: $gpRT",
            "Buttons: ${pressed.joinToString(", ")}",
        )
    }

    fun keyboardTestLines(): List<String> {
        val kb = connectedKeyboard ?: return listOf(tr("Клавиатура не подключена", "No keyboard connected"))
        return listOf(
            kb.name,
            "",
            tr("Нажмите клавиши для теста", "Press keys to test"),
            tr("Настройка клавиш в меню Клавиатура", "Configure keys in Keyboard menu"),
        )
    }

    fun mouseTestLines(): List<String> {
        val mouse = connectedMouse ?: return listOf(tr("Мышь не подключена", "No mouse connected"))
        val input = mouseInputState
        return listOf(
            mouse.name,
            "",
            tr("Режим", "Mode") + ": " + mouseMode.title,
            "",
            tr("Правый стик", "Right stick") + " (RX,RY): ${input.rx}, ${input.ry}",
            "L2: ${input.l2}  R2: ${input.r2}",
            tr("Кнопки", "Buttons") + ": " + Integer.toHexString(input.buttons),
            "",
            "L: ${if (mouseButtonsDown and MotionEvent.BUTTON_PRIMARY != 0) "●" else "○"}",
            "R: ${if (mouseButtonsDown and MotionEvent.BUTTON_SECONDARY != 0) "●" else "○"}",
            "M: ${if (mouseButtonsDown and MotionEvent.BUTTON_TERTIARY != 0) "●" else "○"}",
        )
    }
}
