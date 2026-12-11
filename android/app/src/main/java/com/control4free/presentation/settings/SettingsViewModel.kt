package com.control4free.presentation.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.control4free.domain.model.Kind
import com.control4free.domain.model.ElementLayout
import com.control4free.domain.repository.HapticsRepository
import com.control4free.domain.repository.InputRepository
import com.control4free.domain.repository.LayoutRepository
import com.control4free.domain.repository.PS4Repository
import com.control4free.domain.repository.PreferencesRepository
import com.control4free.domain.repository.QRRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

data class SettingsUiState(
    val host: String = "",
    val rtt: Int? = null,
    val hasGamepad: Boolean = false,
    val hasKeyboard: Boolean = false,
    val hasMouse: Boolean = false,
    val gyroEnabled: Boolean = false,
    val gyroSensitivity: Double = 1.0,
    val gyroDeadzone: Double = 0.05,
    val gyroSmoothing: Double = 0.85,
    val mouseMode: InputRepository.MouseMode = InputRepository.MouseMode.SHOOTER,
    val tapHaptics: Boolean = true,
    val globalOpacity: Float = 1f,
    val appLanguage: String? = null,
    val layout: Map<Kind, com.control4free.domain.model.ElementLayout> = emptyMap(),
    val keyMapping: Map<String, Kind> = emptyMap(),
    val qrBitmap: android.graphics.Bitmap? = null
)

class SettingsViewModel(
    private val ps4Repository: PS4Repository,
    private val inputRepository: InputRepository,
    private val layoutRepository: LayoutRepository,
    private val preferencesRepository: PreferencesRepository,
    private val qrRepository: QRRepository,
    private val hapticsRepository: HapticsRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow(SettingsUiState())
    val uiState = _uiState.asStateFlow()

    init {
        observe()
    }

    private fun observe() {
        viewModelScope.launch {
            // Combine first 5 flows
            val combined1 = combine(
                preferencesRepository.host,
                ps4Repository.rtt,
                inputRepository.connectedGamepad,
                inputRepository.connectedKeyboard,
                inputRepository.connectedMouse
            ) { host: String, rtt: Int, gamepad: String?, keyboard: Boolean, mouse: Boolean ->
                Combined1(host, rtt, gamepad, keyboard, mouse)
            }

            // Combine next 3 flows
            val combined2 = combine(
                inputRepository.gyroSteeringEnabled,
                inputRepository.mouseMode,
                preferencesRepository.globalOpacity
            ) { gyroEnabled: Boolean, mouseMode: InputRepository.MouseMode, opacity: Float ->
                Combined2(gyroEnabled, mouseMode, opacity)
            }

            // Combine last 3 flows
            val combined3 = combine(
                preferencesRepository.appLanguage,
                layoutRepository.layout,
                inputRepository.keyMapping
            ) { lang: String?, layout: Map<Kind, ElementLayout>, keyMapping: Map<String, Kind> ->
                Combined3(lang, layout, keyMapping)
            }

            // Combine all three intermediate results
            combine(combined1, combined2, combined3) { c1, c2, c3 ->
                _uiState.value = _uiState.value.copy(
                    host = c1.host,
                    rtt = c1.rtt.takeIf { it > 0 },
                    hasGamepad = c1.gamepad != null,
                    hasKeyboard = c1.keyboard,
                    hasMouse = c1.mouse,
                    gyroEnabled = c2.gyroEnabled,
                    mouseMode = c2.mouseMode,
                    globalOpacity = c2.opacity,
                    appLanguage = c3.lang,
                    layout = c3.layout,
                    keyMapping = c3.keyMapping
                )
            }.collect { }
        }
    }

    // Data classes for intermediate combine results
    private data class Combined1(
        val host: String,
        val rtt: Int,
        val gamepad: String?,
        val keyboard: Boolean,
        val mouse: Boolean
    )

    private data class Combined2(
        val gyroEnabled: Boolean,
        val mouseMode: InputRepository.MouseMode,
        val opacity: Float
    )

    private data class Combined3(
        val lang: String?,
        val layout: Map<Kind, ElementLayout>,
        val keyMapping: Map<String, Kind>
    )

    fun onHostChanged(host: String) {
        _uiState.value = _uiState.value.copy(host = host)
    }

    fun onSaveHost() {
        viewModelScope.launch {
            preferencesRepository.setHost(_uiState.value.host)
        }
    }

    fun onTapHapticsChanged(enabled: Boolean) {
        _uiState.value = _uiState.value.copy(tapHaptics = enabled)
    }

    fun onGlobalOpacityChanged(opacity: Float) {
        _uiState.value = _uiState.value.copy(globalOpacity = opacity)
        viewModelScope.launch { preferencesRepository.setGlobalOpacity(opacity) }
    }

    fun onLanguageChanged(lang: String?) {
        viewModelScope.launch { preferencesRepository.setAppLanguage(lang) }
    }

    fun onGyroEnabledChanged(enabled: Boolean) {
        _uiState.value = _uiState.value.copy(gyroEnabled = enabled)
        viewModelScope.launch { inputRepository.setGyroSteeringEnabled(enabled) }
    }

    fun onGyroSensitivityChanged(value: Double) {
        _uiState.value = _uiState.value.copy(gyroSensitivity = value)
        viewModelScope.launch { inputRepository.setGyroSteeringSensitivity(value) }
    }

    fun onGyroDeadzoneChanged(value: Double) {
        _uiState.value = _uiState.value.copy(gyroDeadzone = value)
        viewModelScope.launch { inputRepository.setGyroSteeringDeadzone(value) }
    }

    fun onGyroSmoothingChanged(value: Double) {
        _uiState.value = _uiState.value.copy(gyroSmoothing = value)
        viewModelScope.launch { inputRepository.setGyroSteeringSmoothing(value) }
    }

    fun onCalibrateGyro() {
        viewModelScope.launch { inputRepository.calibrateGyroSteeringZero() }
    }

    fun onMouseModeChanged(mode: InputRepository.MouseMode) {
        _uiState.value = _uiState.value.copy(mouseMode = mode)
        viewModelScope.launch { inputRepository.setMouseMode(mode) }
    }

    fun onGenerateQr() {
        val host = _uiState.value.host
        if (host.isNotBlank()) {
            viewModelScope.launch {
                val url = "http://$host/"
                qrRepository.generateQRCode(url).onSuccess { bitmap ->
                    _uiState.value = _uiState.value.copy(qrBitmap = bitmap)
                }
            }
        }
    }

    fun onResetLayout() {
        viewModelScope.launch { layoutRepository.reset() }
    }

    fun onResetKeyMapping() {
        viewModelScope.launch { inputRepository.resetKeyMapping() }
    }

    fun onTestConnection() {
        val host = _uiState.value.host
        if (host.isNotBlank()) {
            viewModelScope.launch {
                ps4Repository.testConnection(host).onSuccess { msg ->
                    // Show toast or snackbar
                }.onFailure { e ->
                    // Show error
                }
            }
        }
    }
}