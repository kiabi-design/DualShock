package com.control4free.controller.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.FormatListBulleted
import androidx.compose.material.icons.filled.Lightbulb
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material.icons.filled.Bolt
import com.control4free.controller.TouchCamera
import androidx.compose.material.icons.filled.AddCircleOutline
import androidx.compose.material.icons.filled.Autorenew
import androidx.compose.material.icons.filled.Cable
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.GpsFixed
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Contrast
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Mouse
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.SportsEsports
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.ScreenRotation
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.control4free.controller.AppController
import com.control4free.controller.AppLanguage
import com.control4free.controller.BuildConfig
import com.control4free.controller.InputManager
import com.control4free.controller.LayoutStore
import com.control4free.controller.LayoutTemplates
import com.control4free.controller.PS4Client
import com.control4free.controller.Prefs
import com.control4free.controller.tr
import kotlinx.coroutines.delay

enum class SettingsPage {
    ROOT, CONNECTION, CONTROLS, GYROSCOPE, DEVICES, GENERAL;

    val title: String
        get() = when (this) {
            ROOT -> tr("Настройки", "Settings")
            CONNECTION -> tr("Подключение", "Connection")
            CONTROLS -> tr("Управление", "Controls")
            GYROSCOPE -> tr("Гироскоп", "Gyroscope")
            DEVICES -> tr("Устройства", "Devices")
            GENERAL -> tr("Общие", "General")
        }
}

private enum class Modal { GAMEPAD, KEYMAP, TEST, LAYOUT }

private fun versionText() = BuildConfig.VERSION_NAME

