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

    /** Buttons that are drawn round unless the user changes it. */
    val defaultRound: Boolean
        get() = when (this) {
            TRIANGLE, CIRCLE, CROSS, SQUARE, PS, L3, R3, LEFT_STICK, RIGHT_STICK -> true
            else -> false
        }

    /** Everything except the sticks (always round) and the touchpad (always a rectangle) can be round or square. */
    val supportsShape: Boolean get() = !isStick && this != TOUCHPAD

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
    val opacity: Float = 1f,     // Per-button opacity (0...1)
    val shape: String? = null,   // Template presets: "round", "square" or null = the button's usual look
    val corner: Float? = null,   // Corner roundness set by hand: 0 = square, 1 = round; null = not touched
    val stretch: Float = 1f,     // >1 wider and lower, <1 narrower and taller (same area)
) {
    /** 0 = square corners ... 1 = fully round. Sticks are always round. */
    fun roundness(kind: Kind): Float {
        if (kind.isStick) return 1f
        if (corner != null) return corner.coerceIn(0f, 1f)
        return when (shape) {
            "round" -> 1f
            "square" -> 0f
            else -> if (kind.defaultRound) 1f else 0.45f
        }
    }
}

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

    internal fun encode(layout: Map<Kind, ElementLayout>): String {
        val json = JSONObject()
        for ((kind, v) in layout) {
            val o = JSONObject()
                .put("cx", v.cx.toDouble())
                .put("cy", v.cy.toDouble())
                .put("scale", v.scale.toDouble())
                .put("visible", v.visible)
                .put("opacity", v.opacity.toDouble())
                .put("stretch", v.stretch.toDouble())
            if (v.shape != null) o.put("shape", v.shape)
            if (v.corner != null) o.put("corner", v.corner.toDouble())
            json.put(kind.raw, o)
        }
        return json.toString()
    }

    /** Older saved layouts miss the newer fields: they must still load. */
    internal fun decode(text: String): MutableMap<Kind, ElementLayout>? {
        val layout = defaults()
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
                    shape = if (o.has("shape")) o.getString("shape") else null,
                    corner = if (o.has("corner")) o.getDouble("corner").toFloat() else null,
                    stretch = o.optDouble("stretch", 1.0).toFloat(),
                )
            }
        } catch (e: Exception) {
            return null
        }
        return layout
    }

    fun load(): MutableMap<Kind, ElementLayout> {
        val text = Prefs.string(KEY) ?: return defaults()
        return decode(text) ?: defaults()
    }

    fun save(layout: Map<Kind, ElementLayout>) {
        Prefs.putString(KEY, encode(layout))
        // Whatever is on screen belongs to the active template: edits are kept in its slot
        LayoutTemplates.storeActive(layout)
        for (l in listeners.toList()) l()
    }
}

/**
 * Six layout templates with their own names, switchable in settings and during the game.
 * The active template is the one on screen; every edit is stored into its slot.
 */
object LayoutTemplates {
    const val count = 6
    private const val ACTIVE_KEY = "layoutTemplates.active"
    private const val INIT_KEY = "layoutTemplates.initialized"

    var activeIndex: Int
        get() = Prefs.int(ACTIVE_KEY, 0).coerceIn(0, count - 1)
        set(value) = Prefs.putInt(ACTIVE_KEY, value.coerceIn(0, count - 1))

    fun defaultName(i: Int): String = listOf(
        tr("Стандарт", "Standard"), tr("Шутер", "Shooter"), tr("Гонки", "Racing"),
        tr("Платформер", "Platformer"), tr("Минимализм", "Minimal"), tr("Мой", "Custom"),
    )[i.coerceIn(0, count - 1)]

    fun details(i: Int): String = listOf(
        tr("Полный геймпад", "Full gamepad"),
        tr("GTA, Call of Duty: крупные стики, без тачпада", "GTA, Call of Duty: big sticks, no touchpad"),
        tr("Крупные L2/R2, руль гироскопом", "Big L2/R2, steer with the gyro"),
        tr("Крупные крестовина и кнопки, без стиков", "Big D-pad and buttons, no sticks"),
        tr("Только нужное, полупрозрачно, круглые кнопки", "Only the essentials, translucent, round buttons"),
        tr("Ваша собственная раскладка", "Your own layout"),
    )[i.coerceIn(0, count - 1)]

    fun name(i: Int): String {
        val custom = Prefs.string("layoutTemplates.name.$i")
        return if (!custom.isNullOrEmpty()) custom else defaultName(i)
    }

    fun setName(name: String, i: Int) {
        val trimmed = name.trim()
        val key = "layoutTemplates.name.$i"
        if (trimmed.isEmpty()) Prefs.remove(key) else Prefs.putString(key, trimmed.take(24))
    }

    private fun slotKey(i: Int) = "layoutTemplates.layout.$i"

    /** First use: template 1 takes over the layout the user already had, so nothing is lost. */
    private fun ensureInitialized() {
        if (Prefs.bool(INIT_KEY)) return
        Prefs.putBool(INIT_KEY, true)
        if (Prefs.has("layout.v1")) Prefs.putString(slotKey(0), LayoutStore.encode(LayoutStore.load()))
    }

