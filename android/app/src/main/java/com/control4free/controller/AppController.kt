package com.control4free.controller

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

sealed interface Screen {
    data class Connect(val autoConnect: Boolean) : Screen
    data object Pads : Screen
    data object Controller : Screen
    data object Settings : Screen
    data object Preview : Screen

    /** Menus and settings are portrait only, the gamepad screen is landscape only. */
    val landscape: Boolean get() = this is Controller || this is Preview
}

/** Root container: owns the connection and swaps between the screens. */
class AppController(context: Context) {
    val client = PS4Client(context.applicationContext)

    var screen: Screen by mutableStateOf<Screen>(Screen.Connect(autoConnect = true))
        private set

    /** A modal screen (layout editor) can force landscape while the main screen is portrait. */
    var forceLandscape: Boolean by mutableStateOf(false)

    fun swap(to: Screen) {
        client.clearHandlers()
        screen = to
    }

    fun showConnect(autoConnect: Boolean = true) {
        client.disconnect()
        swap(Screen.Connect(autoConnect))
    }

    fun showPads() = swap(Screen.Pads)
    fun showController() = swap(Screen.Controller)
    fun showSettings() = swap(Screen.Settings)
    fun showPreview() = swap(Screen.Preview)
}
