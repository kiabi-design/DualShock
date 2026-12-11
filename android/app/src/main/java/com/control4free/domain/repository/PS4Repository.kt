package com.control4free.domain.repository

import com.control4free.domain.model.ClientState
import com.control4free.domain.model.ElementLayout
import com.control4free.domain.model.Kind
import com.control4free.domain.model.PadInfo
import com.control4free.domain.model.PadState
import com.control4free.domain.model.RPCError
import kotlinx.coroutines.flow.Flow

/**
 * Repository interface for PS4 WebRTC communication.
 * All callbacks are exposed as Flows for reactive UI.
 */
interface PS4Repository {

    // Connection state
    val state: Flow<ClientState>
    val pads: Flow<List<PadInfo>>
    val rtt: Flow<Int>
    val notice: Flow<String>
    val padLost: Flow<Unit>

    // Rumble callback
    val rumble: Flow<RumbleEvent>

    data class RumbleEvent(val pad: Int, val large: Int, val small: Int)

    // Actions
    suspend fun connect(host: String): Result<Unit>
    suspend fun disconnect(): Result<Unit>
    suspend fun testConnection(host: String): Result<String>
    suspend fun claimPad(padIndex: Int): Result<Unit>
    suspend fun leavePad(padIndex: Int): Result<Unit>
    fun setInput(state: PadState)
}

/**
 * Repository for discovering PS4 on local network.
 */
interface DiscoveryRepository {
    suspend fun scan(): Result<String>  // returns "ip:port" or null
}

/**
 * Repository for persistent layout storage.
 */
interface LayoutRepository {
    val layout: Flow<Map<Kind, ElementLayout>>
    suspend fun save(layout: Map<Kind, ElementLayout>)
    suspend fun reset()
}

/**
 * Repository for input device management (gamepad, keyboard, mouse, gyro).
 */
interface InputRepository {
    val mergedInput: Flow<PadState>
    val connectedGamepad: Flow<String?>
    val connectedKeyboard: Flow<Boolean>
    val connectedMouse: Flow<Boolean>
    val gyroSteeringEnabled: Flow<Boolean>

    // Gamepad
    fun forgetGamepad()

    // Keyboard mapping
    val keyMapping: Flow<Map<String, Kind>>
    suspend fun setKeyMapping(keyCode: String, kind: Kind?)
    suspend fun resetKeyMapping()

    // Gyro steering
    suspend fun setGyroSteeringEnabled(enabled: Boolean)
    suspend fun setGyroSteeringSensitivity(value: Double)
    suspend fun setGyroSteeringDeadzone(value: Double)
    suspend fun setGyroSteeringSmoothing(value: Double)
    suspend fun calibrateGyroSteeringZero()

    // Mouse mode
    enum class MouseMode { SHOOTER, RACING }
    val mouseMode: Flow<MouseMode>
    suspend fun setMouseMode(mode: MouseMode)

    // Touch input (from ControllerView)
    fun updateTouchInput(state: PadState)
}

/**
 * Repository for haptics/vibration.
 */
interface HapticsRepository {
    fun tick()  // light tap feedback
    fun rumble(large: Int, small: Int)
    fun stop()
}

/**
 * Repository for QR code operations.
 */
interface QRRepository {
    suspend fun scan(): Result<String>  // returns URL string
    fun generateQRCode(url: String): Result<android.graphics.Bitmap>
}

/**
 * Repository for app preferences.
 */
interface PreferencesRepository {
    val host: Flow<String>
    suspend fun setHost(host: String)

    val tapHapticsEnabled: Flow<Boolean>
    suspend fun setTapHapticsEnabled(enabled: Boolean)

    val globalOpacity: Flow<Float>
    suspend fun setGlobalOpacity(opacity: Float)

    val appLanguage: Flow<String?>  // null = system, "ru", "en"
    suspend fun setAppLanguage(lang: String?)
}