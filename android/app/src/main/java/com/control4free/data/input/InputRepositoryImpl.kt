package com.control4free.data.input

import android.content.Context
import android.hardware.input.InputManager
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import com.control4free.domain.model.Kind
import com.control4free.domain.model.PadState
import com.control4free.domain.repository.InputRepository
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.util.concurrent.ConcurrentHashMap

/**
 * InputRepository implementation that merges multiple input sources:
 * - Touch (from ControllerView)
 * - Bluetooth Gamepad (GameController API)
 * - Keyboard (KeyEvent)
 * - Mouse (MotionEvent)
 * - Gyro steering (SensorManager)
 * Matches iOS InputManager.swift logic.
 */
class InputRepositoryImpl(
    private val context: Context,
    private val json: Json = Json { ignoreUnknownKeys = true }
) : InputRepository {

    // Touch input (from ControllerView)
    private val _touchInput = MutableStateFlow(PadState())
    private var touchInput = PadState()
        set(value) {
            field = value
            _touchInput.value = value
        }

    // Gamepad input
    private val _gamepadInput = MutableStateFlow(PadState())
    private var gamepadInput = PadState()
        set(value) {
            field = value
            _gamepadInput.value = value
        }

    // Keyboard input
    private val _keyboardInput = MutableStateFlow(PadState())
    private var keyboardInput = PadState()
        set(value) {
            field = value
            _keyboardInput.value = value
        }

    // Mouse input
    private val _mouseInput = MutableStateFlow(PadState())
    private var mouseInput = PadState()
        set(value) {
            field = value
            _mouseInput.value = value
        }

    // Gyro steering input
    private val _gyroInput = MutableStateFlow(PadState())
    private var gyroInput = PadState()
        set(value) {
            field = value
            _gyroInput.value = value
        }

    // Connected devices
    private val _connectedGamepad = MutableStateFlow<String?>(null)
    override val connectedGamepad = _connectedGamepad.asStateFlow()

    private val _connectedKeyboard = MutableStateFlow(false)
    override val connectedKeyboard = _connectedKeyboard.asStateFlow()

    private val _connectedMouse = MutableStateFlow(false)
    override val connectedMouse = _connectedMouse.asStateFlow()

    // Gyro steering settings
    private val _gyroEnabled = MutableStateFlow(false)
    override val gyroSteeringEnabled = _gyroEnabled.asStateFlow()

    private var gyroSensitivity = 1.0
    private var gyroDeadzone = 0.05
    private var gyroSmoothing = 0.85
    private var gyroZeroRoll = 0.0
    private var gyroLastLX = 128.0
    private var sensorJob: Job? = null

    // Key mapping
    private val _keyMapping = MutableStateFlow<Map<String, Kind>>(emptyMap())
    override val keyMapping: Flow<Map<String, Kind>> = _keyMapping.asStateFlow()
    private var _keyMappingMap = mutableMapOf<String, Kind>()

    // Mouse mode
    private val _mouseMode = MutableStateFlow(InputRepository.MouseMode.SHOOTER)
    override val mouseMode = _mouseMode.asStateFlow()

    // Merged output - use nested combines (max 5 flows per combine)
    private val mergedInputBase = combine(
        _touchInput, _gamepadInput, _keyboardInput, _mouseInput, _gyroInput
    ) { touch, gamepad, keyboard, mouse, gyro ->
        Pair(touch, gamepad) to Pair(keyboard, Pair(mouse, gyro))
    }

    override val mergedInput: Flow<PadState> = combine(
        mergedInputBase, _gyroEnabled
    ) { combined, gyroEnabled ->
        val touch = combined.first.first
        val gamepad = combined.first.second
        val keyboard = combined.second.first
        val mouse = combined.second.second.first
        val gyro = combined.second.second.second
        mergeInputs(touch, gamepad, keyboard, mouse, gyro, gyroEnabled)
    }.stateIn(
        scope = CoroutineScope(Dispatchers.Main),
        started = SharingStarted.WhileSubscribed(),
        initialValue = PadState()
    )

    private val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())

    init {
        loadSettings()
        setupGamepadListener()
        setupGyroSteering()
    }

    // MARK: - Public API

    override fun updateTouchInput(state: PadState) {
        touchInput = state
    }

    override fun forgetGamepad() {
        // Gamepad handling would need InputDevice listener
        _connectedGamepad.value = null
        gamepadInput = PadState()
    }

    override suspend fun setKeyMapping(keyCode: String, kind: Kind?) {
        if (kind != null) _keyMappingMap[keyCode] = kind else _keyMappingMap.remove(keyCode)
        _keyMapping.value = _keyMappingMap.toMap()
        saveKeyMapping()
    }

    override suspend fun resetKeyMapping() {
        _keyMappingMap.clear()
        setupDefaultKeyMapping()
        _keyMapping.value = _keyMappingMap.toMap()
        saveKeyMapping()
    }

    override suspend fun setGyroSteeringEnabled(enabled: Boolean) {
        _gyroEnabled.value = enabled
        if (enabled) startGyroSteering() else stopGyroSteering()
        saveGyroSettings()
    }

    override suspend fun setGyroSteeringSensitivity(value: Double) {
        gyroSensitivity = value.coerceIn(0.1, 3.0)
        saveGyroSettings()
    }

    override suspend fun setGyroSteeringDeadzone(value: Double) {
        gyroDeadzone = value.coerceIn(0.0, 0.3)
        saveGyroSettings()
    }

    override suspend fun setGyroSteeringSmoothing(value: Double) {
        gyroSmoothing = value.coerceIn(0.0, 0.99)
        saveGyroSettings()
    }

    override suspend fun calibrateGyroSteeringZero() {
        // Would read from sensor manager in real implementation
        // For now just save current as zero
        saveGyroSettings()
    }

    override suspend fun setMouseMode(mode: InputRepository.MouseMode) {
        _mouseMode.value = mode
        saveMouseMode()
    }

    // MARK: - Input Processing

    fun onKeyEvent(event: KeyEvent): Boolean {
        if (event.action != KeyEvent.ACTION_DOWN && event.action != KeyEvent.ACTION_UP) return false
        val pressed = event.action == KeyEvent.ACTION_DOWN
        val keyCode = keyCodeToString(event.keyCode)
        _keyMappingMap[keyCode]?.let { kind ->
            if (pressed) {
                keyboardInput = keyboardInput.copy(
                    buttons = keyboardInput.buttons or kind.bit,
                    l2 = if (kind == Kind.L2) 255 else keyboardInput.l2,
                    r2 = if (kind == Kind.R2) 255 else keyboardInput.r2
                )
            } else {
                keyboardInput = keyboardInput.copy(
                    buttons = keyboardInput.buttons and kind.bit.inv(),
                    l2 = if (kind == Kind.L2) 0 else keyboardInput.l2,
                    r2 = if (kind == Kind.R2) 0 else keyboardInput.r2
                )
            }
        }
        return _keyMappingMap.containsKey(keyCode)
    }

    fun onMotionEvent(event: MotionEvent): Boolean {
        // Handle mouse movement for right stick
        if (event.source and InputDevice.SOURCE_MOUSE != 0) {
            _connectedMouse.value = true
            if (event.action == MotionEvent.ACTION_MOVE) {
                val scale = 0.015
                val dx = (event.x * scale * 127).toInt()
                val dy = (event.y * scale * 127).toInt()
                mouseInput = mouseInput.copy(
                    rx = (128 + dx).coerceIn(0, 255),
                    ry = (128 + dy).coerceIn(0, 255)
                )
            }
            return true
        }
        return false
    }

    fun onGenericMotionEvent(event: MotionEvent): Boolean {
        // Handle gamepad axes
        if (event.source and InputDevice.SOURCE_GAMEPAD != 0 ||
            event.source and InputDevice.SOURCE_JOYSTICK != 0) {
            processGamepadMotion(event)
            return true
        }
        return false
    }

    fun onGamepadButtonEvent(event: KeyEvent): Boolean {
        if (event.source and InputDevice.SOURCE_GAMEPAD != 0) {
            processGamepadButton(event)
            return true
        }
        return false
    }

    // MARK: - Gamepad Processing

    private fun setupGamepadListener() {
        val inputManager = context.getSystemService(Context.INPUT_SERVICE) as InputManager
        inputManager.registerInputDeviceListener(object : InputManager.InputDeviceListener {
            override fun onInputDeviceAdded(deviceId: Int) {
                val device = InputDevice.getDevice(deviceId)
                if (isGamepad(device)) {
                    _connectedGamepad.value = device?.name
                    _connectedKeyboard.value = (device?.sources ?: 0) and InputDevice.SOURCE_KEYBOARD != 0
                }
            }
            override fun onInputDeviceRemoved(deviceId: Int) {
                _connectedGamepad.value = null
            }
            override fun onInputDeviceChanged(deviceId: Int) {}
        }, null)

        // Check existing devices
        InputDevice.getDeviceIds().forEach { id ->
            val device = InputDevice.getDevice(id)
            if (isGamepad(device)) {
                _connectedGamepad.value = device?.name
            }
        }
    }

    private fun isGamepad(device: InputDevice?): Boolean {
        return device?.sources?.let { sources ->
            (sources and InputDevice.SOURCE_GAMEPAD != 0) ||
            (sources and InputDevice.SOURCE_JOYSTICK != 0) ||
            (sources and InputDevice.SOURCE_DPAD != 0)
        } ?: false
    }

    private fun processGamepadMotion(event: MotionEvent) {
        val device = event.device

        var s = PadState()
        var changed = false

        // Left stick
        val lx = event.getAxisValue(MotionEvent.AXIS_X)
        val ly = event.getAxisValue(MotionEvent.AXIS_Y)
        if (lx != 0f || ly != 0f) {
            s = s.copy(lx = (128 + lx * 127).toInt().coerceIn(0, 255),
                       ly = (128 + ly * 127).toInt().coerceIn(0, 255))
            changed = true
        }

        // Right stick
        val rx = event.getAxisValue(MotionEvent.AXIS_Z)
        val ry = event.getAxisValue(MotionEvent.AXIS_RZ)
        if (rx != 0f || ry != 0f) {
            s = s.copy(rx = (128 + rx * 127).toInt().coerceIn(0, 255),
                       ry = (128 + ry * 127).toInt().coerceIn(0, 255))
            changed = true
        }

        // Triggers
        val l2 = event.getAxisValue(MotionEvent.AXIS_LTRIGGER)
        val r2 = event.getAxisValue(MotionEvent.AXIS_RTRIGGER)
        if (l2 > 0) { s = s.copy(l2 = (l2 * 255).toInt().coerceIn(0, 255)); changed = true }
        if (r2 > 0) { s = s.copy(r2 = (r2 * 255).toInt().coerceIn(0, 255)); changed = true }

        if (changed) gamepadInput = s
    }

    private fun processGamepadButton(event: KeyEvent) {
        val pressed = event.action == KeyEvent.ACTION_DOWN
        var buttons = gamepadInput.buttons
        val keyCode = event.keyCode

        when (keyCode) {
            KeyEvent.KEYCODE_BUTTON_A -> buttons = setBit(buttons, Kind.CROSS.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_B -> buttons = setBit(buttons, Kind.CIRCLE.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_X -> buttons = setBit(buttons, Kind.SQUARE.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_Y -> buttons = setBit(buttons, Kind.TRIANGLE.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_L1 -> buttons = setBit(buttons, Kind.L1.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_R1 -> buttons = setBit(buttons, Kind.R1.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_L2 -> buttons = setBit(buttons, Kind.L2.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_R2 -> buttons = setBit(buttons, Kind.R2.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_THUMBL -> buttons = setBit(buttons, Kind.L3.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_THUMBR -> buttons = setBit(buttons, Kind.R3.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_START -> buttons = setBit(buttons, Kind.OPTIONS.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_SELECT -> buttons = setBit(buttons, Kind.SHARE.bit, pressed)
            KeyEvent.KEYCODE_BUTTON_MODE -> buttons = setBit(buttons, Kind.PS.bit, pressed)
            KeyEvent.KEYCODE_DPAD_UP -> buttons = setBit(buttons, Kind.UP.bit, pressed)
            KeyEvent.KEYCODE_DPAD_DOWN -> buttons = setBit(buttons, Kind.DOWN.bit, pressed)
            KeyEvent.KEYCODE_DPAD_LEFT -> buttons = setBit(buttons, Kind.LEFT.bit, pressed)
            KeyEvent.KEYCODE_DPAD_RIGHT -> buttons = setBit(buttons, Kind.RIGHT.bit, pressed)
        }

        gamepadInput = gamepadInput.copy(buttons = buttons)
    }

    private fun setBit(value: Int, bit: Int, enabled: Boolean): Int {
        return if (enabled) value or bit else value and bit.inv()
    }

    // MARK: - Gyro Steering

    private fun setupGyroSteering() {
        // Load saved settings
        val prefs = context.getSharedPreferences("gyro", Context.MODE_PRIVATE)
        gyroSensitivity = prefs.getFloat("sensitivity", 1.0f).toDouble()
        gyroDeadzone = prefs.getFloat("deadzone", 0.05f).toDouble()
        gyroSmoothing = prefs.getFloat("smoothing", 0.85f).toDouble()
        gyroZeroRoll = prefs.getFloat("zeroRoll", 0.0f).toDouble()
        _gyroEnabled.value = prefs.getBoolean("enabled", false)
        if (_gyroEnabled.value) startGyroSteering()
    }

    private fun saveGyroSettings() {
        val prefs = context.getSharedPreferences("gyro", Context.MODE_PRIVATE).edit()
            .putFloat("sensitivity", gyroSensitivity.toFloat())
            .putFloat("deadzone", gyroDeadzone.toFloat())
            .putFloat("smoothing", gyroSmoothing.toFloat())
            .putFloat("zeroRoll", gyroZeroRoll.toFloat())
            .putBoolean("enabled", _gyroEnabled.value)
            .apply()
    }

    private fun startGyroSteering() {
        sensorJob?.cancel()
        sensorJob = scope.launch(Dispatchers.Default) {
            // In a real implementation, use SensorManager with TYPE_GAME_ROTATION_VECTOR
            // For now, simulate with a placeholder
            while (isActive) {
                delay(16) // 60 Hz
                // processGyroSteering would go here
            }
        }
    }

    private fun stopGyroSteering() {
        sensorJob?.cancel()
        gyroInput = gyroInput.copy(lx = 128)
    }

    // MARK: - Merge Logic (matches iOS InputManager.mergeAndEmit)

    private fun mergeInputs(
        touch: PadState,
        gamepad: PadState,
        keyboard: PadState,
        mouse: PadState,
        gyro: PadState,
        gyroEnabled: Boolean
    ): PadState {
        var merged = touch

        // OR buttons from all sources
        merged = merged.copy(buttons = merged.buttons or gamepad.buttons or keyboard.buttons or mouse.buttons)

        // Analog sticks: take non-centered values (priority: gamepad > mouse > touch)
        if (gamepad.lx != 128 || gamepad.ly != 128) {
            merged = merged.copy(lx = gamepad.lx, ly = gamepad.ly)
        }
        if (gamepad.rx != 128 || gamepad.ry != 128) {
            merged = merged.copy(rx = gamepad.rx, ry = gamepad.ry)
        }
        if (mouse.rx != 128 || mouse.ry != 128) {
            merged = merged.copy(rx = mouse.rx, ry = mouse.ry)
        }

        // Triggers: max of all sources
        merged = merged.copy(
            l2 = maxOf(merged.l2, gamepad.l2, keyboard.l2, mouse.l2),
            r2 = maxOf(merged.r2, gamepad.r2, keyboard.r2, mouse.r2)
        )

        // Gyro steering overrides left stick X
        if (gyroEnabled && gyro.lx != 128) {
            merged = merged.copy(lx = gyro.lx)
        }

        return merged
    }

    // MARK: - Key Mapping

    private fun loadSettings() {
        val prefs = context.getSharedPreferences("input", Context.MODE_PRIVATE)
        val jsonStr = prefs.getString("keymapping", "{}") ?: "{}"
        try {
            _keyMappingMap = json.decodeFromString(jsonStr) ?: mutableMapOf()
        } catch (e: Exception) {
            _keyMappingMap = mutableMapOf()
        }
        if (_keyMappingMap.isEmpty()) setupDefaultKeyMapping()
        _keyMapping.value = _keyMappingMap.toMap()

        _mouseMode.value = InputRepository.MouseMode.valueOf(
            prefs.getString("mouseMode", "SHOOTER") ?: "SHOOTER"
        )
    }

    private fun saveKeyMapping() {
        context.getSharedPreferences("input", Context.MODE_PRIVATE).edit()
            .putString("keymapping", json.encodeToString(_keyMappingMap))
            .apply()
    }

    private fun saveMouseMode() {
        context.getSharedPreferences("input", Context.MODE_PRIVATE).edit()
            .putString("mouseMode", _mouseMode.value.name)
            .apply()
    }

    private fun setupDefaultKeyMapping() {
        val defaults = mapOf(
            // Movement
            "KEYCODE_W" to Kind.UP, "KEYCODE_A" to Kind.LEFT,
            "KEYCODE_S" to Kind.DOWN, "KEYCODE_D" to Kind.RIGHT,
            "KEYCODE_DPAD_UP" to Kind.UP, "KEYCODE_DPAD_LEFT" to Kind.LEFT,
            "KEYCODE_DPAD_DOWN" to Kind.DOWN, "KEYCODE_DPAD_RIGHT" to Kind.RIGHT,
            // Face buttons
            "KEYCODE_SPACE" to Kind.CROSS, "KEYCODE_Q" to Kind.TRIANGLE,
            "KEYCODE_E" to Kind.CIRCLE, "KEYCODE_R" to Kind.SQUARE,
            // Triggers
            "KEYCODE_SHIFT_LEFT" to Kind.L1, "KEYCODE_SHIFT_RIGHT" to Kind.R1,
            "KEYCODE_CTRL_LEFT" to Kind.L2, "KEYCODE_CTRL_RIGHT" to Kind.R2,
            // Menu
            "KEYCODE_ENTER" to Kind.OPTIONS, "KEYCODE_ESCAPE" to Kind.SHARE,
            "KEYCODE_TAB" to Kind.PS,
            // Touchpad
            "KEYCODE_F" to Kind.TOUCHPAD
        )
        _keyMappingMap.putAll(defaults)
    }

    private fun keyCodeToString(keyCode: Int): String {
        return when (keyCode) {
            KeyEvent.KEYCODE_A -> "KEYCODE_A"; KeyEvent.KEYCODE_B -> "KEYCODE_B"
            KeyEvent.KEYCODE_C -> "KEYCODE_C"; KeyEvent.KEYCODE_D -> "KEYCODE_D"
            KeyEvent.KEYCODE_E -> "KEYCODE_E"; KeyEvent.KEYCODE_F -> "KEYCODE_F"
            KeyEvent.KEYCODE_G -> "KEYCODE_G"; KeyEvent.KEYCODE_H -> "KEYCODE_H"
            KeyEvent.KEYCODE_I -> "KEYCODE_I"; KeyEvent.KEYCODE_J -> "KEYCODE_J"
            KeyEvent.KEYCODE_K -> "KEYCODE_K"; KeyEvent.KEYCODE_L -> "KEYCODE_L"
            KeyEvent.KEYCODE_M -> "KEYCODE_M"; KeyEvent.KEYCODE_N -> "KEYCODE_N"
            KeyEvent.KEYCODE_O -> "KEYCODE_O"; KeyEvent.KEYCODE_P -> "KEYCODE_P"
            KeyEvent.KEYCODE_Q -> "KEYCODE_Q"; KeyEvent.KEYCODE_R -> "KEYCODE_R"
            KeyEvent.KEYCODE_S -> "KEYCODE_S"; KeyEvent.KEYCODE_T -> "KEYCODE_T"
            KeyEvent.KEYCODE_U -> "KEYCODE_U"; KeyEvent.KEYCODE_V -> "KEYCODE_V"
            KeyEvent.KEYCODE_W -> "KEYCODE_W"; KeyEvent.KEYCODE_X -> "KEYCODE_X"
            KeyEvent.KEYCODE_Y -> "KEYCODE_Y"; KeyEvent.KEYCODE_Z -> "KEYCODE_Z"
            KeyEvent.KEYCODE_0 -> "KEYCODE_0"; KeyEvent.KEYCODE_1 -> "KEYCODE_1"
            KeyEvent.KEYCODE_2 -> "KEYCODE_2"; KeyEvent.KEYCODE_3 -> "KEYCODE_3"
            KeyEvent.KEYCODE_4 -> "KEYCODE_4"; KeyEvent.KEYCODE_5 -> "KEYCODE_5"
            KeyEvent.KEYCODE_6 -> "KEYCODE_6"; KeyEvent.KEYCODE_7 -> "KEYCODE_7"
            KeyEvent.KEYCODE_8 -> "KEYCODE_8"; KeyEvent.KEYCODE_9 -> "KEYCODE_9"
            KeyEvent.KEYCODE_SPACE -> "KEYCODE_SPACE"; KeyEvent.KEYCODE_ENTER -> "KEYCODE_ENTER"
            KeyEvent.KEYCODE_ESCAPE -> "KEYCODE_ESCAPE"; KeyEvent.KEYCODE_TAB -> "KEYCODE_TAB"
            KeyEvent.KEYCODE_SHIFT_LEFT -> "KEYCODE_SHIFT_LEFT"; KeyEvent.KEYCODE_SHIFT_RIGHT -> "KEYCODE_SHIFT_RIGHT"
            KeyEvent.KEYCODE_CTRL_LEFT -> "KEYCODE_CTRL_LEFT"; KeyEvent.KEYCODE_CTRL_RIGHT -> "KEYCODE_CTRL_RIGHT"
            KeyEvent.KEYCODE_ALT_LEFT -> "KEYCODE_ALT_LEFT"; KeyEvent.KEYCODE_ALT_RIGHT -> "KEYCODE_ALT_RIGHT"
            KeyEvent.KEYCODE_META_LEFT -> "KEYCODE_META_LEFT"; KeyEvent.KEYCODE_META_RIGHT -> "KEYCODE_META_RIGHT"
            KeyEvent.KEYCODE_DPAD_UP -> "KEYCODE_DPAD_UP"; KeyEvent.KEYCODE_DPAD_DOWN -> "KEYCODE_DPAD_DOWN"
            KeyEvent.KEYCODE_DPAD_LEFT -> "KEYCODE_DPAD_LEFT"; KeyEvent.KEYCODE_DPAD_RIGHT -> "KEYCODE_DPAD_RIGHT"
            KeyEvent.KEYCODE_F1 -> "KEYCODE_F1"; KeyEvent.KEYCODE_F2 -> "KEYCODE_F2"
            KeyEvent.KEYCODE_F3 -> "KEYCODE_F3"; KeyEvent.KEYCODE_F4 -> "KEYCODE_F4"
            KeyEvent.KEYCODE_F5 -> "KEYCODE_F5"; KeyEvent.KEYCODE_F6 -> "KEYCODE_F6"
            KeyEvent.KEYCODE_F7 -> "KEYCODE_F7"; KeyEvent.KEYCODE_F8 -> "KEYCODE_F8"
            KeyEvent.KEYCODE_F9 -> "KEYCODE_F9"; KeyEvent.KEYCODE_F10 -> "KEYCODE_F10"
            KeyEvent.KEYCODE_F11 -> "KEYCODE_F11"; KeyEvent.KEYCODE_F12 -> "KEYCODE_F12"
            KeyEvent.KEYCODE_DEL -> "KEYCODE_DEL"
            KeyEvent.KEYCODE_MINUS -> "KEYCODE_MINUS"; KeyEvent.KEYCODE_EQUALS -> "KEYCODE_EQUALS"
            KeyEvent.KEYCODE_LEFT_BRACKET -> "KEYCODE_LEFT_BRACKET"
            KeyEvent.KEYCODE_RIGHT_BRACKET -> "KEYCODE_RIGHT_BRACKET"
            KeyEvent.KEYCODE_BACKSLASH -> "KEYCODE_BACKSLASH"
            KeyEvent.KEYCODE_SEMICOLON -> "KEYCODE_SEMICOLON"
            KeyEvent.KEYCODE_APOSTROPHE -> "KEYCODE_APOSTROPHE"
            KeyEvent.KEYCODE_GRAVE -> "KEYCODE_GRAVE"
            KeyEvent.KEYCODE_COMMA -> "KEYCODE_COMMA"
            KeyEvent.KEYCODE_PERIOD -> "KEYCODE_PERIOD"
            KeyEvent.KEYCODE_SLASH -> "KEYCODE_SLASH"
            KeyEvent.KEYCODE_CAPS_LOCK -> "KEYCODE_CAPS_LOCK"
            else -> "KEYCODE_$keyCode"
        }
    }
}