/** Settings: a main list of sections; each section opens as its own page. Back goes one page up. */
@Composable
fun SettingsScreen(app: AppController) {
    val client = app.client
    var stack by remember { mutableStateOf(listOf(SettingsPage.ROOT)) }
    var resetVersion by remember { mutableIntStateOf(0) }
    var tick by remember { mutableIntStateOf(0) }
    var rtt by remember { mutableStateOf<Int?>(null) }
    var modal by remember { mutableStateOf<Modal?>(null) }
    var confirmResetLayout by remember { mutableStateOf(false) }
    var confirmResetAll by remember { mutableStateOf(false) }
    var templateIndex by remember { mutableStateOf<Int?>(null) }
    var renameIndex by remember { mutableStateOf<Int?>(null) }
    var showWhatsNew by remember { mutableStateOf(false) }
    val toast = remember { ToastState() }
    val updates = remember { UpdateState() }
    val appContext = androidx.compose.ui.platform.LocalContext.current

    // Live status refresh once a second (device rows, connection banner)
    LaunchedEffect(Unit) {
        while (true) {
            delay(1000)
            tick++
        }
    }
    DisposableEffect(Unit) {
        client.onRTT = { value -> rtt = value; tick++ }
        onDispose { }
    }

    fun back() {
        if (stack.size > 1) stack = stack.dropLast(1) else app.closeSettings()
    }
    BackHandler { back() }

    @Suppress("UNUSED_VARIABLE") val observe = tick
    val page = stack.last()
    val inputManager = InputManager

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
            TopBar(page, onBack = { back() }, onInfo = { toast.show("Control4Free ${BuildConfig.VERSION_NAME}") })

            if (page == SettingsPage.ROOT || page == SettingsPage.CONNECTION) {
                ConnectionBanner(app, rtt)
                Spacer(Modifier.height(8.dp))
            }

            when (page) {
                SettingsPage.ROOT -> {
                    SettingsSection(tr("Разделы", "Sections")) {
                        CategoryRow(Icons.Filled.Wifi, SettingsPage.CONNECTION.title, tr("Автоподключение, сеть, порт", "Auto-connect, network, port")) { stack = stack + SettingsPage.CONNECTION }
                        RowDivider()
                        CategoryRow(Icons.Filled.GridView, SettingsPage.CONTROLS.title, tr("Вибро, раскладка кнопок", "Haptics, button layout")) { stack = stack + SettingsPage.CONTROLS }
                        RowDivider()
                        CategoryRow(Icons.Filled.ScreenRotation, SettingsPage.GYROSCOPE.title, gyroSummary()) { stack = stack + SettingsPage.GYROSCOPE }
                        RowDivider()
                        CategoryRow(Icons.Filled.SportsEsports, SettingsPage.DEVICES.title, tr("Геймпад, клавиатура, мышь", "Gamepad, keyboard, mouse")) { stack = stack + SettingsPage.DEVICES }
                        RowDivider()
                        CategoryRow(Icons.Filled.Settings, SettingsPage.GENERAL.title, tr("Язык, логирование, сброс", "Language, logging, reset")) { stack = stack + SettingsPage.GENERAL }
                    }
                }

                SettingsPage.CONNECTION -> {
                    SettingsSection(tr("Сеть", "Network")) {
                        SwitchRow(tr("Автоподключение", "Auto-connect"), tr("Подключаться к последнему IP при запуске", "Connect to last IP on launch"),
                            "autoConnect", true, Icons.Filled.Autorenew, resetVersion)
                        RowDivider()
                        RowView(tr("Локальная сеть", "Local Network"), icon = Icons.Filled.Wifi,
                            subtitle = tr("Доступ к устройствам в Wi-Fi", "Access to devices on Wi-Fi"),
                            badgeText = tr("Разрешён", "Allowed"), badgeColor = Theme.systemGreen)
                        RowDivider()
                        RowView(tr("UDP порт", "UDP Port"), icon = Icons.Filled.Cable, subtitle = "4264 (WebRTC data channel)", valueBadge = "4264")
                    }
                }

                SettingsPage.CONTROLS -> {
                    SettingsSection(tr("Камера", "Camera")) {
                        SwitchRow(tr("Инверсия камеры по вертикали", "Invert camera vertically"),
                            tr("Для гироскопа и мыши (экранный стик не затрагивается)", "For gyro and mouse (the on-screen stick is not affected)"),
                            "cameraInvertY", false, Icons.Filled.SwapVert, resetVersion) { on ->
                            inputManager.setCameraInvert(x = inputManager.cameraInvertX, y = on)
                        }
                        RowDivider()
                        SwitchRow(tr("Инверсия камеры по горизонтали", "Invert camera horizontally"),
                            tr("Для гироскопа и мыши (экранный стик не затрагивается)", "For gyro and mouse (the on-screen stick is not affected)"),
                            "cameraInvertX", false, Icons.Filled.SwapHoriz, resetVersion) { on ->
                            inputManager.setCameraInvert(x = on, y = inputManager.cameraInvertY)
                        }
                    }
                    run {
                        @Suppress("UNUSED_VARIABLE") val observe = tick
                        val camOn = Prefs.bool("touchCamera.enabled", true)
                        SettingsSection(tr("Сенсорная камера", "Touch camera")) {
                            SwitchRow(tr("Свайп справа — камера", "Swipe to look"),
                                tr("Свободное место справа: скорость пальца = скорость камеры. Не мешает кнопкам и гироскопу",
                                    "Free area on the right: finger speed = camera speed. Does not get in the way of buttons or the gyro"),
                                "touchCamera.enabled", true, Icons.Filled.TouchApp, resetVersion) { tick++ }
                            RowDivider()
                            SliderRow(tr("Чувствительность X", "Sensitivity X"), Icons.Filled.SwapHoriz, "touchCamera.sensX",
                                0.2f, 4f, 0.1f, 1f, { String.format("%.1fx", it) }, camOn, resetVersion) {}
                            RowDivider()
                            SliderRow(tr("Чувствительность Y", "Sensitivity Y"), Icons.Filled.SwapVert, "touchCamera.sensY",
                                0.2f, 4f, 0.1f, 1f, { String.format("%.1fx", it) }, camOn, resetVersion) {}
                            RowDivider()
                            SliderRow(tr("Ускорение", "Acceleration"), Icons.Filled.Bolt, "touchCamera.accel",
                                0f, 1f, 0.05f, 0.35f, { String.format("%.0f%%", it * 100) }, camOn, resetVersion) {}
                            RowDivider()
                            SliderRow(tr("Плавность", "Smoothing"), Icons.Filled.GraphicEq, "touchCamera.smoothing",
                                0f, 0.9f, 0.05f, 0.2f, { String.format("%.0f%%", it * 100) }, camOn, resetVersion) {}
                            RowDivider()
                            SliderRow(tr("Мёртвая зона игры", "Game deadzone"), Icons.Filled.GpsFixed, "touchCamera.deadzone",
                                0f, 0.4f, 0.02f, 0.18f, { String.format("%.0f%%", it * 100) }, camOn, resetVersion) {}
                            RowDivider()
                            SliderRow(tr("Макс. скорость", "Max speed"), Icons.Filled.Speed, "touchCamera.maxOutput",
                                0.4f, 1f, 0.05f, 1f, { String.format("%.0f%%", it * 100) }, camOn, resetVersion) {}
                            RowDivider()
                            SliderRow(tr("Ширина зоны", "Zone width"), Icons.Filled.Tune, "touchCamera.zone",
                                0.3f, 0.8f, 0.05f, 0.5f, { String.format("%.0f%%", it * 100) }, camOn, resetVersion) {}
                        }
                    }
                    SettingsSection(tr("Экранный геймпад", "On-screen gamepad")) {
                        SwitchRow(tr("Вибрация", "Vibration"), tr("Кнопки экрана и отдача из игры", "Screen buttons and game rumble"),
                            "tapHaptics", true, Icons.Filled.Vibration, resetVersion)
                        RowDivider()
                        SwitchRow(tr("Подсветка DualShock 4", "DualShock 4 light bar"), tr("Свечение за кнопками цветом контроллера", "Glow behind the buttons in the controller color"),
                            "lightbarEnabled", true, Icons.Filled.Lightbulb, resetVersion)
                    }
                    SettingsSection(tr("Шаблоны раскладки", "Layout templates")) {
                        for (i in 0 until LayoutTemplates.count) {
                            if (i > 0) RowDivider()
                            val active = i == LayoutTemplates.activeIndex
                            RowView("${i + 1}. " + LayoutTemplates.name(i),
                                icon = if (active) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked,
                                iconTint = if (active) Theme.accent else Theme.textTertiary,
                                subtitle = LayoutTemplates.details(i),
                                badgeText = if (active) tr("Активна", "Active") else null,
                                showsChevron = true, onClick = { templateIndex = i })
                        }
                    }
                    SettingsSection(tr("Раскладка", "Layout")) {
                        RowView(tr("Редактировать раскладку", "Edit Layout"), icon = Icons.Filled.Edit,
                            subtitle = tr("Перетаскивание, размер, прозрачность кнопок", "Drag, resize, button opacity"),
                            showsChevron = true, onClick = { modal = Modal.LAYOUT })
                        RowDivider()
                        RowView(tr("Сбросить раскладку", "Reset Layout"), icon = Icons.Filled.RestartAlt, iconTint = Theme.destructive,
                            titleColor = Theme.destructive, subtitle = tr("По умолчанию", "Default"),
                            onClick = { confirmResetLayout = true })
                    }
                }

                SettingsPage.GYROSCOPE -> {
                    val enabled = inputManager.isGyroSteeringEnabled || inputManager.gamepadGyroEnabled
                    SettingsSection(tr("Гироскоп телефона", "Phone gyroscope")) {
                        RowView(tr("Гироскоп", "Gyroscope"), icon = Icons.Filled.ScreenRotation, trailing = {
                            C4Select(
                                options = listOf(tr("Выкл", "Off"), tr("Левый стик", "Left Stick"), tr("Правый стик", "Right Stick")),
                                selectedIndex = gyroSelectionIndex(),
                                onSelect = { index ->
                                    when (index) {
                                        1 -> inputManager.setGyroSteering(InputManager.GyroTarget.LEFT)
                                        2 -> inputManager.setGyroSteering(InputManager.GyroTarget.RIGHT)
                                        else -> inputManager.setGyroSteering(null)
                                    }
                                    tick++
                                },
                            )
                        })
                        RowDivider()
                        RowView(tr("Калибровать ноль", "Calibrate Zero"), icon = Icons.Filled.AddCircleOutline,
                            subtitle = tr("Текущее положение телефона = прямо", "Current phone position = straight"),
                            showsChevron = true, onClick = {
                                inputManager.calibrateGyroSteeringZero()
                                toast.show(tr("Ноль откалиброван: текущее положение = прямо", "Zero calibrated: current position = straight"))
                            })
                    }
                    SettingsSection(tr("Параметры", "Parameters")) {
                        SliderRow(tr("Чувствительность", "Sensitivity"), Icons.Filled.Tune, "gyroSteeringSensitivity",
                            0.1f, 3.0f, 0.1f, 1.0f, { String.format("%.1fx", it) }, enabled, resetVersion) {
                            inputManager.setGyroSteeringSensitivity(it.toDouble())
                        }
                        RowDivider()
                        SliderRow(tr("Мёртвая зона", "Deadzone"), Icons.Filled.GpsFixed, "gyroSteeringDeadzone",
                            0f, 0.3f, 0.01f, 0.05f, { String.format("%.0f°", it * 180 / Math.PI) }, enabled, resetVersion) {
                            inputManager.setGyroSteeringDeadzone(it.toDouble())
                        }
                        RowDivider()
                        SliderRow(tr("Сглаживание", "Smoothing"), Icons.Filled.GraphicEq, "gyroSteeringSmoothing",
                            0f, 0.99f, 0.01f, 0.85f, { String.format("%.0f%%", it * 100) }, enabled, resetVersion) {
                            inputManager.setGyroSteeringSmoothing(it.toDouble())
                        }
                    }
                    SettingsSection(tr("Геймпад", "Gamepad")) {
                        RowView(tr("Гироскоп геймпада", "Gamepad Gyroscope"), icon = Icons.Filled.SportsEsports,
                            subtitle = tr("Устройства → Геймпад", "Devices → Gamepad"),
                            showsChevron = true, onClick = { modal = Modal.GAMEPAD })
                    }
                }

                SettingsPage.DEVICES -> {
                    SettingsSection(tr("Устройства ввода", "Input devices")) {
                        val pad = inputManager.connectedGamepad
                        val kb = inputManager.connectedKeyboard
                        val mouse = inputManager.connectedMouse
                        RowView(tr("Геймпад", "Gamepad"), icon = Icons.Filled.SportsEsports,
                            subtitle = pad?.name ?: tr("Не подключен", "Not connected"),
                            statusDot = if (pad != null) Theme.systemGreen else Theme.textTertiary,
                            showsChevron = true, onClick = { modal = Modal.GAMEPAD })
                        RowDivider()
                        RowView(tr("Клавиатура", "Keyboard"), icon = Icons.Filled.Keyboard,
                            subtitle = kb?.name ?: tr("Не подключена", "Not connected"),
                            statusDot = if (kb != null) Theme.systemGreen else Theme.textTertiary,
                            showsChevron = true, onClick = { modal = Modal.KEYMAP })
                        RowDivider()
                        RowView(tr("Мышь", "Mouse"), icon = Icons.Filled.Mouse,
                            subtitle = mouse?.name ?: tr("Не подключена", "Not connected"),
                            statusDot = if (mouse != null) Theme.systemGreen else Theme.textTertiary,
                            valueBadge = mouseModeText(), showsChevron = true, onClick = {
                                val newMode = if (InputManager.MouseMode.current == InputManager.MouseMode.SHOOTER) InputManager.MouseMode.RACING else InputManager.MouseMode.SHOOTER
                                newMode.select()
                                tick++
                                toast.show(if (newMode == InputManager.MouseMode.SHOOTER) tr("Режим: Шутер", "Mode: Shooter") else tr("Режим: Гонки", "Mode: Racing"))
                            })
                    }
                    SettingsSection(tr("Клавиатура", "Keyboard")) {
                        SwitchRow(tr("WASD → левый стик", "WASD → Left Stick"), tr("Выкл: WASD работает как крестовина", "Off: WASD works as the D-pad"),
                            "keyboardWASDStick", true, Icons.Filled.Keyboard, resetVersion) { on ->
                            inputManager.setKeyboardWASDStick(on)
                        }
                        RowDivider()
                        RowView(tr("Назначенные клавиши", "Assigned Keys"), icon = Icons.AutoMirrored.Filled.FormatListBulleted,
                            subtitle = tr("Стандартная раскладка как в GTA V на ПК", "Default layout like GTA V on PC"),
                            showsChevron = true, onClick = { modal = Modal.KEYMAP })
                    }
                    SettingsSection(tr("Проверка", "Check")) {
                        RowView(tr("Тест ввода / Оборудования", "Input / Hardware Test"), icon = Icons.Filled.Tune,
                            showsChevron = true, onClick = { modal = Modal.TEST })
                    }
                }

                SettingsPage.GENERAL -> {
                    val languages = AppLanguage.entries
                    SettingsSection(tr("Язык", "Language")) {
                        RowView(tr("Язык интерфейса", "Interface Language"), icon = Icons.Filled.Language, trailing = {
                            C4Select(
                                options = languages.map { it.title },
                                selectedIndex = languages.indexOf(AppLanguage.current).coerceAtLeast(0),
                                onSelect = { index ->
                                    val language = languages[index]
                                    if (language != AppLanguage.current) {
                                        language.select()
                                        resetVersion++
                                        toast.show(tr("Язык изменён", "Language changed"))
                                    }
                                },
                            )
                        })
                    }
                    SettingsSection(tr("Оформление", "Appearance")) {
                        RowView(tr("Тема", "Theme"), icon = Icons.Filled.Contrast, trailing = {
                            C4Select(
                                options = listOf(tr("Чёрная", "Black"), tr("Белая", "White")),
                                selectedIndex = if (Theme.light) 1 else 0,
                                onSelect = { index ->
                                    if ((index == 1) != Theme.light) {
                                        Theme.set(index == 1)
                                        toast.show(tr("Тема изменена", "Theme changed"))
                                    }
                                },
                            )
                        })
                    }
                    SettingsSection(tr("Дополнительно", "Advanced")) {
                        SwitchRow(tr("Логирование", "Logging"), tr("Сохранять логи для отладки", "Save logs for debugging"),
                            "loggingEnabled", false, Icons.Filled.Description, resetVersion)
                        RowDivider()
                        RowView(tr("Версия приложения", "App Version"), icon = Icons.Filled.Info,
                            subtitle = versionText(), valueBadge = BuildConfig.VERSION_NAME)
                        RowDivider()
                        RowView(tr("Обновления", "Updates"), icon = Icons.Filled.SystemUpdate,
                            subtitle = if (updates.checking) tr("Проверка…", "Checking…") else tr("Проверить новую версию", "Check for a new version"),
                            showsChevron = true, onClick = { updates.run(manual = true) })
                        RowDivider()
                        RowView(tr("Что нового", "What's new"), icon = Icons.Filled.Info,
                            subtitle = tr("Изменения этой версии", "Changes in this version"),
                            showsChevron = true, onClick = { showWhatsNew = true })
                    }
                    SettingsSection(tr("Сброс", "Reset")) {
                        RowView(tr("Сбросить всё", "Reset All"), icon = Icons.Filled.Delete, iconTint = Theme.destructive,
                            titleColor = Theme.destructive,
                            subtitle = tr("Раскладка, прозрачность, назначения клавиш, настройки гиро", "Layout, opacity, key mappings, gyro settings"),
                            onClick = { confirmResetAll = true })
                    }
                }
            }
            Spacer(Modifier.height(24.dp))
        }

        ToastHost(toast, holdMs = 1800, modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 24.dp, start = 24.dp, end = 24.dp)) { text ->
            val shape = RoundedCornerShape(20.dp)
            Box(
                Modifier.clip(shape).background(Theme.surface).border(Dp.Hairline, Theme.border, shape)
                    .padding(horizontal = 16.dp, vertical = 11.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(text, color = Theme.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium, textAlign = TextAlign.Center)
            }
        }
    }

    when (modal) {
        Modal.GAMEPAD -> GamepadSettingsScreen(onDone = { modal = null })
        Modal.KEYMAP -> KeyMappingScreen(onDone = { modal = null })
        Modal.TEST -> InputTestScreen(onDone = { modal = null })
        Modal.LAYOUT -> LayoutEditorScreen(app, onClose = { modal = null })
        null -> {}
    }

    if (confirmResetLayout) {
        AlertList(
            title = null,
            message = tr("Вернуть активную раскладку («${LayoutTemplates.name(LayoutTemplates.activeIndex)}») к исходной?",
                "Restore the active layout (“${LayoutTemplates.name(LayoutTemplates.activeIndex)}”) to its default?"),
            actions = listOf(
                AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
                AlertAction(tr("Сбросить", "Reset"), ActionStyle.DESTRUCTIVE) {
                    LayoutTemplates.resetSlot(LayoutTemplates.activeIndex)
                    toast.show(tr("Раскладка сброшена", "Layout reset"))
                },
            ),
            onDismiss = { confirmResetLayout = false },
        )
    }
    templateIndex?.let { i ->
        TemplateActionsDialog(i, onChanged = { msg -> resetVersion++; tick++; if (msg != null) toast.show(msg) },
            onRename = { renameIndex = i }, onDismiss = { templateIndex = null })
    }
    renameIndex?.let { i ->
        RenameDialog(i, onSaved = { resetVersion++; tick++ }, onDismiss = { renameIndex = null })
    }
    UpdateUi(updates, appContext)
    if (showWhatsNew) WhatsNewDialog(onDone = { showWhatsNew = false })
    if (confirmResetAll) {
        AlertList(
            title = tr("Сбросить все настройки?", "Reset All Settings?"),
            message = tr("Это вернёт раскладку, прозрачность кнопок и назначения клавиш к стандартным.",
                "This will reset layout, button opacity, and key mappings to defaults."),
            actions = listOf(
                AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
                AlertAction(tr("Сбросить всё", "Reset All"), ActionStyle.DESTRUCTIVE) {
                    LayoutTemplates.resetAll()
                    InputManager.setupDefaultKeyMapping()
                    InputManager.resetGyroSteeringSettings()
                    InputManager.setCameraInvert(x = false, y = false)
                    InputManager.setKeyboardWASDStick(true)
                    Prefs.putBool("tapHaptics", true)
                    Prefs.putBool("lightbarEnabled", true)
                    TouchCamera.reset()
                    // Rebuild so every switch and slider shows the restored values.
                    resetVersion++
                    toast.show(tr("Все настройки сброшены", "All settings reset"))
                },
            ),
            onDismiss = { confirmResetAll = false },
        )
    }
}

