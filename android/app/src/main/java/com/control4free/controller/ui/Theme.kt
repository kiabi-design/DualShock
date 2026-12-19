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
import androidx.compose.material3.lightColorScheme
import com.control4free.controller.Prefs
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

/** Black and white palette of the iOS app (Model.swift AppTheme + Theme). Every color follows the active design. */
object Theme {
    /** True = the white design. Backed by Compose state so every screen redraws when it changes. */
    var light by mutableStateOf(false)
        private set

    fun load() {
        light = Prefs.string("appTheme") == "light"
    }

    fun set(isLight: Boolean) {
        Prefs.putString("appTheme", if (isLight) "light" else "dark")
        light = isLight
    }

    private fun g(white: Float, alpha: Float = 1f) = Color(white, white, white, alpha)

    val background: Color get() = if (light) Color.White else Color.Black
    val surface: Color get() = if (light) g(0.95f) else g(0.07f)
    val surfaceElevated: Color get() = if (light) g(0.92f) else g(0.10f)
    val surfaceHighlight: Color get() = if (light) g(0.86f) else g(0.17f)
    val border: Color get() = if (light) g(0f, 0.12f) else g(1f, 0.14f)
    val textPrimary: Color get() = if (light) Color.Black else Color.White
    val textSecondary: Color get() = if (light) g(0f, 0.65f) else g(1f, 0.7f)
    val textTertiary: Color get() = if (light) g(0f, 0.45f) else g(1f, 0.45f)
    val switchOff: Color get() = if (light) g(0.82f) else g(0.23f)
    val destructive: Color get() = if (light) Color(0.85f, 0.15f, 0.15f) else Color(1f, 0.4f, 0.4f)
    /** The main emphasis color: white in the black design, black in the white one. */
    val accent: Color get() = if (light) Color.Black else Color.White
    /** Text and icons placed on top of the accent color. */
    val onAccent: Color get() = if (light) Color.White else Color.Black
    val warning: Color get() = if (light) Color(0.75f, 0.45f, 0f) else Color(1f, 0.78f, 0.4f)

    /** Foreground ink with the given opacity (white on black, black on white). */
    fun ink(alpha: Float): Color = if (light) g(0f, alpha) else g(1f, alpha)

    /** The opposite of ink: translucent panels laid over the game screen. */
    fun shade(alpha: Float): Color = if (light) g(1f, alpha) else g(0f, alpha)

    val systemGreen = Color(52 / 255f, 199 / 255f, 89 / 255f)
    val systemYellow = Color(1f, 204 / 255f, 0f)

    /**
     * Horizontal margin of the settings cards. The iOS code lays cards out edge to edge (0);
     * set this to 16.dp if you prefer inset cards.
     */
    val settingsSideMargin: Dp = 0.dp
}

@Composable
fun C4Theme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = (if (Theme.light) lightColorScheme() else darkColorScheme()).copy(
            primary = Theme.accent,
            background = Theme.background,
            surface = Theme.surface,
            onSurface = Theme.textPrimary,
            onBackground = Theme.textPrimary,
        )
    ) {
        Surface(color = Theme.background, contentColor = Theme.textPrimary, modifier = Modifier.fillMaxSize()) {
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
            .background(if (filled) Theme.accent else Theme.ink(0.1f))
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            color = if (enabled) (if (filled) Theme.onAccent else Theme.textPrimary) else Theme.ink(0.35f),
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
    background: Color = Theme.ink(0.14f),
    textColor: Color = Theme.textPrimary,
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
            color = if (enabled) (if (background == Theme.accent) Theme.onAccent else textColor) else Theme.ink(0.3f),
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
        )
    }
}

@Composable
fun C4Spinner(modifier: Modifier = Modifier) {
    CircularProgressIndicator(color = Theme.textPrimary, strokeWidth = 2.dp, modifier = modifier)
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