    fun layout(i: Int): MutableMap<Kind, ElementLayout> {
        ensureInitialized()
        val text = Prefs.string(slotKey(i))
        if (text != null) LayoutStore.decode(text)?.let { return it }
        return preset(i)
    }

    /** Called by LayoutStore.save: the layout on screen is stored into the active slot. */
    fun storeActive(layout: Map<Kind, ElementLayout>) {
        ensureInitialized()
        Prefs.putString(slotKey(activeIndex), LayoutStore.encode(layout))
    }

    /** Makes a template the active one and puts it on screen (the gamepad reloads through the listeners). */
    fun select(i: Int) {
        ensureInitialized()
        activeIndex = i
        LayoutStore.save(layout(i))
    }

    fun resetSlot(i: Int) {
        ensureInitialized()
        Prefs.remove(slotKey(i))
        if (i == activeIndex) LayoutStore.save(preset(i))
    }

    fun resetAll() {
        ensureInitialized()
        for (i in 0 until count) {
            Prefs.remove(slotKey(i))
            Prefs.remove("layoutTemplates.name.$i")
        }
        select(0)
    }

    /** The factory look of each template. */
    fun preset(i: Int): MutableMap<Kind, ElementLayout> {
        val l = LayoutStore.defaults()
        fun put(k: Kind, x: Float? = null, y: Float? = null, scale: Float? = null, shape: String? = null) {
            val e = l[k] ?: return
            l[k] = e.copy(cx = x ?: e.cx, cy = y ?: e.cy, scale = scale ?: e.scale, shape = shape ?: e.shape)
        }
        fun hide(vararg kinds: Kind) { for (k in kinds) l[k]?.let { l[k] = it.copy(visible = false) } }
        val buttons = listOf(
            Kind.UP, Kind.RIGHT, Kind.DOWN, Kind.LEFT, Kind.TRIANGLE, Kind.CIRCLE, Kind.CROSS, Kind.SQUARE,
            Kind.L1, Kind.R1, Kind.L2, Kind.R2, Kind.L3, Kind.R3, Kind.SHARE, Kind.OPTIONS, Kind.PS, Kind.GYRO_TOGGLE,
        )
        when (i) {
            1 -> { // Shooter: big left stick low on the left, D-pad pulled in, no touchpad
                hide(Kind.TOUCHPAD)
                put(Kind.LEFT_STICK, 0.15f, 0.70f, 1.1f)
                put(Kind.UP, 0.31f, 0.30f, 0.9f); put(Kind.LEFT, 0.25f, 0.42f, 0.9f)
                put(Kind.RIGHT, 0.37f, 0.42f, 0.9f); put(Kind.DOWN, 0.31f, 0.54f, 0.9f)
                put(Kind.L3, 0.27f, 0.90f); put(Kind.PS, 0.50f, 0.30f)
            }
            2 -> { // Racing: huge pedals, small sticks, everything else in the middle
                hide(Kind.TOUCHPAD, Kind.PS, Kind.L3, Kind.R3)
                put(Kind.L2, 0.12f, 0.62f, 1.7f); put(Kind.R2, 0.88f, 0.62f, 1.9f)
                put(Kind.L1, 0.12f, 0.20f, 1.2f); put(Kind.R1, 0.88f, 0.20f, 1.4f)
                put(Kind.UP, 0.44f, 0.26f, 0.85f); put(Kind.LEFT, 0.38f, 0.38f, 0.85f)
                put(Kind.RIGHT, 0.50f, 0.38f, 0.85f); put(Kind.DOWN, 0.44f, 0.50f, 0.85f)
                put(Kind.TRIANGLE, 0.66f, 0.26f, 0.85f); put(Kind.SQUARE, 0.60f, 0.38f, 0.85f)
                put(Kind.CIRCLE, 0.72f, 0.38f, 0.85f); put(Kind.CROSS, 0.66f, 0.50f, 0.85f)
                put(Kind.LEFT_STICK, 0.36f, 0.78f, 0.8f); put(Kind.RIGHT_STICK, 0.64f, 0.78f, 0.8f)
            }
            3 -> { // Platformer / fighting: big D-pad and face buttons, no sticks
                hide(Kind.TOUCHPAD, Kind.LEFT_STICK, Kind.RIGHT_STICK, Kind.PS, Kind.L3, Kind.R3, Kind.GYRO_TOGGLE)
                for (k in listOf(Kind.UP, Kind.RIGHT, Kind.DOWN, Kind.LEFT)) put(k, scale = 1.3f)
                for (k in listOf(Kind.TRIANGLE, Kind.CIRCLE, Kind.CROSS, Kind.SQUARE)) put(k, scale = 1.35f)
            }
            4 -> { // Minimal: only the essentials, round and translucent
                hide(Kind.TOUCHPAD, Kind.PS, Kind.L3, Kind.R3, Kind.SHARE, Kind.GYRO_TOGGLE)
                for (k in buttons) put(k, shape = "round")
                for (k in l.keys.toList()) l[k]?.let { l[k] = it.copy(opacity = 0.55f) }
            }
            else -> Unit // 0 Standard, 5 Custom (starts as the standard layout)
        }
        return l
    }
}
