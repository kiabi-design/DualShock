package com.control4free.controller

import android.content.pm.ActivityInfo
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.control4free.controller.ui.C4Theme
import com.control4free.controller.ui.ConnectScreen
import com.control4free.controller.ui.ControllerScreen
import com.control4free.controller.ui.PadSelectScreen
import com.control4free.controller.ui.PreviewScreen
import com.control4free.controller.ui.SettingsScreen

class MainActivity : ComponentActivity() {
    private lateinit var app: AppController

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        app = (application as C4FApp).controller

        // Edge to edge; the gamepad screen also draws into the display cutout area (its controls respect the insets).
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val lp = window.attributes
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            window.attributes = lp
        }

        setContent {
            C4Theme { Root(app) }
        }
    }

    @Composable
    private fun Root(app: AppController) {
        val screen = app.screen
        val landscape = screen.landscape || app.forceLandscape

        // The root decides the orientation for the whole app: menus portrait, gamepad landscape.
        LaunchedEffect(landscape) {
            requestedOrientation = if (landscape) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        // The gamepad screens are full screen (no status bar, no navigation bar).
        LaunchedEffect(screen.landscape, com.control4free.controller.ui.Theme.light) { applySystemBars(hide = screen.landscape) }

        val modifier = if (screen.landscape) Modifier.fillMaxSize()
        else Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)

        Box(modifier) {
            key(screen) {
                when (screen) {
                    is Screen.Connect -> ConnectScreen(app, screen.autoConnect)
                    Screen.Pads -> PadSelectScreen(app)
                    Screen.Controller -> ControllerScreen(app)
                    Screen.Settings -> SettingsScreen(app)
                    Screen.Preview -> PreviewScreen(app)
                }
            }
        }
    }

    private fun applySystemBars(hide: Boolean) {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.isAppearanceLightStatusBars = com.control4free.controller.ui.Theme.light
        controller.isAppearanceLightNavigationBars = com.control4free.controller.ui.Theme.light
        if (hide) controller.hide(WindowInsetsCompat.Type.systemBars()) else controller.show(WindowInsetsCompat.Type.systemBars())
    }

    // Physical gamepad / keyboard / mouse input is merged with the touch input by InputManager.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val consume = app.screen is Screen.Controller || InputManager.keyCapture != null
        if (InputManager.onKeyEvent(event, consume)) return true
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(ev: MotionEvent): Boolean {
        if (InputManager.onGenericMotion(ev, consume = app.screen is Screen.Controller)) return true
        return super.dispatchGenericMotionEvent(ev)
    }
}
