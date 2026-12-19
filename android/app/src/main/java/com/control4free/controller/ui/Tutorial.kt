package com.control4free.controller.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.control4free.controller.tr

/**
 * The first time in a game: three short screens over the pad. It points at the "⋯" status button (many people do
 * not know it opens the menu), the swipe area of the touch camera and the menu's other tools.
 */
@Composable
fun Tutorial(onDone: () -> Unit) {
    var step by remember { mutableIntStateOf(0) }
    val last = 2
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.72f)).clickable(enabled = true, onClick = {}),
    ) {
        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            when (step) {
                0 -> { // the menu button, top center
                    Box(
                        Modifier.align(Alignment.TopCenter).padding(top = 2.dp)
                            .clip(RoundedCornerShape(11.dp)).border(2.dp, Color.Yellow, RoundedCornerShape(11.dp))
                            .padding(horizontal = 10.dp, vertical = 3.dp),
                    ) { Text("● …   ⋯", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Medium) }
                    Text("▲", color = Color.Yellow, fontSize = 26.sp, modifier = Modifier.align(Alignment.TopCenter).padding(top = 28.dp))
                }
                1 -> { // the free area on the right
                    Box(
                        Modifier.align(Alignment.CenterEnd).fillMaxHeight(0.8f).fillMaxWidth(0.4f).padding(end = 6.dp)
                            .clip(RoundedCornerShape(16.dp)).background(Color.Yellow.copy(alpha = 0.12f))
                            .border(2.dp, Color.Yellow, RoundedCornerShape(16.dp)),
                        contentAlignment = Alignment.Center,
                    ) { Text("👆 ⇄", color = Color.White, fontSize = 30.sp) }
                }
            }

            val (title, text) = when (step) {
                0 -> tr("Меню игры", "The game menu") to
                    tr("Нажмите на строку со статусом вверху экрана («⋯»), и откроется меню: гироскоп, сенсорная камера, редактор кнопок, настройки, смена контроллера и отключение.",
                        "Tap the status line at the top of the screen (\"⋯\") to open the menu: gyroscope, touch camera, button editor, settings, change controller and disconnect.")
                1 -> tr("Сенсорная камера", "Touch camera") to
                    tr("Проведите пальцем по свободному месту в правой части экрана, и камера повернётся. Чем быстрее палец, тем быстрее камера. Остановили палец, остановилась и камера. Кнопки это не мешает.",
                        "Swipe a finger on the free area on the right side of the screen to look around. Faster finger, faster camera; stop the finger and the camera stops. Buttons keep working.")
                else -> tr("Под себя", "Make it yours") to
                    tr("В меню «⋯» можно перетащить и изменить размер кнопок, включить гироскоп вместо стика и настроить чувствительность камеры. Подсветку и вибрацию можно отключить в Настройках. Это обучение можно открыть снова из меню.",
                        "In the \"⋯\" menu you can move and resize buttons, use the gyroscope as a stick and tune the camera sensitivity. The light and vibration can be switched off in Settings. You can open this tutorial again from the menu.")
            }
            Column(
                Modifier.align(if (step == 1) Alignment.CenterStart else Alignment.Center)
                    .padding(start = if (step == 1) 16.dp else 0.dp)
                    .widthIn(max = 460.dp).fillMaxWidth(if (step == 1) 0.5f else 0.8f)
                    .clip(RoundedCornerShape(14.dp)).background(Theme.surfaceElevated).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp), horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(title, color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                Text(text, color = Color.White.copy(alpha = 0.9f), fontSize = 14.sp, textAlign = TextAlign.Center)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("${step + 1} / ${last + 1}", color = Color.White.copy(alpha = 0.6f), fontSize = 13.sp)
                    if (step < last) SmallButton(tr("Пропустить", "Skip"), onDone)
                    SmallButton(if (step < last) tr("Далее", "Next") else tr("Понятно", "Got it"),
                        { if (step < last) step++ else onDone() }, background = Theme.accent)
                }
            }
        }
    }
}
