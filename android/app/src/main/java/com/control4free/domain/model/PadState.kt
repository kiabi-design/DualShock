package com.control4free.domain.model

import androidx.compose.ui.geometry.Size
import kotlinx.serialization.Serializable

/**
 * Complete state of one virtual DualShock 4, matching the PS4 service protocol.
 * Coordinates and ranges match the iOS implementation exactly.
 */
@Serializable
data class PadState(
    val buttons: Int = 0,
    val lx: Int = 128,
    val ly: Int = 128,
    val rx: Int = 128,
    val ry: Int = 128,
    val l2: Int = 0,
    val r2: Int = 0,
    val touches: List<Touch> = emptyList()
) {
    @Serializable
    data class Touch(
        val id: Int,
        val x: Int,   // 0...1919
        val y: Int    // 0...941
    )

    companion object {
        val NEUTRAL = PadState()
    }
}

/**
 * Information about a controller slot on the PS4.
 */
@Serializable
data class PadInfo(
    val pad: Int,
    val name: String,
    val user: String,
    val state: String,  // free, connecting, select, ready, paused, error
    val mine: Boolean,
    val clients: Int,
    val color: List<Int>
)

/**
 * RPC error from the PS4 service.
 */
@Serializable
data class RPCError(
    val code: Int,
    val message: String
)

/**
 * Connection state of the WebRTC client.
 */
sealed interface ClientState {
    object Idle : ClientState
    object Connecting : ClientState
    object Connected : ClientState
    object Reconnecting : ClientState
    data class Failed(val message: String) : ClientState
}

/**
 * All on-screen control kinds, matching iOS Kind enum exactly.
 * Bit positions match the PS4 protocol (docs/protocol.md).
 */
enum class Kind(
    val bit: Int,
    val isStick: Boolean,
    val isButton: Boolean,
    val label: String,
    val titleKey: String,
    val baseWidth: Float,
    val baseHeight: Float
) {
    UP(0x0010, false, true, "", "D-pad up", 54f, 54f),
    RIGHT(0x0020, false, true, "", "D-pad right", 54f, 54f),
    DOWN(0x0040, false, true, "", "D-pad down", 54f, 54f),
    LEFT(0x0080, false, true, "", "D-pad left", 54f, 54f),
    TRIANGLE(0x1000, false, true, "", "Triangle", 60f, 60f),
    CIRCLE(0x2000, false, true, "", "Circle", 60f, 60f),
    CROSS(0x4000, false, true, "", "Cross", 60f, 60f),
    SQUARE(0x8000, false, true, "", "Square", 60f, 60f),
    L1(0x0400, false, true, "L1", "L1", 96f, 44f),
    R1(0x0800, false, true, "R1", "R1", 96f, 44f),
    L2(0x0100, false, true, "L2", "L2", 96f, 52f),
    R2(0x0200, false, true, "R2", "R2", 96f, 52f),
    L3(0x0002, false, true, "L3", "L3", 48f, 48f),
    R3(0x0004, false, true, "R3", "R3", 48f, 48f),
    SHARE(0x0001, false, true, "SHARE", "Share", 70f, 32f),
    OPTIONS(0x0008, false, true, "OPTIONS", "Options", 70f, 32f),
    PS(0x10000, false, true, "PS", "PS", 48f, 48f),
    TOUCHPAD(0x100000, false, false, "", "Touchpad", 280f, 130f),
    LEFT_STICK(0, true, false, "", "Left stick", 140f, 140f),
    RIGHT_STICK(0, true, false, "", "Right stick", 140f, 140f),
    GYRO_TOGGLE(0x200000, false, true, "GYRO", "Gyro Steering", 70f, 44f);

    fun isAnalog(): Boolean = this == L2 || this == R2

    val baseSize: Size
        get() = Size(baseWidth, baseHeight)

    fun defaultLayout(): ElementLayout = ElementLayout(
        cx = when (this) {
            L2 -> 0.07f; L1 -> 0.19f; R1 -> 0.81f; R2 -> 0.93f
            SHARE -> 0.37f; OPTIONS -> 0.63f
            GYRO_TOGGLE -> 0.50f
            TOUCHPAD -> 0.50f
            UP -> 0.13f; LEFT -> 0.06f; RIGHT -> 0.20f; DOWN -> 0.13f
            TRIANGLE -> 0.87f; SQUARE -> 0.80f; CIRCLE -> 0.94f; CROSS -> 0.87f
            LEFT_STICK -> 0.32f; RIGHT_STICK -> 0.68f
            PS -> 0.50f; L3 -> 0.42f; R3 -> 0.58f
            else -> 0.5f
        },
        cy = when (this) {
            L2, L1, R1, R2 -> 0.08f
            SHARE, OPTIONS, GYRO_TOGGLE -> 0.09f
            TOUCHPAD -> 0.36f
            UP, TRIANGLE -> 0.28f
            LEFT, RIGHT, SQUARE, CIRCLE -> 0.42f
            DOWN, CROSS -> 0.56f
            LEFT_STICK, RIGHT_STICK -> 0.72f
            PS -> 0.64f
            L3, R3 -> 0.88f
            else -> 0.5f
        },
        scale = 1f,
        visible = true,
        opacity = 1f
    )
}

/**
 * Layout configuration for a single on-screen element.
 */
@Serializable
data class ElementLayout(
    val cx: Float,      // center X as fraction of safe area width (0..1)
    val cy: Float,      // center Y as fraction of safe area height (0..1)
    val scale: Float,   // size multiplier (0.4..2.6)
    val visible: Boolean,
    val opacity: Float = 1f
) {
    fun withVisibility(visible: Boolean) = copy(visible = visible)
    fun withScale(scale: Float) = copy(scale = scale.coerceIn(0.4f, 2.6f))
    fun withOpacity(opacity: Float) = copy(opacity = opacity.coerceIn(0f, 1f))
    fun withPosition(cx: Float, cy: Float) = copy(cx = cx.coerceIn(0f, 1f), cy = cy.coerceIn(0f, 1f))
}