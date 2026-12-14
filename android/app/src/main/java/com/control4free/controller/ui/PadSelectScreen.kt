package com.control4free.controller.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.control4free.controller.AppController
import com.control4free.controller.PS4Client
import com.control4free.controller.PadInfo
import com.control4free.controller.tr

private fun describe(info: PadInfo): String {
    if (info.clients == 1 && !info.mine) return tr("Занят на другом устройстве", "In use on another device")
    return when (info.state) {
        "free" -> tr("Свободен", "Free")
        "connecting" -> tr("Создаётся…", "Being created…")
        "select" -> tr("Ждёт выбора пользователя", "Waiting for a user")
        "ready" -> if (info.user.isEmpty()) tr("Готов", "Ready") else info.user
        "paused" -> tr("Пауза", "Paused")
        "error" -> tr("Ошибка", "Error")
        else -> info.state
    }
}

@Composable
fun PadSelectScreen(app: AppController) {
    val client = app.client
    var tick by remember { mutableIntStateOf(0) }
    var message by remember { mutableStateOf("") }
    var messageColor by remember { mutableStateOf(Theme.warning) }
    var spinning by remember { mutableStateOf(false) }
    var claiming by remember { mutableStateOf(false) }

    DisposableEffect(Unit) {
        client.onStatus = { tick++ }
        client.onState = { state ->
            when (state) {
                is PS4Client.State.Reconnecting -> message = tr("Переподключение к PS4…", "Reconnecting to the PS4…")
                is PS4Client.State.Connected -> message = ""
                else -> {}
            }
        }
        onDispose { }
    }

    @Suppress("UNUSED_VARIABLE") val ignored = tick // re-read the pad list whenever the status changes

    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(tr("Выберите контроллер", "Choose a controller"), color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)

            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                for (i in 0 until 4) {
                    val info = client.pads.firstOrNull { it.pad == i }
                    val name = info?.name?.ifEmpty { null } ?: "Controller ${i + 1}"
                    val detail = info?.let { describe(it) } ?: "…"
                    val enabled = !claiming && (info?.let { !(it.clients == 1 && !it.mine) } ?: false)
                    C4Button(
                        text = "$name\n$detail",
                        fontSize = 16,
                        height = 110.dp,
                        enabled = enabled,
                        modifier = Modifier.weight(1f),
                        onClick = {
                            messageColor = Color.White.copy(alpha = 0.8f)
                            message = tr("Создаю контроллер на PS4… это может занять до 20 секунд.",
                                "Creating the controller on the PS4… this can take up to 20 seconds.")
                            spinning = true
                            claiming = true
                            client.claim(i) { error ->
                                spinning = false
                                claiming = false
                                if (error != null) {
                                    messageColor = Theme.warning
                                    message = error
                                    tick++
                                } else {
                                    app.showController()
                                }
                            }
                        },
                    )
                }
            }

            if (spinning) C4Spinner(Modifier.height(32.dp))
            Text(message, color = messageColor, fontSize = 14.sp, textAlign = TextAlign.Center)

            C4Button(tr("Отключиться", "Disconnect"), onClick = { app.showConnect(autoConnect = false) }, height = 44.dp, modifier = Modifier.width(200.dp))
        }
    }
}
