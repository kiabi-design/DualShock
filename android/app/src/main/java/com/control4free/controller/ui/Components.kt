package com.control4free.controller.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties

// MARK: - Cards and rows (SettingsViewController: SectionCard / RowView)

/** A titled card; rows are separated by hairlines that start under the title text (x = 56). */
@Composable
fun SettingsSection(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = Theme.settingsSideMargin)) {
        Text(title, color = Theme.textTertiary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(8.dp))
        SettingsCard(content = content)
    }
    Spacer(Modifier.height(18.dp))
}

@Composable
fun SettingsCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Column(
        modifier
            .fillMaxWidth()
            .clip(shape)
            .background(Theme.surface)
            .border(Dp.Hairline, Theme.border, shape),
        content = content,
    )
}

@Composable
fun RowDivider() {
    Box(Modifier.fillMaxWidth().padding(start = 56.dp).height(Dp.Hairline).background(Theme.border))
}

@Composable
fun RowView(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    iconTint: Color = Theme.textTertiary,
    titleColor: Color = Theme.textPrimary,
    subtitle: String? = null,
    showsChevron: Boolean = false,
    statusDot: Color? = null,
    valueBadge: String? = null,
    badgeText: String? = null,
    badgeColor: Color = Theme.accent,
    onClick: (() -> Unit)? = null,
    contentAlpha: Float = 1f,
    trailing: (@Composable RowScope.() -> Unit)? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val base = modifier
        .fillMaxWidth()
        .alpha(contentAlpha)
        .heightIn(min = 54.dp)
        .background(if (pressed && onClick != null) Theme.surfaceHighlight else Color.Transparent)
        .then(if (onClick != null) Modifier.clickable(interactionSource = interaction, indication = null, onClick = onClick) else Modifier)
        .padding(horizontal = 14.dp, vertical = 12.dp)

    Row(base, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            if (icon != null) {
                Icon(icon, null, tint = iconTint, modifier = Modifier.size(24.dp))
            } else {
                Spacer(Modifier.size(24.dp))
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, color = titleColor, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                if (subtitle != null) {
                    Text(subtitle, color = Theme.textTertiary, fontSize = 12.5.sp)
                }
            }
        }
        if (statusDot != null) Box(Modifier.size(8.dp).clip(CircleShape).background(statusDot))
        if (valueBadge != null) {
            Text(
                valueBadge, color = Theme.textSecondary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 160.dp),
            )
        }
        if (badgeText != null) {
            val shape = RoundedCornerShape(10.dp)
            Box(
                Modifier
                    .clip(shape)
                    .background(badgeColor.copy(alpha = 0.15f))
                    .border(Dp.Hairline, badgeColor.copy(alpha = 0.4f), shape)
                    .padding(horizontal = 8.dp, vertical = 3.dp)
            ) {
                Text(badgeText, color = badgeColor, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        if (trailing != null) trailing()
        if (showsChevron) Icon(Icons.Filled.ChevronRight, null, tint = Theme.textTertiary, modifier = Modifier.size(20.dp))
    }
}

// MARK: - Switch / slider / select (CustomSwitch, CustomSlider, CustomSelect)

@Composable
fun C4Switch(isOn: Boolean, modifier: Modifier = Modifier) {
    val track by animateColorAsState(if (isOn) Theme.accent else Theme.switchOff, tween(200), label = "track")
    val thumbX by animateDpAsState(if (isOn) 23.dp else 3.dp, tween(200), label = "thumb")
    Box(modifier.size(46.dp, 26.dp).clip(RoundedCornerShape(13.dp)).background(track)) {
        Box(
            Modifier
                .offset(x = thumbX)
                .align(Alignment.CenterStart)
                .shadow(2.dp, CircleShape)
                .size(20.dp)
                .clip(CircleShape)
                .background(if (isOn) Theme.onAccent else Color.White)
        )
    }
}

/** Switch row: a tap anywhere on the row flips the switch. State is stored under [prefKey]. */
@Composable
fun SwitchRow(
    title: String,
    subtitle: String,
    prefKey: String,
    defaultOn: Boolean,
    icon: ImageVector,
    resetVersion: Int = 0,
    onChange: ((Boolean) -> Unit)? = null,
) {
    var on by remember(resetVersion, prefKey) { mutableStateOf(com.control4free.controller.Prefs.bool(prefKey, defaultOn)) }
    RowView(
        title = title, subtitle = subtitle, icon = icon,
        onClick = {
            on = !on
            com.control4free.controller.Prefs.putBool(prefKey, on)
            onChange?.invoke(on)
        },
        trailing = { C4Switch(on) },
    )
}

@Composable
fun C4Slider(
    value: Float,
    min: Float,
    max: Float,
    onChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onDone: (() -> Unit)? = null,
) {
    var widthPx by remember { mutableStateOf(0f) }
    val thumbPx = with(LocalDensity.current) { 20.dp.toPx() }
    val trackHeightPx = with(LocalDensity.current) { 4.dp.toPx() }

    fun fromX(x: Float): Float {
        val minX = thumbPx / 2
        val maxX = widthPx - thumbPx / 2
        if (maxX <= minX) return min
        val p = ((x - minX) / (maxX - minX)).coerceIn(0f, 1f)
        return min + p * (max - min)
    }

    Box(
        modifier
            .height(28.dp)
            .onSizeChanged { widthPx = it.width.toFloat() }
            .pointerInput(min, max, enabled) {
                if (!enabled) return@pointerInput
                detectTapGestures(onPress = { off ->
                    onChange(fromX(off.x))
                    tryAwaitRelease()
                    onDone?.invoke()
                })
            }
            .pointerInput(min, max, enabled) {
                if (!enabled) return@pointerInput
                detectHorizontalDragGestures(
                    onDragStart = { off -> onChange(fromX(off.x)) },
                    onDragEnd = { onDone?.invoke() },
                    onDragCancel = { onDone?.invoke() },
                ) { change, _ ->
                    change.consume()
                    onChange(fromX(change.position.x))
                }
            }
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val trackX = thumbPx / 2
            val trackW = (size.width - thumbPx).coerceAtLeast(0f)
            val cy = size.height / 2
            val range = max - min
            val progress = if (range > 0) ((value - min) / range).coerceIn(0f, 1f) else 0f
            val thumbX = trackX + progress * trackW
            val r = CornerRadius(trackHeightPx / 2)
            drawRoundRect(Theme.ink(0.18f), Offset(trackX, cy - trackHeightPx / 2), Size(trackW, trackHeightPx), r)
            drawRoundRect(Theme.accent, Offset(trackX, cy - trackHeightPx / 2), Size(thumbX - trackX, trackHeightPx), r)
            drawCircle(Theme.shade(0.3f), thumbPx / 2, Offset(thumbX, cy + 2f))
            drawCircle(Color.White, thumbPx / 2, Offset(thumbX, cy))
        }
    }
}

