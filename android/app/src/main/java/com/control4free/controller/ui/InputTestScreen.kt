package com.control4free.controller.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.control4free.controller.InputManager
import com.control4free.controller.tr
import kotlinx.coroutines.delay

/** Gamepad, keyboard and mouse test: live values of every connected input device. */
@Composable
fun InputTestScreen(onDone: () -> Unit) {
    var tick by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(33)
            tick++
        }
    }
    @Suppress("UNUSED_VARIABLE") val observe = tick

    ModalScaffold(title = tr("Тест ввода", "Input Test"), onDone = onDone) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp)) {
            for (block in listOf(InputManager.gamepadTestLines(), InputManager.keyboardTestLines(), InputManager.mouseTestLines())) {
                Text(
                    block.joinToString("\n"),
                    color = Color.White.copy(alpha = 0.9f), fontSize = 14.sp, fontFamily = FontFamily.Monospace,
                    textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
                )
                androidx.compose.foundation.layout.Spacer(Modifier.height(24.dp))
            }
        }
    }
}
