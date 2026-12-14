package com.control4free.controller.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

/** Palette of the iOS app (Model.swift Theme + the SettingsViewController theme extension). */
object Theme {
    val background = Color(2 / 255f, 11 / 255f, 31 / 255f)
    val accent = Color(0.12f, 0.4f, 0.95f)
    val warning = Color(1f, 0.78f, 0.4f)

    val surface = Color(10 / 255f, 20 / 255f, 50 / 255f)
    val surfaceElevated = Color(15 / 255f, 30 / 255f, 65 / 255f)
    val surfaceHighlight = Color(25 / 255f, 45 / 255f, 85 / 255f)
    val border = Color.White.copy(alpha = 0.12f)
    val textPrimary = Color.White
    val textSecondary = Color.White.copy(alpha = 0.7f)
    val textTertiary = Color.White.copy(alpha = 0.45f)
    val switchOff = Color(30 / 255f, 50 / 255f, 80 / 255f)
    val destructive = Color(1f, 0.4f, 0.4f)

    val systemGreen = Color(52 / 255f, 199 / 255f, 89 / 255f)
    val systemYellow = Color(1f, 204 / 255f, 0f)
    val systemBlue = Color(10 / 255f, 132 / 255f, 255 / 255f)

    /**
     * Horizontal margin of the settings cards. The iOS code lays cards out edge to edge (0);
     * set this to 16.dp if you prefer inset cards.
     */
    val settingsSideMargin: Dp = 0.dp
}

@Composable
fun C4Theme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Theme.accent,
            background = Theme.background,
            surface = Theme.surface,
            onSurface = Color.White,
            onBackground = Color.White,
        )
    ) {
        Surface(color = Theme.background, contentColor = Color.White, modifier = Modifier.fillMaxSize()) {
            content()
        }
    }
}

/** Theme.style(button, filled:): 17 semibold, corner 12, accent or white 10% background. */
@Composable
fun C4Button(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    filled: Boolean = false,
    enabled: Boolean = true,
    height: Dp = 48.dp,
    fontSize: Int = 17,
) {
    Box(
        modifier = modifier
            .height(height)
            .clip(RoundedCornerShape(12.dp))
            .background(if (filled) Theme.accent else Color.White.copy(alpha = 0.1f))
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            color = if (enabled) Color.White else Color.White.copy(alpha = 0.35f),
            fontSize = fontSize.sp,
            fontWeight = FontWeight.SemiBold,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(horizontal = 8.dp),
        )
    }
}

/** Small dark pill used by the edit bar and the gyro panel. */
@Composable
fun SmallButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    background: Color = Color.White.copy(alpha = 0.14f),
    textColor: Color = Color.White,
    enabled: Boolean = true,
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(8.dp))
            .background(background)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text,
            color = if (enabled) textColor else Color.White.copy(alpha = 0.3f),
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
        )
    }
}

@Composable
fun C4Spinner(modifier: Modifier = Modifier) {
    CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = modifier)
}

/** A toast that fades in, stays, then fades out (iOS: 0.15 s in, 1.4-1.8 s hold, 0.25 s out). */
class ToastState {
    var text by mutableStateOf("")
    var serial by mutableStateOf(0)
    fun show(message: String) {
        text = message
        serial += 1
    }
}

@Composable
fun ToastHost(state: ToastState, holdMs: Long, modifier: Modifier = Modifier, content: @Composable (String) -> Unit) {
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(state.serial) {
        if (state.serial == 0) return@LaunchedEffect
        visible = true
        delay(150 + holdMs)
        visible = false
    }
    val alpha by animateFloatAsState(if (visible) 1f else 0f, tween(if (visible) 150 else 250), label = "toast")
    if (alpha > 0.01f) {
        Box(modifier.alpha(alpha)) { content(state.text) }
    }
}

val ZeroPadding = PaddingValues(0.dp)