/** Slider row: [slider][value] on the right, state stored under [prefKey]. */
@Composable
fun SliderRow(
    title: String,
    icon: ImageVector,
    prefKey: String,
    min: Float,
    max: Float,
    step: Float,
    defaultValue: Float,
    format: (Float) -> String,
    enabled: Boolean,
    resetVersion: Int = 0,
    onChange: (Float) -> Unit,
) {
    var value by remember(resetVersion, prefKey) {
        mutableStateOf(com.control4free.controller.Prefs.float(prefKey, defaultValue).coerceIn(min, max))
    }
    RowView(
        title = title, icon = icon, contentAlpha = if (enabled) 1f else 0.5f,
        trailing = {
            C4Slider(
                value = value, min = min, max = max, enabled = enabled,
                modifier = Modifier.width(110.dp),
                onChange = { raw ->
                    val stepped = if (step > 0) Math.round((raw - min) / step) * step + min else raw
                    val clamped = stepped.coerceIn(min, max)
                    // Dragging produces many events per second; only act when the snapped value really changed.
                    if (clamped != value) {
                        value = clamped
                        com.control4free.controller.Prefs.putFloat(prefKey, clamped)
                        onChange(clamped)
                    }
                },
            )
            Text(format(value), color = Theme.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                textAlign = TextAlign.End, maxLines = 1, modifier = Modifier.width(44.dp))
        },
    )
}

