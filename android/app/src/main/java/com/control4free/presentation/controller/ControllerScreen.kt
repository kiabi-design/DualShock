package com.control4free.presentation.controller

import android.os.Bundle
import android.view.View
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitPointerEventScope
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.align
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.insert.koin.androidx.compose.koinViewModel
import com.control4free.domain.model.ElementLayout
import com.control4free.domain.model.Kind
import com.control4free.domain.model.PadState
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun ControllerScreen(
    viewModel: ControllerViewModel = koinViewModel(),
    onNavigateToSettings: () -> Unit,
    onNavigateToPadSelect: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val view = LocalView.current

    // Track active touches - key = pointer ID, value = TouchState
    var touchStates by remember { mutableStateOf(mutableMapOf<PointerId, TouchState>()) }

    // Screen size for coordinate calculations
    val screenWidth = view.width.toFloat()
    val screenHeight = view.height.toFloat()

    // Capture uiState for smart cast
    val currentUiState = uiState

    // Pre-calculate element bounds for hit testing
    val elementBounds = remember(currentUiState) {
        if (currentUiState is ControllerUiState.Connected) {
            buildElementBounds(currentUiState.layout, screenWidth, screenHeight)
        } else {
            emptyMap()
        }
    }

    // LaunchedEffect to emit PadState from touchStates at ~120 Hz (like iOS)
    val scope = rememberCoroutineScope()
    var showMenuDialog by remember { mutableStateOf(false) }
    var showAddDialog by remember { mutableStateOf(false) }
    var showResetDialog by remember { mutableStateOf(false) }

    LaunchedEffect(touchStates, currentUiState) {
        if (currentUiState is ControllerUiState.Connected && !currentUiState.isEditing) {
            val job = Job()
            while (job.isActive) {
                buildAndEmitPadState(touchStates, viewModel, elementBounds)
                delay(8) // ~125 Hz to match iOS tick rate
            }
        }
    }

    when (currentUiState) {
        is ControllerUiState.Connected -> {
            val layout = currentUiState.layout
            val globalOpacity = currentUiState.globalOpacity
            val isEditing = currentUiState.isEditing
            val selectedKind = currentUiState.selectedKind

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(MaterialTheme.colorScheme.background)
                    .pointerInput(Unit) {
                        if (!isEditing) {
                            awaitPointerEventScope {
                                while (true) {
                                    val change = awaitFirstDown() ?: continue
                                    val id: PointerId = change.id
                                    val pos = change.position

                                    // Find which element (if any) is at this position
                                    val hitKind = findElementAt(pos, elementBounds)
                                    if (hitKind != null) {
                                        val bounds = elementBounds[hitKind]!!
                                        touchStates[id] = TouchState(
                                            kind = hitKind,
                                            startPos = pos,
                                            currentPos = pos,
                                            startTime = System.currentTimeMillis(),
                                            slideable = hitKind.isButton,
                                            elementLeft = bounds.left,
                                            elementTop = bounds.top,
                                            elementWidth = bounds.width,
                                            elementHeight = bounds.height
                                        )
                                    }
                                    // Process drag
                                    drag { change: PointerInputChange, _ ->
                                        touchStates[id]?.let { ts ->
                                            ts.currentPos = change.position
                                            touchStates[id] = ts.copy(currentPos = change.position)
                                            if (ts.slideable) {
                                                // Check if finger has slid to another button
                                                val newKind = findElementAt(change.position, elementBounds)
                                                if (newKind != null && newKind.isButton) {
                                                    val newBounds = elementBounds[newKind]!!
                                                    touchStates[id] = ts.copy(
                                                        kind = newKind,
                                                        elementLeft = newBounds.left,
                                                        elementTop = newBounds.top,
                                                        elementWidth = newBounds.width,
                                                        elementHeight = newBounds.height
                                                    )
                                                }
                                            }
                                        }
                                    }
                                    // Touch up
                                    touchStates.remove(id)
                                }
                            }
                        }
                    }
            ) {
                // Draw all controls
                Kind.values().forEach { kind ->
                    val elementLayout = layout[kind] ?: return@forEach
                    if (elementLayout.visible == false) return@forEach

                    val baseSize = kind.baseSize
                    val size = Size(baseSize.width * elementLayout.scale, baseSize.height * elementLayout.scale)
                    val opacity = elementLayout.opacity * globalOpacity

                    // Calculate position
                    val cx = screenWidth * elementLayout.cx
                    val cy = screenHeight * elementLayout.cy
                    val left = cx - size.width / 2
                    val top = cy - size.height / 2

                    // Check if selected in edit mode
                    val isSelected = isEditing && selectedKind == kind

                    Box(
                        modifier = Modifier
                            .graphicsLayer { alpha = opacity }
                            .offset(x = left.dp, y = top.dp)
                            .size(size.width.dp, size.height.dp)
                            .graphicsLayer {
                                if (isSelected) {
                                    scaleX = 1.1f
                                    scaleY = 1.1f
                                }
                            }
                    ) {
                        DrawControl(
                            kind = kind,
                            size = size,
                            isPressed = getPressedState(kind, touchStates),
                            isStick = kind.isStick,
                            isTouchpad = kind == Kind.TOUCHPAD,
                            isSelected = isSelected
                        )
                    }
                }

                // Top menu bar
                TopMenuBar(
                    statusText = currentUiState.statusText,
                    onMenuClick = { showMenuDialog = true },
                    isEditing = isEditing
                )

                // Edit bar
                if (isEditing) {
                    EditBar(
                        selectedKind = selectedKind,
                        layout = layout,
                        globalOpacity = globalOpacity,
                        onScaleChange = { scale -> viewModel.setSelectedScale(scale) },
                        onOpacityChange = { opacity -> viewModel.setSelectedOpacity(opacity) },
                        onRemove = { viewModel.hideSelected() },
                        onAdd = { showAddDialog = true },
                        onReset = { showResetDialog = true },
                        onFlip = { /* flip panel */ },
                        onKeyMap = { /* show key mapping */ },
                        onDone = { viewModel.setEditing(false) }
                    )
                }

                // Dialogs
                if (showMenuDialog) {
                    showMenuDialog = false
                    // Show menu dialog implementation
                }
                if (showAddDialog) {
                    showAddDialog = false
                    // Show add dialog implementation
                }
                if (showResetDialog) {
                    showResetDialog = false
                    // Show reset dialog implementation
                }
            }
        }
        is ControllerUiState.Disconnected -> {
            Box(
                modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background),
                contentAlignment = Alignment.Center
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    CircularProgressIndicator()
                    Spacer(modifier = Modifier.height(16.dp))
                    Text(text = currentUiState.message, fontSize = 16.sp)
                }
            }
        }
        is ControllerUiState.PadLost -> {
            Box(
                modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background),
                contentAlignment = Alignment.Center
            ) {
                Text(text = "PS4 освободила контроллер", fontSize = 18.sp, color = MaterialTheme.colorScheme.error)
            }
        }
    }
}