private fun gyroSummary(): String {
    if (!InputManager.isGyroSteeringEnabled) return tr("Выкл", "Off")
    return if (InputManager.gyroSteeringTarget == InputManager.GyroTarget.LEFT) tr("Левый стик", "Left Stick") else tr("Правый стик", "Right Stick")
}

private fun gyroSelectionIndex(): Int {
    if (!InputManager.isGyroSteeringEnabled) return 0
    return if (InputManager.gyroSteeringTarget == InputManager.GyroTarget.LEFT) 1 else 2
}

private fun mouseModeText(): String =
    if (InputManager.MouseMode.current == InputManager.MouseMode.SHOOTER) tr("Режим: Шутер", "Mode: Shooter")
    else tr("Режим: Гонки (W газ, S тормоз)", "Mode: Racing (W gas, S brake)")

@Composable
private fun CategoryRow(icon: ImageVector, title: String, subtitle: String, onClick: () -> Unit) {
    RowView(title, icon = icon, iconTint = Theme.accent, subtitle = subtitle, showsChevron = true, onClick = onClick)
}

@Composable
private fun TopBar(page: SettingsPage, onBack: () -> Unit, onInfo: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().height(56.dp)
            .background(Theme.surfaceElevated.copy(alpha = 0.92f))
            .border(Dp.Hairline, Theme.border)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier.clip(RoundedCornerShape(20.dp)).background(Theme.accent).clickable(onClick = onBack)
                .padding(horizontal = 14.dp, vertical = 7.dp),
        ) {
            Text("‹ " + (if (page == SettingsPage.ROOT) tr("Назад", "Back") else SettingsPage.ROOT.title),
                color = Theme.onAccent, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
        Text(page.title, color = Theme.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
        if (page == SettingsPage.ROOT) IconButton32(Icons.Filled.Info, onInfo) else Spacer(Modifier.size(32.dp))
    }
}

@Composable
private fun IconButton32(icon: ImageVector, onClick: () -> Unit) {
    Box(
        Modifier.size(32.dp).clip(CircleShape).background(Theme.surface.copy(alpha = 0.5f))
            .border(Dp.Hairline, Theme.border, CircleShape).clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, null, tint = Theme.textPrimary, modifier = Modifier.size(18.dp)) }
}