@Composable
fun C4Select(options: List<String>, selectedIndex: Int, onSelect: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Row(
            Modifier.height(36.dp).clickable { open = true }.padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(options.getOrElse(selectedIndex) { "" }, color = Theme.textPrimary, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Icon(Icons.Filled.UnfoldMore, null, tint = Theme.textTertiary, modifier = Modifier.size(16.dp))
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, modifier = Modifier.background(Theme.surfaceElevated)) {
            options.forEachIndexed { index, title ->
                DropdownMenuItem(
                    text = { Text(title, color = Theme.textPrimary) },
                    leadingIcon = {
                        if (index == selectedIndex) Icon(Icons.Filled.Check, null, tint = Theme.textPrimary)
                        else Spacer(Modifier.size(24.dp))
                    },
                    onClick = { open = false; onSelect(index) },
                )
            }
        }
    }
}

/** UISegmentedControl look used by the gyro panel. */
@Composable
fun Segmented(options: List<String>, selectedIndex: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(8.dp)
    Row(modifier.clip(shape).background(Theme.ink(0.12f)).padding(2.dp)) {
        options.forEachIndexed { i, title ->
            Box(
                Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(6.dp))
                    .background(if (i == selectedIndex) Theme.accent else Color.Transparent)
                    .clickable { onSelect(i) }
                    .padding(horizontal = 8.dp, vertical = 5.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(title, color = if (i == selectedIndex) Theme.onAccent else Theme.textPrimary, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
    }
}

// MARK: - Dialogs

enum class ActionStyle { DEFAULT, DESTRUCTIVE, CANCEL }

data class AlertAction(val title: String, val style: ActionStyle = ActionStyle.DEFAULT, val onClick: () -> Unit = {})

/** UIAlertController look: centered title / message and a vertical list of actions. */
@Composable
fun AlertList(title: String?, message: String?, actions: List<AlertAction>, onDismiss: () -> Unit) {
    Dialog(onDismissRequest = onDismiss) {
        Surface(shape = RoundedCornerShape(14.dp), color = Theme.surfaceElevated, modifier = Modifier.widthIn(max = 300.dp).fillMaxWidth()) {
            Column(Modifier.heightIn(max = 420.dp)) {
                if (title != null || message != null) {
                    Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        if (title != null) Text(title, color = Theme.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
                        if (message != null) Text(message, color = Theme.textPrimary, fontSize = 13.sp, textAlign = TextAlign.Center)
                    }
                }
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    for (a in actions) {
                        Box(Modifier.fillMaxWidth().height(Dp.Hairline).background(Theme.border))
                        Box(
                            Modifier.fillMaxWidth().height(44.dp).clickable { onDismiss(); a.onClick() },
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                a.title,
                                color = if (a.style == ActionStyle.DESTRUCTIVE) Theme.destructive else Theme.accent,
                                fontSize = 17.sp,
                                fontWeight = if (a.style == ActionStyle.CANCEL) FontWeight.SemiBold else FontWeight.Normal,
                            )
                        }
                    }
                }
            }
        }
    }
}

/** A modal "form sheet": navigation bar with Done (and an optional right item) over a full screen. */
@Composable
fun ModalScaffold(
    title: String,
    onDone: () -> Unit,
    doneLabel: String = com.control4free.controller.tr("Готово", "Done"),
    right: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Dialog(onDismissRequest = onDone, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize(), color = Theme.background) {
            ForwardKeysToInputManager()
            Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
                Box(Modifier.fillMaxWidth().height(48.dp)) {
                    Text(
                        doneLabel, color = Theme.accent, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.align(Alignment.CenterStart).clickable(onClick = onDone).padding(horizontal = 16.dp, vertical = 12.dp),
                    )
                    Text(title, color = Theme.textPrimary, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.align(Alignment.Center))
                    Box(Modifier.align(Alignment.CenterEnd).padding(horizontal = 16.dp)) { right?.invoke() }
                }
                content()
            }
        }
    }
}

/** A dialog has its own window, so hardware key presses (the "add key mapping" row) are routed here by hand. */
@Composable
fun ForwardKeysToInputManager() {
    val view = androidx.compose.ui.platform.LocalView.current
    androidx.compose.runtime.DisposableEffect(view) {
        val window = (view.parent as? androidx.compose.ui.window.DialogWindowProvider)?.window
        val original = window?.callback
        if (window != null && original != null) {
            window.callback = object : android.view.Window.Callback by original {
                override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
                    if (com.control4free.controller.InputManager.keyCapture != null &&
                        com.control4free.controller.InputManager.onKeyEvent(event, true)
                    ) return true
                    return original.dispatchKeyEvent(event)
                }
            }
        }
        onDispose { if (window != null && original != null) window.callback = original }
    }
}