/** Bounds of an element in screen coordinates. */
data class ElementBounds(
    val kind: Kind,
    val left: Float,
    val top: Float,
    val width: Float,
    val height: Float
) {
    val rect: Rect = Rect(left - 4f, top - 4f, left + width + 4f, top + height + 4f)
    val centerX: Float = left + width / 2
    val centerY: Float = top + height / 2
    val radius: Float = minOf(width, height) / 2 * 0.7f
}

/** Build bounds map for all visible elements. */
private fun buildElementBounds(
    layout: Map<Kind, ElementLayout>,
    screenWidth: Float,
    screenHeight: Float
): Map<Kind, ElementBounds> {
    val result = mutableMapOf<Kind, ElementBounds>()
    for ((kind, elementLayout) in layout) {
        if (!elementLayout.visible) continue
        val baseSize = kind.baseSize
        val size = Size(baseSize.width * elementLayout.scale, baseSize.height * elementLayout.scale)
        val cx = screenWidth * elementLayout.cx
        val cy = screenHeight * elementLayout.cy
        val left = cx - size.width / 2
        val top = cy - size.height / 2
        result[kind] = ElementBounds(kind, left, top, size.width, size.height)
    }
    return result
}

/** Find which element (if any) is at the given screen position. */
private fun findElementAt(pos: Offset, bounds: Map<Kind, ElementBounds>): Kind? {
    // Check in reverse order (front to back) - same as iOS
    val order: List<Kind> = listOf(
        Kind.TOUCHPAD, Kind.LEFT_STICK, Kind.RIGHT_STICK, Kind.L2, Kind.R2, Kind.L1, Kind.R1,
        Kind.UP, Kind.RIGHT, Kind.DOWN, Kind.LEFT,
        Kind.TRIANGLE, Kind.CIRCLE, Kind.CROSS, Kind.SQUARE,
        Kind.SHARE, Kind.OPTIONS, Kind.GYRO_TOGGLE, Kind.PS, Kind.L3, Kind.R3
    )
    for (kind in order) {
        val b = bounds[kind] ?: continue
        if (b.rect.contains(pos)) return kind
    }
    return null
}

