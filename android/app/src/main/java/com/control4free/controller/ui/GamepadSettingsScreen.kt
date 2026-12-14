package com.control4free.controller.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ScreenRotation
import androidx.compose.material.icons.filled.SportsEsports
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.Tune
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.control4free.controller.InputManager
import com.control4free.controller.tr
import kotlinx.coroutines.delay

/**
 * Settings -> Devices -> Gamepad: status of the connected gamepad, the gamepad's own gyroscope
 * (drives the right stick) and the test screen.
 */
@Composable
fun GamepadSettingsScreen(onDone: () -> Unit) {
    var tick by remember { mutableIntStateOf(0) }
    var showTest by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(1000)
            tick++
        }
    }
    @Suppress("UNUSED_VARIABLE") val observe = tick
    val im = InputManager

    ModalScaffold(title = tr("Геймпад", "Gamepad"), onDone = onDone) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp)) {
            val pad = im.connectedGamepad
            SettingsSection(tr("Устройство", "Device")) {
                RowView(
                    tr("Геймпад", "Gamepad"), icon = Icons.Filled.SportsEsports,
                    subtitle = pad?.name ?: tr("Не подключен", "Not connected"),
                    statusDot = if (pad != null) Theme.systemGreen else Theme.textTertiary,
                )
                RowDivider()
                RowView(
                    tr("Датчики движения", "Motion sensors"), icon = Icons.Filled.ScreenRotation,
                    subtitle = if (pad != null) {
                        if (im.gamepadHasMotion) tr("Доступны", "Available") else tr("Недоступны у этого геймпада", "Not available on this gamepad")
                    } else tr("Нужен подключённый геймпад", "A connected gamepad is needed"),
                )
            }
            SettingsSection(tr("Гироскоп геймпада", "Gamepad Gyroscope")) {
                SwitchRow(
                    tr("Гироскоп → правый стик", "Gyro → Right Stick"),
                    tr("Датчики самого геймпада (DualShock 4 / DualSense) водят камеру", "The gamepad's own motion sensors (DualShock 4 / DualSense) move the camera"),
                    "gamepadGyroEnabled", false, Icons.Filled.SportsEsports,
                ) { im.setGamepadGyroEnabled(it) }
                RowDivider()
                SwitchRow(
                    tr("Инверсия по X", "Invert X"), tr("Если камера поворачивается не в ту сторону", "If the camera turns the wrong way"),
                    "gamepadGyroInvertX", false, Icons.Filled.SwapHoriz,
                ) { im.setGamepadGyroInvert(x = it, y = im.gamepadGyroInvertY) }
                RowDivider()
                SwitchRow(
                    tr("Инверсия по Y", "Invert Y"), tr("Если камера смотрит вверх/вниз наоборот", "If the camera looks up/down the wrong way"),
                    "gamepadGyroInvertY", false, Icons.Filled.SwapVert,
                ) { im.setGamepadGyroInvert(x = im.gamepadGyroInvertX, y = it) }
            }
            SettingsSection(tr("Проверка", "Check")) {
                RowView(tr("Тест геймпада", "Gamepad Test"), icon = Icons.Filled.Tune, showsChevron = true, onClick = { showTest = true })
            }
        }
    }
    if (showTest) InputTestScreen(onDone = { showTest = false })
}
