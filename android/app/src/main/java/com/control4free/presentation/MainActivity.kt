package com.control4free.presentation

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.lifecycleScope
import io.insert.koin.androidx.compose.koinViewModel
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import com.control4free.common.di.startKoin
import com.control4free.domain.repository.PS4Repository
import com.control4free.presentation.connect.ConnectScreen
import com.control4free.presentation.controller.ControllerScreen
import com.control4free.presentation.keymapping.KeyMappingScreen
import com.control4free.presentation.padselect.PadSelectScreen
import com.control4free.presentation.settings.SettingsScreen
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {

    private val ps4Repository: PS4Repository by viewModels()
    private var navObserverRegistered = false

    override fun onCreate(savedInstanceState: Bundle?) {
        startKoin(this)
        super.onCreate(savedInstanceState)
        setContent { AppNavHost() }
    }

    override fun onResume() {
        super.onResume()
        if (!navObserverRegistered) {
            navObserverRegistered = true
            observePs4State()
        }
    }

    private fun observePs4State() {
        lifecycleScope.launch {
            ps4Repository.state.collect { state ->
                // Navigation is handled by ViewModels via callbacks
            }
        }
    }
}

@Composable
fun AppNavHost() {
    val navController = rememberNavController()
    var currentScreen by remember { mutableStateOf<Screen>(Screen.Connect) }

    androidx.navigation.compose.NavHost(navController, startDestination = Screen.Connect.route) {
        composable(Screen.Connect.route) {
            ConnectScreen(
                viewModel = koinViewModel(),
                onNavigateToController = { currentScreen = Screen.Controller; navController.navigate(Screen.Controller.route) },
                onNavigateToSettings = { navController.navigate(Screen.Settings.route) },
                onNavigateToPreview = { /* GamepadPreviewScreen */ }
            )
        }
        composable(Screen.PadSelect.route) {
            PadSelectScreen(
                viewModel = koinViewModel(),
                onNavigateToController = { currentScreen = Screen.Controller; navController.navigate(Screen.Controller.route) },
                onNavigateToConnect = { currentScreen = Screen.Connect; navController.navigate(Screen.Connect.route) }
            )
        }
        composable(Screen.Controller.route) {
            ControllerScreen(
                viewModel = koinViewModel(),
                onNavigateToSettings = { navController.navigate(Screen.Settings.route) },
                onNavigateToPadSelect = { currentScreen = Screen.PadSelect; navController.navigate(Screen.PadSelect.route) }
            )
        }
        composable(Screen.Settings.route) {
            SettingsScreen(
                viewModel = koinViewModel(),
                onNavigateBack = { navController.popBackStack() }
            )
        }
        composable(Screen.KeyMapping.route) {
            KeyMappingScreen(
                viewModel = koinViewModel(),
                onNavigateBack = { navController.popBackStack() }
            )
        }
    }
}

enum class Screen(val route: String) {
    Connect("connect"),
    PadSelect("padselect"),
    Controller("controller"),
    Settings("settings"),
    KeyMapping("keymapping")
}