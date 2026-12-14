package com.control4free.controller

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject
import java.util.Locale

// MARK: - Language

/** App language override ("ru", "en" or null = system). Backed by Compose state so every screen redraws at once. */
object Lang {
    var override: String? by mutableStateOf<String?>(null)

    fun load() {
        override = Prefs.string("appLanguage")?.takeIf { it == "ru" || it == "en" }
    }

    val isRu: Boolean
        get() {
            val lang = override ?: Locale.getDefault().language
            return lang.startsWith("ru")
        }
}

/** Returns the localized string: manual override if set, otherwise the system language. */
fun tr(ru: String, en: String): String = if (Lang.isRu) ru else en

enum class AppLanguage(val raw: String) {
    SYSTEM("system"), RU("ru"), EN("en");

    val title: String
        get() = when (this) {
            SYSTEM -> tr("Системный", "System")
            RU -> "Русский"
            EN -> "English"
        }

    val code: String?
        get() = when (this) {
            SYSTEM -> null
            RU -> "ru"
            EN -> "en"
        }

    fun select() {
        val c = code
        if (c != null) Prefs.putString("appLanguage", c) else Prefs.remove("appLanguage")
        Lang.override = c
    }

    companion object {
        val current: AppLanguage
            get() = when (Prefs.string("appLanguage")) {
                "ru" -> RU
                "en" -> EN
                else -> SYSTEM
            }
    }
}

// MARK: - Pad state

/** The complete state of one virtual DualShock 4, in the units the PS4 service expects. */
data class PadState(
    var buttons: Int = 0,
    var lx: Int = 128, var ly: Int = 128, var rx: Int = 128, var ry: Int = 128,
    var l2: Int = 0, var r2: Int = 0,
    var touches: List<Touch> = emptyList(),
) {
    data class Touch(val id: Int, val x: Int, val y: Int) // x 0...1919, y 0...941
}

/** Every on-screen control. Each one can be moved, resized and removed on its own. */
enum class Kind(val raw: String) {
    UP("up"), RIGHT("right"), DOWN("down"), LEFT("left"),
    TRIANGLE("triangle"), CIRCLE("circle"), CROSS("cross"), SQUARE("square"),
    L1("l1"), R1("r1"), L2("l2"), R2("r2"), L3("l3"), R3("r3"),
    SHARE("share"), OPTIONS("options"), PS("ps"), TOUCHPAD("touchpad"),
    LEFT_STICK("leftStick"), RIGHT_STICK("rightStick"),
    GYRO_TOGGLE("gyroToggle"); // Gyro steering on/off button

    /** Bit in the `buttons` mask (docs/protocol.md). Sticks have none. */
    val bit: Int
        get() = when (this) {
            SHARE -> 0x0001
            L3 -> 0x0002
            R3 -> 0x0004
            OPTIONS -> 0x0008
            UP -> 0x0010
            RIGHT -> 0x0020
            DOWN -> 0x0040
            LEFT -> 0x0080
            L2 -> 0x0100
            R2 -> 0x0200
            L1 -> 0x0400
            R1 -> 0x0800
            TRIANGLE -> 0x1000
            CIRCLE -> 0x2000
            CROSS -> 0x4000
            SQUARE -> 0x8000
            PS -> 0x10000
            TOUCHPAD -> 0x100000
            GYRO_TOGGLE -> 0x200000 // Custom bit for gyro toggle
            LEFT_STICK, RIGHT_STICK -> 0
        }

    val isStick: Boolean get() = this == LEFT_STICK || this == RIGHT_STICK

    /** A plain press-and-release control (a finger can slide from one to the next). */
    val isButton: Boolean get() = !isStick && this != TOUCHPAD

    val label: String
        get() = when (this) {
            L1 -> "L1"
            R1 -> "R1"
            L2 -> "L2"
            R2 -> "R2"
            L3 -> "L3"
            R3 -> "R3"
            SHARE -> "SHARE"
            OPTIONS -> "OPTIONS"
            PS -> "PS"
            GYRO_TOGGLE -> "GYRO"
            else -> ""
        }

    val title: String
        get() = when (this) {
            UP -> tr("Вверх", "D-pad up")
            RIGHT -> tr("Вправо", "D-pad right")
            DOWN -> tr("Вниз", "D-pad down")
            LEFT -> tr("Влево", "D-pad left")
            TRIANGLE -> tr("Треугольник", "Triangle")
            CIRCLE -> tr("Круг", "Circle")
            CROSS -> tr("Крест", "Cross")
            SQUARE -> tr("Квадрат", "Square")
            L1 -> "L1"
            R1 -> "R1"
            L2 -> "L2"
            R2 -> "R2"
            L3 -> "L3"
            R3 -> "R3"
            SHARE -> "Share"
            OPTIONS -> "Options"
            PS -> "PS"
            TOUCHPAD -> tr("Тачпад", "Touchpad")
            LEFT_STICK -> tr("Левый стик", "Left stick")
            RIGHT_STICK -> tr("Правый стик", "Right stick")
            GYRO_TOGGLE -> tr("Гиро-руль", "Gyro Steering")
        }

