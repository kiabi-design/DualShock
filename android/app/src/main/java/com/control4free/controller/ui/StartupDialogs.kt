package com.control4free.controller.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import com.control4free.controller.BuildConfig
import com.control4free.controller.Prefs
import com.control4free.controller.Updater
import com.control4free.controller.WhatsNew
import com.control4free.controller.tr
import java.io.File

/** A dialog in the style of [AlertList] with scrolling text of any length and a column of buttons. */
@Composable
fun InfoDialog(title: String, text: String, actions: List<AlertAction>, onDismiss: () -> Unit, dismissible: Boolean = true) {
    Dialog(onDismissRequest = { if (dismissible) onDismiss() }) {
        Surface(shape = RoundedCornerShape(14.dp), color = Theme.surfaceElevated, modifier = Modifier.widthIn(max = 340.dp).fillMaxWidth()) {
            Column(Modifier.heightIn(max = 420.dp)) {
                Column(
                    Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(16.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(title, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
                    Text(text, color = Color.White.copy(alpha = 0.9f), fontSize = 14.sp, textAlign = TextAlign.Start, modifier = Modifier.fillMaxWidth())
                }
                for (a in actions) {
                    Box(Modifier.fillMaxWidth().height(Dp.Hairline).background(Theme.border))
                    Box(Modifier.fillMaxWidth().height(44.dp).clickable { onDismiss(); a.onClick() }, contentAlignment = Alignment.Center) {
                        Text(
                            a.title, color = Theme.systemBlue, fontSize = 17.sp,
                            fontWeight = if (a.style == ActionStyle.CANCEL) FontWeight.SemiBold else FontWeight.Normal,
                        )
                    }
                }
            }
        }
    }
}

/** What the user sees about updates: checking (manual only), "a new version", download progress, errors. */
class UpdateState {
    var release by mutableStateOf<Updater.Release?>(null)
    var downloading by mutableStateOf(false)
    var progress by mutableFloatStateOf(-1f)
    var message by mutableStateOf<String?>(null)
    var apk by mutableStateOf<File?>(null)
    var checking by mutableStateOf(false)

    /** On start: at most once per 12 hours, silent unless there is a new version. */
    fun autoCheck() {
        if (!Updater.isAvailable || release != null) return
        val last = Prefs.string("updateLastCheck")?.toLongOrNull() ?: 0L
        if (System.currentTimeMillis() - last < 12 * 3600 * 1000L) return
        run(manual = false)
    }

    fun run(manual: Boolean) {
        if (checking) return
        if (!Updater.isAvailable) {
            if (manual) message = tr("Обновления доступны в сборке с GitHub", "Updates are available in the GitHub build")
            return
        }
        checking = true
        Updater.check { result ->
            checking = false
            if (result !is Updater.Check.Failed) Prefs.putString("updateLastCheck", System.currentTimeMillis().toString())
            when (result) {
                is Updater.Check.Newer -> release = result.release
                Updater.Check.UpToDate -> if (manual) message = tr("У вас последняя версия: ", "You have the latest version: ") + BuildConfig.VERSION_NAME
                is Updater.Check.Failed -> if (manual) message = tr("Не удалось проверить обновления", "Could not check for updates") + "\n" + result.reason
            }
        }
    }

    fun start(context: Context) {
        val r = release ?: return
        downloading = true
        progress = -1f
        Updater.download(context, r, onProgress = { progress = it }) { file, error ->
            downloading = false
            if (file == null) {
                message = tr("Не удалось скачать обновление", "Could not download the update") + "\n" + (error ?: "")
            } else {
                apk = file
                openInstaller(context, file)
            }
        }
    }

    fun openInstaller(context: Context, file: File) {
        if (!Updater.install(context, file)) {
            message = tr("Разрешите установку из этого приложения в открывшихся настройках и нажмите «Обновить» снова.",
                "Allow installs from this app in the settings that opened, then tap \"Update\" again.")
        } else {
            release = null
        }
    }
}

@Composable
fun UpdateUi(state: UpdateState, context: Context) {
    val r = state.release
    if (r != null && state.downloading) {
        val p = state.progress
        InfoDialog(
            title = tr("Загрузка ", "Downloading ") + r.version,
            text = if (p >= 0) "${(p * 100).toInt()}%" else "…",
            actions = emptyList(), onDismiss = {}, dismissible = false,
        )
    } else if (r != null) {
        val file = state.apk
        InfoDialog(
            title = tr("Доступна версия ", "Version available: ") + r.version,
            text = tr("У вас ", "You have ") + BuildConfig.VERSION_NAME + (if (r.notes.isNotBlank()) "\n\n" + r.notes else ""),
            actions = listOf(
                AlertAction(tr("Обновить", "Update")) { if (file != null) state.openInstaller(context, file) else state.start(context) },
                AlertAction(tr("Позже", "Later"), ActionStyle.CANCEL) { state.release = null },
            ),
            onDismiss = {},
        )
    }
    state.message?.let { text ->
        InfoDialog(title = "Control4Free", text = text, actions = listOf(AlertAction("OK")), onDismiss = { state.message = null })
    }
}

/** Shown once after an update, on the connect screen. */
@Composable
fun WhatsNewDialog(onDone: () -> Unit) {
    val text = WhatsNew.items().joinToString("\n\n") { (title, body) -> "$title\n$body" }
    InfoDialog(
        title = tr("Что нового в ", "What's new in ") + BuildConfig.VERSION_NAME,
        text = text,
        actions = listOf(AlertAction(tr("Понятно", "Got it"), ActionStyle.CANCEL) { WhatsNew.markSeen(); onDone() }),
        onDismiss = { WhatsNew.markSeen(); onDone() },
    )
}
