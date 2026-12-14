package com.control4free.controller.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.control4free.controller.AppController
import com.control4free.controller.ControllerView
import com.control4free.controller.Kind
import com.control4free.controller.LayoutStore
import com.control4free.controller.tr

/** Selection / slider state shared between a [ControllerView] in edit mode and the [EditBar]. */
class EditState {
    var selected by mutableStateOf<Kind?>(null)
    var scale by mutableFloatStateOf(1f)
    var opacity by mutableFloatStateOf(1f)
    var rev by mutableIntStateOf(0)
    var barOnTop by mutableStateOf(false)

    fun bind(v: ControllerView) {
        v.onSelection = { k ->
            selected = k
            scale = v.selectedScale ?: 1f
            opacity = if (k != null) (v.selectedOpacity ?: 1f) else 1f
            rev++
        }
        v.onLayoutChange = {
            LayoutStore.save(it)
            rev++
        }
    }
}

/** The floating tool bar of the layout editor: Done, Add, Reset, flip, (keys), name, size, opacity, Remove. */
@Composable
fun EditBar(
    state: EditState,
    pad: ControllerView?,
    onDone: () -> Unit,
    onKeymap: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    var addSheet by remember { mutableStateOf(false) }
    var resetConfirm by remember { mutableStateOf(false) }
    @Suppress("UNUSED_VARIABLE") val rev = state.rev
    val hidden = pad?.hiddenKinds ?: emptyList()
    val hasSelection = state.selected != null

    Row(
        modifier
            .widthIn(max = 760.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(Color.Black.copy(alpha = 0.78f))
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        SmallButton(tr("Готово", "Done"), onDone, background = Theme.accent)
        SmallButton(tr("Добавить", "Add"), { addSheet = true }, enabled = hidden.isNotEmpty())
        SmallButton(tr("Сброс", "Reset"), { resetConfirm = true })
        SmallButton("⇅", { state.barOnTop = !state.barOnTop })
        if (onKeymap != null) SmallButton("⌨", onKeymap)

        Text(
            state.selected?.title ?: tr("Выберите кнопку", "Pick a control"),
            color = Color.White.copy(alpha = 0.85f), fontSize = 13.sp, fontWeight = FontWeight.Medium,
            maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 110.dp),
        )
        C4Slider(
            value = state.scale, min = 0.4f, max = 2.6f, enabled = hasSelection,
            modifier = Modifier.weight(1f).widthIn(min = 60.dp),
            onChange = { state.scale = it; pad?.setSelectedScale(it) },
            onDone = { pad?.commitLayout() },
        )
        Text(tr("Прозрачность", "Opacity"), color = Color.White.copy(alpha = 0.85f), fontSize = 13.sp, fontWeight = FontWeight.Medium, maxLines = 1)
        C4Slider(
            value = state.opacity, min = 0f, max = 1f, enabled = hasSelection,
            modifier = Modifier.weight(1f).widthIn(min = 60.dp),
            onChange = { state.opacity = it; pad?.setSelectedOpacity(it) },
            onDone = { pad?.commitLayout() },
        )
        SmallButton(
            tr("Убрать", "Remove"), { pad?.hideSelected() },
            textColor = Color(1f, 0.5f, 0.5f), enabled = hasSelection,
        )
    }

    if (addSheet) {
        AlertList(
            title = tr("Вернуть кнопку", "Bring a control back"), message = null,
            actions = hidden.map { kind -> AlertAction(kind.title) { pad?.restore(kind) } } +
                AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
            onDismiss = { addSheet = false },
        )
    }
    if (resetConfirm) {
        AlertList(
            title = null,
            message = tr("Вернуть расположение и размеры кнопок по умолчанию?", "Restore the default button layout and sizes?"),
            actions = listOf(
                AlertAction(tr("Отмена", "Cancel"), ActionStyle.CANCEL),
                AlertAction(tr("Сбросить", "Reset"), ActionStyle.DESTRUCTIVE) { pad?.resetLayout() },
            ),
            onDismiss = { resetConfirm = false },
        )
    }
}

/** Settings -> Controls -> Edit Layout: the pad in edit mode, full screen, landscape. */
@Composable
fun LayoutEditorScreen(app: AppController, onClose: () -> Unit) {
    val state = remember { EditState() }
    val holder = remember { arrayOfNulls<ControllerView>(1) }
    var pad by remember { mutableStateOf<ControllerView?>(null) }

    // The layout is a landscape layout: rotate while the editor is open.
    DisposableEffect(Unit) {
        app.forceLandscape = true
        onDispose { app.forceLandscape = false }
    }

    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Box(Modifier.fillMaxSize().background(Theme.background)) {
            AndroidView(
                factory = { ctx ->
                    ControllerView(ctx).also { v ->
                        holder[0] = v
                        state.bind(v)
                        v.isEditing = true
                        pad = v
                    }
                },
                modifier = Modifier.fillMaxSize(),
            )

            Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
                Box(
                    Modifier.align(Alignment.TopStart).padding(8.dp).clip(RoundedCornerShape(10.dp))
                        .background(Color.Black.copy(alpha = 0.35f)).clickable(onClick = onClose)
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                ) { Text(tr("Закрыть", "Close"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Medium) }

                Text(
                    tr("Редактор раскладки", "Layout Editor"),
                    color = Color.White.copy(alpha = 0.6f), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.align(Alignment.TopCenter).padding(top = 14.dp),
                )

                EditBar(
                    state = state, pad = pad, onDone = onClose, onKeymap = null,
                    modifier = Modifier
                        .align(if (state.barOnTop) Alignment.TopCenter else Alignment.BottomCenter)
                        .padding(6.dp)
                        .fillMaxWidth(),
                )
            }
        }
    }
}