// Touch state tracking
data class TouchState(
    val kind: Kind,
    val startPos: Offset,
    var currentPos: Offset,
    val startTime: Long,
    val slideable: Boolean,
    val elementLeft: Float = 0f,
    val elementTop: Float = 0f,
    val elementWidth: Float = 0f,
    val elementHeight: Float = 0f
) {
    fun copy(
        currentPos: Offset = this.currentPos,
        kind: Kind = this.kind,
        elementLeft: Float = this.elementLeft,
        elementTop: Float = this.elementTop,
        elementWidth: Float = this.elementWidth,
        elementHeight: Float = this.elementHeight
    ) = TouchState(
        kind = kind,
        startPos = startPos,
        currentPos = currentPos,
        startTime = startTime,
        slideable = slideable,
        elementLeft = elementLeft,
        elementTop = elementTop,
        elementWidth = elementWidth,
        elementHeight = elementHeight
    )
}

/** Determine if a control is currently pressed (for visual feedback). */
private fun getPressedState(kind: Kind, touchStates: Map<Int, TouchState>): Boolean {
    return touchStates.values.any { it.kind == kind }
}

/** Build PadState from active touches and emit to viewModel. */
private fun buildAndEmitPadState(
    touchStates: Map<Int, TouchState>,
    viewModel: ControllerViewModel,
    bounds: Map<Kind, ElementBounds>
) {
    var pressed = mutableSetOf<Kind>()
    var sticks = mutableMapOf<Kind, Pair<Float, Float>>()
    var padTouches = mutableListOf<Pair<Int, Pair<Float, Float>>>()

    for ((id, track) in touchStates) {
        val kind = track.kind
        val b = bounds[kind] ?: continue

        when (kind) {
            Kind.LEFT_STICK, Kind.RIGHT_STICK -> {
                var dx = (track.currentPos.x - b.centerX) / b.radius
                var dy = (track.currentPos.y - b.centerY) / b.radius
                val len = Math.hypot(dx.toDouble(), dy.toDouble())
                if (len > 1) {
                    dx /= len.toFloat()
                    dy /= len.toFloat()
                }
                sticks[kind] = dx to dy
            }
            Kind.TOUCHPAD -> {
                val nx = ((track.currentPos.x - b.left) / maxOf(b.width, 1f)).coerceIn(0f, 1f)
                val ny = ((track.currentPos.y - b.top) / maxOf(b.height, 1f)).coerceIn(0f, 1f)
                padTouches.add(id to (nx to ny))
            }
            else -> {
                pressed.add(kind)
            }
        }
    }

    // Sort touches by finger ID and take max 2 (like iOS)
    padTouches.sortBy { it.first }
    val usedTouches = padTouches.take(2)

    // Build PadState - use local variables since PadState is a data class with val properties
    var buttons = 0
    var l2 = 0
    var r2 = 0
    var lx = 128
    var ly = 128
    var rx = 128
    var ry = 128

    for (k in pressed) buttons = buttons or k.bit
    if (pressed.contains(Kind.L2)) l2 = 255
    if (pressed.contains(Kind.R2)) r2 = 255

    if (sticks.containsKey(Kind.LEFT_STICK)) {
        val (dx, dy) = sticks[Kind.LEFT_STICK]!!
        lx = clamp255((128 + dx * 127).toInt())
        ly = clamp255((128 + dy * 127).toInt())
    }
    if (sticks.containsKey(Kind.RIGHT_STICK)) {
        val (dx, dy) = sticks[Kind.RIGHT_STICK]!!
        rx = clamp255((128 + dx * 127).toInt())
        ry = clamp255((128 + dy * 127).toInt())
    }

    val touches = usedTouches.map { (id, pos) ->
        PadState.Touch(id = id, x = (pos.first * 1919).toInt(), y = (pos.second * 941).toInt())
    }

    val s = PadState(
        buttons = buttons,
        lx = lx,
        ly = ly,
        rx = rx,
        ry = ry,
        l2 = l2,
        r2 = r2,
        touches = touches
    )

    // Emit to viewModel
    viewModel.onTouchInput(s)
}

