package com.control4free.controller.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.control4free.controller.InputManager
import com.control4free.controller.Kind
import com.control4free.controller.tr

private val keyNames: Map<String, String> = buildMap {
    for (c in 'A'..'Z') put("Key$c", c.toString())
    for (d in 0..9) put("Digit$d", d.toString())
    for (f in 1..12) put("F$f", "F$f")
    putAll(mapOf(
        "Space" to "Space", "Enter" to "Enter", "Escape" to "Esc", "Tab" to "Tab",
        "ShiftLeft" to "L-Shift", "ShiftRight" to "R-Shift",
        "ControlLeft" to "L-Ctrl", "ControlRight" to "R-Ctrl",
        "AltLeft" to "L-Alt", "AltRight" to "R-Alt",
        "MetaLeft" to "L-Cmd", "MetaRight" to "R-Cmd",
        "ArrowUp" to "↑", "ArrowDown" to "↓", "ArrowLeft" to "←", "ArrowRight" to "→",
        "Backspace" to "Backspace", "Minus" to "-", "Equal" to "=",
        "BracketLeft" to "[", "BracketRight" to "]", "Backslash" to "\\",
        "Semicolon" to ";", "Quote" to "'", "Backquote" to "`",
        "Comma" to ",", "Period" to ".", "Slash" to "/", "CapsLock" to "Caps",
    ))
}

private fun formatKeyCode(code: String): String = keyNames[code] ?: code

/** Keyboard key mapping editor (KeyMappingViewController). */
@Composable
fun KeyMappingScreen(onDone: () -> Unit) {
    var rev by remember { mutableIntStateOf(0) }
    var pickerFor by remember { mutableStateOf<String?>(null) } // key code, or ADD_ROW
    var addKind by remember { mutableStateOf(Kind.CROSS) }
    var lastKey by remember { mutableStateOf<String?>(null) }
    var resetConfirm by remember { mutableStateOf(false) }
    val allKinds = remember(com.control4free.controller.Lang.override) {
        Kind.entries.filter { !it.isStick }.sortedBy { it.title }
    }

    // Listen for key presses while the screen is open (the "add mapping" row).
    DisposableEffect(Unit) {
        InputManager.keyCapture = { code ->
            lastKey = code
            InputManager.setKeyMapping(code, addKind)
            rev++
        }
        onDispose { InputManager.keyCapture = null }
    }
    // keep the capture lambda in sync with the chosen kind
    DisposableEffect(addKind) {
        InputManager.keyCapture = { code ->
            lastKey = code
            InputManager.setKeyMapping(code, addKind)
            rev++
        }
        onDispose { }
    }

    @Suppress("UNUSED_VARIABLE") val r = rev
    val mappings = InputManager.getKeyMapping().entries.map { it.key to it.value }.sortedBy { it.first }

    ModalScaffold(
        title = tr("Клавиатура", "Keyboard"),
        onDone = onDone,
        right = {
            Text(tr("Сброс", "Reset"), color = Theme.systemBlue, fontSize = 17.sp,
                modifier = Modifier.clickable { resetConfirm = true })
        },
    ) {
        LazyColumn(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
            item { SectionHeader(tr("Назначенные клавиши", "Assigned Keys")) }
            items(mappings, key = { it.first }) { (code, kind) ->
                MappingRow(
                    keyLabel = formatKeyCode(code), kindTitle = kind.title,
                    onKind = { pickerFor = code },
                    onDelete = { InputManager.setKeyMapping(code, null); rev++ },
                )
            }
            item { SectionHeader(tr("Добавить назначение", "Add Mapping")) }
            item {
                MappingRow(
                    keyLabel = lastKey?.let { formatKeyCode(it) } ?: tr("Нажмите клавишу…", "Press a key…"),
                    kindTitle = addKind.title,
                    onKind = { pickerFor = ADD_ROW },
                    onDelete = null,
                )
            }
        }
    }

    pickerFor?.let { target ->
        AlertList(
            title = tr("Выберите действие", "Choose action"), message = null,
            actions = buildList {
                add(AlertAction(tr("— Не назначено —", "— Unassigned —"), ActionStyle.DESTRUCTIVE) {
                    if (target != ADD_ROW) { InputManager.setKeyMapping(target, null); rev++ }
                })
                for (k in allKinds) add(AlertAction(k.title) {
                    if (target == ADD_ROW) addKind = k else { InputManager.setKeyMapping(target, k); rev++ }
                })
                add(AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL))
            },
            onDismiss = { pickerFor = null },
        )
    }
    if (resetConfirm) {
        AlertList(
            title = tr("Сбросить маппинг?", "Reset key mapping?"),
            message = tr("Все назначения клавиш вернутся к стандартным.", "All key assignments will return to defaults."),
            actions = listOf(
                AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
                AlertAction(tr("Сбросить", "Reset"), ActionStyle.DESTRUCTIVE) { InputManager.setupDefaultKeyMapping(); rev++ },
            ),
            onDismiss = { resetConfirm = false },
        )
    }
}

private const val ADD_ROW = "\u0000add"

@Composable
private fun SectionHeader(text: String) {
    Text(text, color = Theme.textTertiary, fontSize = 13.sp, modifier = Modifier.padding(start = 16.dp, top = 18.dp, bottom = 6.dp))
}

@Composable
private fun MappingRow(keyLabel: String, kindTitle: String, onKind: () -> Unit, onDelete: (() -> Unit)?) {
    Row(
        Modifier.fillMaxWidth().height(56.dp).background(Color.White.copy(alpha = 0.05f)).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(keyLabel, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium, modifier = Modifier.width(120.dp), maxLines = 1)
        Box(Modifier.weight(1f).clickable(onClick = onKind).padding(vertical = 8.dp), contentAlignment = Alignment.CenterEnd) {
            Text(kindTitle, color = Theme.accent, fontSize = 15.sp, fontWeight = FontWeight.Medium, textAlign = TextAlign.End, maxLines = 1)
        }
        if (onDelete != null) {
            Text("✕", color = Color(1f, 0.4f, 0.4f), fontSize = 18.sp, fontWeight = FontWeight.Medium,
                textAlign = TextAlign.Center, modifier = Modifier.width(30.dp).clickable(onClick = onDelete))
        } else {
            Box(Modifier.width(30.dp))
        }
    }
}
