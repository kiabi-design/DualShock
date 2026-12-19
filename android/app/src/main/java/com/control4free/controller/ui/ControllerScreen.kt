package com.control4free.controller.ui

import android.os.Handler
import android.os.Looper
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.control4free.controller.AppController
import com.control4free.controller.ControllerView
import com.control4free.controller.Haptics
import com.control4free.controller.InputManager
import com.control4free.controller.Kind
import com.control4free.controller.LayoutStore
import com.control4free.controller.PS4Client
import com.control4free.controller.PadState
import com.control4free.controller.Prefs
import com.control4free.controller.TouchCamera
import com.control4free.controller.WhatsNew
import com.control4free.controller.tr

@Composable
fun ControllerScreen(app: AppController) {
    val ctx = LocalContext.current
    val client = app.client
    val main = remember { Handler(Looper.getMainLooper()) }
    val haptics = remember { Haptics(ctx) }
    val holder = remember { arrayOfNulls<ControllerView>(1) }
    val prevButtons = remember { intArrayOf(0) }
    val watchdog = remember { arrayOfNulls<Runnable>(1) }
    val editState = remember { EditState() }
    val toast = remember { ToastState() }

    var pad by remember { mutableStateOf<ControllerView?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    var rtt by remember { mutableStateOf<Int?>(null) }
    var gyroSync by remember { mutableIntStateOf(0) }

    var menuOpen by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    var gyroOpen by remember { mutableStateOf(false) }
    var cameraOpen by remember { mutableStateOf(false) }
    var tutorial by remember { mutableStateOf(WhatsNew.tutorialPending) }
    var keymapOpen by remember { mutableStateOf(false) }
    var layoutsOpen by remember { mutableStateOf(false) }
    var padLost by remember { mutableStateOf(false) }
    var alertText by remember { mutableStateOf<String?>(null) }

    DisposableEffect(Unit) {
        val layoutListener: () -> Unit = { holder[0]?.reloadLayout() }
        LayoutStore.listeners.add(layoutListener)

        InputManager.onGyroSteeringChange = { on ->
            holder[0]?.latchedKinds = if (on) setOf(Kind.GYRO_TOGGLE) else emptySet()
            gyroSync++
        }
        // Merged input (touch + gamepad + keyboard + mouse) goes to the PS4
        InputManager.onMergedInput = { state -> client.setInput(state) }
        InputManager.onGamepadStateChange = { tick++ }
        InputManager.onKeyboardStateChange = { tick++ }
        InputManager.onMouseStateChange = { tick++; holder[0]?.updatePointerCapture() }

        client.onStatus = { tick++ }
        client.onState = { tick++ }
        client.onRTT = { value -> rtt = value; tick++ }
        client.onRumble = { padIndex, large, small ->
            if (padIndex == client.wantedPad) {
                // The vibration switch turns off the game's rumble too, not only the button ticks.
                if (Prefs.bool("tapHaptics", true)) haptics.rumble(large, small) else haptics.stop()
                watchdog[0]?.let { main.removeCallbacks(it) }
                if (large > 0 || small > 0) {
                    // The PS4 repeats rumble every 200 ms; if it stops arriving, stop buzzing (docs/protocol.md).
                    val r = Runnable { haptics.stop() }
                    watchdog[0] = r
                    main.postDelayed(r, 650)
                }
            }
        }
        client.onPadLost = {
            haptics.stop()
            padLost = true
        }
        client.onNotice = { text -> if (alertText == null && !padLost) alertText = text }

        onDispose {
            // Leaving this screen (Settings, controller change...): lift every virtual finger so the PS4 gets a
            // neutral state. The connection itself is not touched here.
            InputManager.updateTouchInput(PadState())
            InputManager.setCameraSwipe(128, 128)
            LayoutStore.listeners.remove(layoutListener)
            InputManager.onGyroSteeringChange = null
            InputManager.onMergedInput = null
            InputManager.onGamepadStateChange = null
            InputManager.onKeyboardStateChange = null
            InputManager.onMouseStateChange = null
            watchdog[0]?.let { main.removeCallbacks(it) }
            haptics.stop()
        }
    }

    fun calibrateGyro() {
        InputManager.calibrateGyroSteeringZero()
        if (Prefs.bool("tapHaptics", true)) haptics.tick()
        toast.show(tr("Гироскоп откалиброван", "Gyroscope calibrated"))
    }

    BackHandler {
        when {
            tutorial -> { WhatsNew.markTutorialSeen(); tutorial = false }
            cameraOpen -> cameraOpen = false
            gyroOpen -> gyroOpen = false
            editing -> editing = false
            else -> menuOpen = true
        }
    }

    // MARK: status text
    @Suppress("UNUSED_VARIABLE") val observe = tick
    val statusText = run {
        var text: String
        when (client.state) {
            is PS4Client.State.Connected -> {
                val wanted = client.wantedPad
                val info = if (wanted != null) client.pads.firstOrNull { it.pad == wanted } else null
                text = if (info != null) {
                    when (info.state) {
                        "select" -> tr("Выберите пользователя на PS4", "Choose a user on the PS4")
                        "ready" -> if (info.user.isEmpty()) info.name else info.user
                        "paused" -> tr("Пауза", "Paused")
                        "error" -> tr("Ошибка PS4", "PS4 error")
                        else -> info.name
                    }
                } else "…"
                rtt?.let { text += " · $it " + tr("мс", "ms") }
            }
            is PS4Client.State.Reconnecting, is PS4Client.State.Connecting -> text = tr("Переподключение…", "Reconnecting…")
            else -> text = tr("Нет связи", "Offline")
        }
        // Device indicators
        var indicators = ""
        if (InputManager.connectedGamepad != null) indicators += " 🎮"
        if (InputManager.connectedKeyboard != null) indicators += " ⌨"
        text + indicators
    }

    Box(Modifier.fillMaxSize().background(Theme.background)) {
        AndroidView(
            factory = { c ->
                ControllerView(c).also { v ->
                    holder[0] = v
                    editState.bind(v)
                    v.onCamera = { rx, ry -> InputManager.setCameraSwipe(rx, ry) }
                    v.latchedKinds = if (InputManager.isGyroSteeringEnabled) setOf(Kind.GYRO_TOGGLE) else emptySet()
                    // Touch input goes to InputManager for merging
                    v.onState = { state ->
                        if (Prefs.bool("tapHaptics", true) && (state.buttons and prevButtons[0].inv()) != 0) haptics.tick()
                        // Check if the gyro toggle button was pressed
                        val gyroBit = Kind.GYRO_TOGGLE.bit
                        val wasPressed = (prevButtons[0] and gyroBit) != 0
                        val isPressed = (state.buttons and gyroBit) != 0
                        if (!wasPressed && isPressed) InputManager.toggleGyroSteering()
                        prevButtons[0] = state.buttons
                        InputManager.updateTouchInput(state)
                    }
                    pad = v
                    v.post { v.updatePointerCapture() }
                }
            },
            update = { v ->
                v.isEditing = editing
                v.updatePointerCapture()
                tick.let {} // redraw the light bar whenever the PS4 status changes
                // Default colors of controllers 1...4: blue, red, green, pink
                val slots = listOf(listOf(0, 0, 255), listOf(255, 0, 0), listOf(0, 255, 0), listOf(255, 0, 160))
                val wanted = client.wantedPad
                val info = client.pads.firstOrNull { it.pad == wanted }
                var rgb = info?.light ?: info?.color ?: emptyList()
                if (rgb.isEmpty() && wanted != null) rgb = slots[wanted.coerceIn(0, 3)]
                val mode = when (client.state) {
                    is PS4Client.State.Connected -> when (info?.state) {
                        "ready", "paused" -> ControllerView.Light.ON
                        "error", null -> ControllerView.Light.OFF
                        else -> ControllerView.Light.WAITING
                    }
                    is PS4Client.State.Connecting, is PS4Client.State.Reconnecting -> {
                        if (rgb.isEmpty()) rgb = listOf(255, 255, 255)
                        ControllerView.Light.WAITING
                    }
                    else -> ControllerView.Light.OFF
                }
                v.showLightbar(mode, rgb)
            },
            modifier = Modifier.fillMaxSize(),
        )

        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            // Status / menu button
            if (!editing) {
                Box(
                    Modifier.align(Alignment.TopCenter).padding(top = 2.dp)
                        .clip(RoundedCornerShape(11.dp)).background(Theme.shade(0.35f))
                        .clickable { menuOpen = true }
                        .padding(horizontal = 10.dp, vertical = 3.dp),
                ) {
                    Text("● $statusText   ⋯", color = Theme.ink(0.75f), fontSize = 12.sp, fontWeight = FontWeight.Medium, maxLines = 1)
                }
            }

            if (editing) {
                EditBar(
                    state = editState, pad = pad,
                    onDone = { editing = false },
                    onKeymap = { keymapOpen = true },
                    modifier = Modifier
                        .align(if (editState.barOnTop) Alignment.TopCenter else Alignment.BottomCenter)
                        .padding(6.dp).fillMaxWidth(),
                )
            }

            if (gyroOpen && !editing) {
                GyroPanel(
                    sync = gyroSync,
                    onCalibrate = { calibrateGyro() },
                    onDone = { gyroOpen = false },
                    onModeChanged = { gyroSync++ },
                    modifier = Modifier.align(Alignment.BottomCenter).padding(start = 8.dp, end = 8.dp, bottom = 6.dp),
                )
            }

            if (cameraOpen && !editing) {
                CameraPanel(
                    onDone = { cameraOpen = false },
                    modifier = Modifier.align(Alignment.BottomCenter).padding(start = 8.dp, end = 8.dp, bottom = 6.dp),
                )
            }

            // Toast
            ToastHost(toast, holdMs = 1400, modifier = Modifier.align(Alignment.TopCenter).padding(top = 36.dp)) { text ->
                Box(Modifier.clip(RoundedCornerShape(14.dp)).background(Theme.shade(0.78f)).padding(horizontal = 14.dp, vertical = 6.dp)) {
                    Text(text, color = Theme.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }

    if (tutorial) Tutorial(onDone = { WhatsNew.markTutorialSeen(); tutorial = false })

    if (menuOpen) {
        val hapticsTitle = if (Prefs.bool("tapHaptics", true)) tr("Вибрация: вкл", "Vibration: on")
        else tr("Вибрация: выкл", "Vibration: off")
        AlertList(
            title = "Control4Free", message = null,
            actions = listOf(
                AlertAction(tr("Редактировать кнопки", "Edit buttons")) { gyroOpen = false; cameraOpen = false; editing = true },
                AlertAction(tr("Раскладки…", "Layouts…")) { layoutsOpen = true },
                AlertAction(tr("Гироскоп…", "Gyroscope…")) { gyroSync++; cameraOpen = false; gyroOpen = true },
                AlertAction(tr("Сенсорная камера…", "Touch camera…")) { gyroOpen = false; cameraOpen = true },
                AlertAction(tr("Калибровать гироскоп", "Calibrate gyroscope")) { calibrateGyro() },
                AlertAction(hapticsTitle) {
                    val on = !Prefs.bool("tapHaptics", true)
                    Prefs.putBool("tapHaptics", on)
                    if (!on) haptics.stop()
                },
                AlertAction(tr("Назначение клавиш", "Assigned keys")) { keymapOpen = true },
                AlertAction(tr("Обучение", "Tutorial")) { tutorial = true },
                AlertAction(tr("Настройки", "Settings")) { app.openSettingsFromGame() },
                AlertAction(tr("Сменить контроллер", "Change controller")) {
                    client.wantedPad?.let { client.leave(it) }
                    app.showPads()
                },
                AlertAction(tr("Отключиться", "Disconnect"), ActionStyle.DESTRUCTIVE) { app.showConnect(autoConnect = false) },
                AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
            ),
            onDismiss = { menuOpen = false },
        )
    }

    if (layoutsOpen) LayoutsPicker(onPicked = { toast.show(it) }, onDismiss = { layoutsOpen = false })
    if (keymapOpen) KeyMappingScreen(onDone = { keymapOpen = false })

    if (padLost) {
        AlertList(
            title = null,
            message = tr("PS4 освободила контроллер (пользователь вышел). Выберите его заново.",
                "The PS4 released the controller (the user signed out). Choose it again."),
            actions = listOf(AlertAction("OK") { app.showPads() }),
            onDismiss = { padLost = false },
        )
    }

    alertText?.let { text ->
        AlertList(title = null, message = text, actions = listOf(AlertAction("OK")), onDismiss = { alertText = null })
    }
}

/** The quick gyroscope panel at the bottom of the pad: mode, calibrate, sensitivity / deadzone / smoothing. */
@Composable
private fun GyroPanel(
    sync: Int,
    onCalibrate: () -> Unit,
    onDone: () -> Unit,
    onModeChanged: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val im = InputManager
    var mode by remember(sync) {
        mutableIntStateOf(if (!im.isGyroSteeringEnabled) 0 else if (im.gyroSteeringTarget == InputManager.GyroTarget.LEFT) 1 else 2)
    }
    var sens by remember(sync) { mutableStateOf(im.gyroSteeringSensitivity.toFloat()) }
    var dead by remember(sync) { mutableStateOf(im.gyroSteeringDeadzone.toFloat()) }
    var smooth by remember(sync) { mutableStateOf(im.gyroSteeringSmoothing.toFloat()) }

    Column(
        modifier.widthIn(max = 640.dp).fillMaxWidth()
            .clip(RoundedCornerShape(12.dp)).background(Theme.shade(0.78f))
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(tr("Гироскоп", "Gyroscope"), color = Theme.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            Segmented(
                options = listOf(tr("Выкл", "Off"), tr("Левый стик", "Left Stick"), tr("Правый стик", "Right Stick")),
                selectedIndex = mode,
                onSelect = { i ->
                    mode = i
                    when (i) {
                        1 -> im.setGyroSteering(InputManager.GyroTarget.LEFT)
                        2 -> im.setGyroSteering(InputManager.GyroTarget.RIGHT)
                        else -> im.setGyroSteering(null)
                    }
                    onModeChanged()
                },
                modifier = Modifier.weight(1f),
            )
            SmallButton(tr("Калибровать", "Calibrate"), onCalibrate)
            SmallButton(tr("Готово", "Done"), onDone, background = Theme.accent)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            GyroSlider(tr("Чувствительность", "Sensitivity"), String.format("%.1fx", sens), sens, 0.1f, 3.0f, Modifier.weight(1f)) { v ->
                val r = Math.round(v * 10) / 10f
                sens = r
                im.setGyroSteeringSensitivity(r.toDouble())
            }
            GyroSlider(tr("Мёртвая зона", "Deadzone"), String.format("%.0f°", dead * 180 / Math.PI), dead, 0f, 0.3f, Modifier.weight(1f)) { v ->
                val r = Math.round(v * 100) / 100f
                dead = r
                im.setGyroSteeringDeadzone(r.toDouble())
            }
            GyroSlider(tr("Сглаживание", "Smoothing"), String.format("%.0f%%", smooth * 100), smooth, 0f, 0.99f, Modifier.weight(1f)) { v ->
                val r = Math.round(v * 100) / 100f
                smooth = r
                im.setGyroSteeringSmoothing(r.toDouble())
            }
        }
    }
}

@Composable
private fun GyroSlider(label: String, valueText: String, value: Float, min: Float, max: Float, modifier: Modifier, onChange: (Float) -> Unit) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(label, color = Theme.ink(0.85f), fontSize = 12.sp, fontWeight = FontWeight.Medium, maxLines = 1)
            Text(valueText, color = Theme.textPrimary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        }
        C4Slider(value = value, min = min, max = max, onChange = onChange, modifier = Modifier.fillMaxWidth())
    }
}

/** The quick touch-camera panel at the bottom of the pad: on / off and the sensitivity sliders. */
@Composable
private fun CameraPanel(onDone: () -> Unit, modifier: Modifier = Modifier) {
    var enabled by remember { mutableStateOf(TouchCamera.settings.enabled) }

    Column(
        modifier.widthIn(max = 680.dp).fillMaxWidth()
            .clip(RoundedCornerShape(12.dp)).background(Theme.shade(0.78f))
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(tr("Сенсорная камера", "Touch camera"), color = Theme.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            Text(
                tr("Ведите пальцем справа: скорость пальца = скорость камеры", "Swipe on the right: finger speed = camera speed"),
                color = Theme.ink(0.6f), fontSize = 11.sp, maxLines = 2, modifier = Modifier.weight(1f),
            )
            Box(Modifier.clickable { enabled = !enabled; TouchCamera.setEnabled(enabled) }) { C4Switch(enabled) }
            SmallButton(tr("Готово", "Done"), onDone, background = Theme.accent)
        }
        val specs = listOf(
            Triple("sensX", tr("Чувствительность X", "Sensitivity X"), floatArrayOf(1f, 0.2f, 4f, 0.1f)),
            Triple("sensY", tr("Чувствительность Y", "Sensitivity Y"), floatArrayOf(1f, 0.2f, 4f, 0.1f)),
            Triple("accel", tr("Ускорение", "Acceleration"), floatArrayOf(0.35f, 0f, 1f, 0.05f)),
            Triple("smoothing", tr("Плавность", "Smoothing"), floatArrayOf(0.2f, 0f, 0.9f, 0.05f)),
            Triple("deadzone", tr("Мёртвая зона игры", "Game deadzone"), floatArrayOf(0.18f, 0f, 0.4f, 0.02f)),
            Triple("zone", tr("Ширина зоны", "Zone width"), floatArrayOf(0.5f, 0.3f, 0.8f, 0.05f)),
        )
        for (rowSpecs in specs.chunked(3)) {
            Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                for ((key, label, r) in rowSpecs) {
                    var value by remember(key) { mutableStateOf(TouchCamera.value(key, r[0]).coerceIn(r[1], r[2])) }
                    val isPercent = key != "sensX" && key != "sensY"
                    GyroSlider(
                        label, if (isPercent) String.format("%.0f%%", value * 100) else String.format("%.1fx", value),
                        value, r[1], r[2], Modifier.weight(1f).let { if (enabled) it else it.alpha(0.5f) },
                    ) { v ->
                        if (!enabled) return@GyroSlider
                        val snapped = Math.round(v / r[3]) * r[3]
                        value = snapped
                        TouchCamera.set(key, snapped)
                    }
                }
            }
        }
    }
}