/** Clamp value to 0..255 range. */
private fun clamp255(v: Int): Int = v.coerceIn(0, 255)

// Control drawing
@Composable
fun DrawControl(
    kind: Kind,
    size: Size,
    isPressed: Boolean,
    isStick: Boolean,
    isTouchpad: Boolean,
    isSelected: Boolean
) {
    val color = if (isPressed) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceContainerHighest
    val borderColor = if (isSelected) MaterialTheme.colorScheme.primary else Color.Transparent

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(color, RoundedCornerShape(if (isStick) 100.dp else 12.dp))
            .border(if (isSelected) 3.dp else 0.dp, borderColor, RoundedCornerShape(if (isStick) 100.dp else 12.dp)),
        contentAlignment = Alignment.Center
    ) {
        // Draw label for buttons
        if (kind.label.isNotBlank()) {
            Text(
                text = kind.label,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onSurface
            )
        }
    }
}

// Top menu bar
@Composable
fun TopMenuBar(
    statusText: String,
    onMenuClick: () -> Unit,
    isEditing: Boolean
) {
    if (isEditing) return

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 16.dp, start = 16.dp, end = 16.dp),
        contentAlignment = Alignment.TopCenter
    ) {
        Text(
            text = "● $statusText ⋯",
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.75f),
            modifier = Modifier
                .fillMaxWidth()
                .background(MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.35f), RoundedCornerShape(11.dp))
                .padding(horizontal = 10.dp, vertical = 3.dp)
                .wrapContentSize(Alignment.Center)
                .clickable { onMenuClick() }
        )
    }
}

// Edit bar
@Composable
fun EditBar(
    selectedKind: Kind?,
    layout: Map<Kind, ElementLayout>,
    globalOpacity: Float,
    onScaleChange: (Float) -> Unit,
    onOpacityChange: (Float) -> Unit,
    onRemove: () -> Unit,
    onAdd: () -> Unit,
    onReset: () -> Unit,
    onFlip: () -> Unit,
    onKeyMap: () -> Unit,
    onDone: () -> Unit
) {
    val scale = selectedKind?.let { layout[it]?.scale ?: 1f } ?: 1f
    val opacity = selectedKind?.let { layout[it]?.opacity ?: 1f } ?: 1f
    var scaleState by remember { mutableStateOf(scale) }
    var opacityState by remember { mutableStateOf(opacity) }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(16.dp)
            .background(MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.78f), RoundedCornerShape(12.dp))
            .padding(16.dp),
        contentAlignment = Alignment.BottomCenter
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Button(onClick = onDone, colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary)) {
                Text("Готово")
            }
            Button(onClick = onAdd) { Text("Добавить") }
            Button(onClick = onReset) { Text("Сброс") }
            Button(onClick = onFlip) { Text("⇅") }
            Button(onClick = onKeyMap) { Text("⌨") }

            Text(
                text = selectedKind?.titleKey ?: "Выберите кнопку",
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                modifier = Modifier.weight(1f)
            )

            Slider(
                value = scaleState,
                onValueChange = { onScaleChange(it); scaleState = it },
                valueRange = 0.4f..2.6f,
                enabled = selectedKind != null,
                modifier = Modifier.width(110.dp).weight(1f)
            )

            Text(text = "Прозрачность", fontSize = 13.sp, fontWeight = FontWeight.Medium)

            Slider(
                value = opacityState,
                onValueChange = { onOpacityChange(it); opacityState = it },
                valueRange = 0f..1f,
                enabled = selectedKind != null,
                modifier = Modifier.width(110.dp).weight(1f)
            )

            Button(onClick = onRemove, colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.errorContainer), enabled = selectedKind != null) {
                Text("Убрать")
            }
        }
    }
}

// Dialogs - handled via state variables in ControllerScreen