@Composable
private fun ConnectionBanner(app: AppController, rtt: Int?) {
    val client = app.client
    val state = client.state
    val (text, dot) = when (state) {
        is PS4Client.State.Connected -> "${tr("Подключено", "Connected")} · PS4: ${client.host}" to Theme.systemGreen
        is PS4Client.State.Connecting, is PS4Client.State.Reconnecting -> tr("Подключение…", "Connecting…") to Theme.systemYellow
        else -> tr("Нет связи", "Offline") to Theme.textTertiary
    }
    val shape = RoundedCornerShape(16.dp)
    Row(
        Modifier.fillMaxWidth().padding(horizontal = Theme.settingsSideMargin)
            .clip(shape).background(Theme.surface).border(Dp.Hairline, Theme.border, shape)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.size(28.dp).clip(RoundedCornerShape(8.dp)).background(Theme.accent.copy(alpha = 0.15f)), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.SportsEsports, null, tint = Theme.accent, modifier = Modifier.size(18.dp))
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(tr("Статус подключения", "Connection Status"), color = Theme.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                Text(text, color = Theme.textTertiary, fontSize = 12.sp, maxLines = 1)
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(8.dp).clip(CircleShape).background(dot))
            Text(if (rtt != null) "$rtt " + tr("мс", "ms") else "—", color = Theme.textSecondary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            IconButton32(Icons.Filled.Refresh) {
                client.wantedPad?.let { client.leave(it) }
                app.showPads()
            }
        }
    }
}