    /** Size in dp at scale 1 (iOS points). */
    val baseW: Float
        get() = when (this) {
            UP, RIGHT, DOWN, LEFT -> 54f
            TRIANGLE, CIRCLE, CROSS, SQUARE -> 60f
            L1, R1 -> 96f
            L2, R2 -> 96f
            L3, R3 -> 48f
            SHARE, OPTIONS -> 70f
            PS -> 48f
            TOUCHPAD -> 280f
            LEFT_STICK, RIGHT_STICK -> 140f
            GYRO_TOGGLE -> 70f
        }

    val baseH: Float
        get() = when (this) {
            UP, RIGHT, DOWN, LEFT -> 54f
            TRIANGLE, CIRCLE, CROSS, SQUARE -> 60f
            L1, R1 -> 44f
            L2, R2 -> 52f
            L3, R3 -> 48f
            SHARE, OPTIONS -> 32f
            PS -> 48f
            TOUCHPAD -> 130f
            LEFT_STICK, RIGHT_STICK -> 140f
            GYRO_TOGGLE -> 44f
        }

    companion object {
        fun fromRaw(raw: String): Kind? = entries.firstOrNull { it.raw == raw }
    }
}

/** Where one control sits: centre as a fraction of the screen's safe area, a size factor, and whether it's shown. */
data class ElementLayout(
    val cx: Float,
    val cy: Float,
    val scale: Float,
    val visible: Boolean,
    val opacity: Float = 1f, // Per-button opacity (0...1)
)

object LayoutStore {
    private const val KEY = "layout.v1"

    /** Called after every save (the iOS app posts a "LayoutDidChange" notification). */
    val listeners = mutableListOf<() -> Unit>()

    fun defaults(): MutableMap<Kind, ElementLayout> {
        val table = listOf(
            Triple(Kind.L2, 0.07f, 0.08f), Triple(Kind.L1, 0.19f, 0.08f),
            Triple(Kind.R1, 0.81f, 0.08f), Triple(Kind.R2, 0.93f, 0.08f),
            Triple(Kind.SHARE, 0.37f, 0.09f), Triple(Kind.OPTIONS, 0.63f, 0.09f),
            Triple(Kind.GYRO_TOGGLE, 0.50f, 0.09f), // Top center, between share and options
            Triple(Kind.TOUCHPAD, 0.50f, 0.36f),
            Triple(Kind.UP, 0.13f, 0.28f), Triple(Kind.LEFT, 0.06f, 0.42f),
            Triple(Kind.RIGHT, 0.20f, 0.42f), Triple(Kind.DOWN, 0.13f, 0.56f),
            Triple(Kind.TRIANGLE, 0.87f, 0.28f), Triple(Kind.SQUARE, 0.80f, 0.42f),
            Triple(Kind.CIRCLE, 0.94f, 0.42f), Triple(Kind.CROSS, 0.87f, 0.56f),
            Triple(Kind.LEFT_STICK, 0.32f, 0.72f), Triple(Kind.RIGHT_STICK, 0.68f, 0.72f),
            Triple(Kind.PS, 0.50f, 0.64f), Triple(Kind.L3, 0.42f, 0.88f), Triple(Kind.R3, 0.58f, 0.88f),
        )
        val result = mutableMapOf<Kind, ElementLayout>()
        for ((kind, x, y) in table) result[kind] = ElementLayout(x, y, 1f, true)
        return result
    }

    fun load(): MutableMap<Kind, ElementLayout> {
        val layout = defaults()
        val text = Prefs.string(KEY) ?: return layout
        try {
            val json = JSONObject(text)
            for (name in json.keys()) {
                val kind = Kind.fromRaw(name) ?: continue
                val o = json.getJSONObject(name)
                layout[kind] = ElementLayout(
                    cx = o.getDouble("cx").toFloat(),
                    cy = o.getDouble("cy").toFloat(),
                    scale = o.getDouble("scale").toFloat(),
                    visible = o.getBoolean("visible"),
                    opacity = o.optDouble("opacity", 1.0).toFloat(),
                )
            }
        } catch (e: Exception) {
            return defaults()
        }
        return layout
    }

    fun save(layout: Map<Kind, ElementLayout>) {
        val json = JSONObject()
        for ((kind, v) in layout) {
            json.put(kind.raw, JSONObject()
                .put("cx", v.cx.toDouble())
                .put("cy", v.cy.toDouble())
                .put("scale", v.scale.toDouble())
                .put("visible", v.visible)
                .put("opacity", v.opacity.toDouble()))
        }
        Prefs.putString(KEY, json.toString())
        for (l in listeners.toList()) l()
    }
}
