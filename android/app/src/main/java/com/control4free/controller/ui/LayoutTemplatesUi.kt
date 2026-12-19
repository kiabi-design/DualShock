package com.control4free.controller.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import com.control4free.controller.LayoutTemplates
import com.control4free.controller.tr

/** Alert with a text field and Cancel / Save (the "Layout name" alert of the iOS app). */
@Composable
fun RenameDialog(index: Int, onSaved: () -> Unit, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf(LayoutTemplates.name(index)) }
    Dialog(onDismissRequest = onDismiss) {
        Surface(shape = RoundedCornerShape(14.dp), color = Theme.surfaceElevated, modifier = Modifier.widthIn(max = 300.dp).fillMaxWidth()) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(tr("Название раскладки", "Layout name"), color = Theme.textPrimary, fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                BasicTextField(
                    value = text, onValueChange = { text = it.take(24) }, singleLine = true,
                    textStyle = TextStyle(color = Theme.textPrimary, fontSize = 17.sp),
                    cursorBrush = SolidColor(Theme.textPrimary),
                    modifier = Modifier.fillMaxWidth().background(Theme.ink(0.1f), RoundedCornerShape(8.dp)).padding(10.dp),
                )
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                    SmallButton(tr("Отмена", "Cancel"), onDismiss)
                    SmallButton(tr("Сохранить", "Save"), {
                        LayoutTemplates.setName(text, index)
                        onSaved()
                        onDismiss()
                    }, background = Theme.accent)
                }
            }
        }
    }
}

/** Tap on a template in Settings: Use / Rename / Reset to default. */
@Composable
fun TemplateActionsDialog(index: Int, onChanged: (String?) -> Unit, onRename: () -> Unit, onDismiss: () -> Unit) {
    AlertList(
        title = "${index + 1}. " + LayoutTemplates.name(index),
        message = LayoutTemplates.details(index),
        actions = listOf(
            AlertAction(tr("Применить", "Use")) {
                LayoutTemplates.select(index)
                onChanged(tr("Раскладка: ", "Layout: ") + LayoutTemplates.name(index))
            },
            AlertAction(tr("Переименовать", "Rename")) { onRename() },
            AlertAction(tr("Сбросить к исходной", "Reset to default"), ActionStyle.DESTRUCTIVE) {
                LayoutTemplates.resetSlot(index)
                onChanged(tr("Шаблон сброшен", "Template reset"))
            },
            AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
        ),
        onDismiss = onDismiss,
    )
}

/** The in-game "Layouts" panel: tap to switch, hold to rename. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun LayoutsPicker(onPicked: (String) -> Unit, onDismiss: () -> Unit) {
    var version by remember { mutableStateOf(0) }
    var renameIndex by remember { mutableStateOf<Int?>(null) }
    renameIndex?.let { i ->
        RenameDialog(i, onSaved = { version++ }, onDismiss = { renameIndex = null })
        return
    }
    @Suppress("UNUSED_VARIABLE") val observe = version
    Dialog(onDismissRequest = onDismiss) {
        Surface(shape = RoundedCornerShape(14.dp), color = Theme.surfaceElevated, modifier = Modifier.widthIn(max = 340.dp).fillMaxWidth()) {
            Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()).padding(vertical = 12.dp)) {
                Text(tr("Раскладки", "Layouts"), color = Theme.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                Text(tr("Нажмите, чтобы выбрать · удерживайте, чтобы переименовать", "Tap to switch · hold to rename"),
                    color = Theme.textTertiary, fontSize = 12.sp, textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp))
                for (i in 0 until LayoutTemplates.count) {
                    val active = i == LayoutTemplates.activeIndex
                    Row(
                        Modifier.fillMaxWidth().combinedClickable(
                            onClick = {
                                LayoutTemplates.select(i)
                                onPicked(tr("Раскладка: ", "Layout: ") + LayoutTemplates.name(i))
                                onDismiss()
                            },
                            onLongClick = { renameIndex = i },
                        ).padding(horizontal = 16.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        androidx.compose.material3.Icon(
                            if (active) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, null,
                            tint = if (active) Theme.accent else Theme.textTertiary,
                        )
                        Text("${i + 1} · " + LayoutTemplates.name(i), color = Theme.textPrimary, fontSize = 16.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal)
                    }
                }
            }
        }
    }
}
