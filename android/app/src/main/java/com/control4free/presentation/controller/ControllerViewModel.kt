package com.control4free.presentation.controller

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.control4free.domain.model.ElementLayout
import com.control4free.domain.model.Kind
import com.control4free.domain.model.PadState
import com.control4free.domain.repository.HapticsRepository
import com.control4free.domain.repository.InputRepository
import com.control4free.domain.repository.PS4Repository
import com.control4free.domain.repository.LayoutRepository
import com.control4free.domain.repository.PreferencesRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

sealed interface ControllerUiState {
    data class Connected(
        val statusText: String,
        val rtt: Int?,
        val hasGamepad: Boolean,
        val hasKeyboard: Boolean,
        val layout: Map<Kind, com.control4free.domain.model.ElementLayout>,
        val globalOpacity: Float,
        val isEditing: Boolean = false,
        val selectedKind: Kind? = null
    ) : ControllerUiState

    data class Disconnected(val message: String) : ControllerUiState
    object PadLost : ControllerUiState
}

class ControllerViewModel(
    private val ps4Repository: PS4Repository,
    private val inputRepository: InputRepository,
    private val layoutRepository: LayoutRepository,
    private val preferencesRepository: PreferencesRepository,
    private val hapticsRepository: HapticsRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow<ControllerUiState>(
        ControllerUiState.Disconnected("Подключение…")
    )
    val uiState = _uiState.asStateFlow()

    private var tapHaptics = true
    private var previousButtons = 0

    init {
        observe()
        loadTapHaptics()
    }

    // Intermediate data classes for nested combines (max 5 flows per combine)
    private data class Combined1(
        val state: com.control4free.domain.model.ClientState,
        val pads: List<com.control4free.domain.model.PadInfo>,
        val rtt: Int,
        val padLostTriggered: Boolean,
        val rumble: PS4Repository.RumbleEvent
    )

    private data class Combined2(
        val combined1: Combined1,
        val gamepad: Boolean,
        val keyboard: Boolean,
        val layout: Map<Kind, com.control4free.domain.model.ElementLayout>,
        val opacity: Float
    )

    private fun observe() {
        viewModelScope.launch {
            combine(
                combine(
                    ps4Repository.state,
                    ps4Repository.pads,
                    ps4Repository.rtt,
                    ps4Repository.padLost.map { true }, // Convert Flow<Unit> to Flow<Boolean>
                    ps4Repository.rumble
                ) { state, pads, rtt, padLostTriggered, rumble -> Combined1(state, pads, rtt, padLostTriggered, rumble) },
                inputRepository.connectedGamepad.map { it != null && it.isNotEmpty() },
                inputRepository.connectedKeyboard,
                layoutRepository.layout,
                preferencesRepository.globalOpacity
            ) { combined1, gamepad, keyboard, layout, opacity ->
                Combined2(combined1, gamepad, keyboard, layout, opacity)
            }.collect { combined2 ->
                val c1 = combined2.combined1
                // Handle rumble
                hapticsRepository.rumble(c1.rumble.large, c1.rumble.small)

                // Handle padLost
                if (c1.padLostTriggered) {
                    _uiState.value = ControllerUiState.PadLost
                    return@collect
                }

                when (c1.state) {
                    is com.control4free.domain.model.ClientState.Connected -> {
                        val wantedPad = c1.pads.find { it.mine }?.pad
                        val statusText = wantedPad?.let { pad ->
                            c1.pads.find { it.pad == pad }?.let { info ->
                                when (info.state) {
                                    "select" -> "Выберите пользователя на PS4"
                                    "ready" -> if (info.user.isBlank()) info.name else info.user
                                    "paused" -> "Пауза"
                                    "error" -> "Ошибка PS4"
                                    else -> info.name
                                }
                            }
                        } ?: "…"
                        val rttText = if (c1.rtt > 0) " · ${c1.rtt} мс" else ""
                        val indicators = buildString {
                            if (combined2.gamepad) append(" 🎮")
                            if (combined2.keyboard) append(" ⌨")
                        }
                        _uiState.value = ControllerUiState.Connected(
                            statusText = "$statusText$rttText$indicators",
                            rtt = c1.rtt,
                            hasGamepad = combined2.gamepad,
                            hasKeyboard = combined2.keyboard,
                            layout = combined2.layout,
                            globalOpacity = combined2.opacity
                        )
                    }
                    is com.control4free.domain.model.ClientState.Reconnecting -> {
                        _uiState.value = ControllerUiState.Connected(
                            statusText = "Переподключение…",
                            rtt = null,
                            hasGamepad = combined2.gamepad,
                            hasKeyboard = combined2.keyboard,
                            layout = combined2.layout,
                            globalOpacity = combined2.opacity
                        )
                    }
                    is com.control4free.domain.model.ClientState.Connecting -> {
                        _uiState.value = ControllerUiState.Connected(
                            statusText = "Подключение…",
                            rtt = null,
                            hasGamepad = combined2.gamepad,
                            hasKeyboard = combined2.keyboard,
                            layout = combined2.layout,
                            globalOpacity = combined2.opacity
                        )
                    }
                    else -> {
                        _uiState.value = ControllerUiState.Disconnected("Нет связи")
                    }
                }
            }
        }
    }

    private fun loadTapHaptics() {
        viewModelScope.launch {
            // Would load from preferences
            tapHaptics = true
        }
    }

    fun onTouchInput(state: PadState) {
        // Check for button press for haptics
        if (tapHaptics && (state.buttons and previousButtons.inv()) != 0) {
            hapticsRepository.tick()
        }

        // Check gyro toggle
        val gyroBit = Kind.GYRO_TOGGLE.bit
        val wasPressed = (previousButtons and gyroBit) != 0
        val isPressed = (state.buttons and gyroBit) != 0
        if (!wasPressed && isPressed) {
            viewModelScope.launch {
                val currentGyro = inputRepository.gyroSteeringEnabled.first()
                inputRepository.setGyroSteeringEnabled(!currentGyro)
            }
        }

        previousButtons = state.buttons
        inputRepository.updateTouchInput(state)
    }

    fun setEditing(editing: Boolean) {
        _uiState.value = (_uiState.value as? ControllerUiState.Connected)?.copy(isEditing = editing) ?: _uiState.value
    }

    fun selectKind(kind: Kind?) {
        _uiState.value = (_uiState.value as? ControllerUiState.Connected)?.copy(selectedKind = kind) ?: _uiState.value
    }

    fun setSelectedScale(scale: Float) {
        _uiState.value = (_uiState.value as? ControllerUiState.Connected)?.let { connected ->
            val newLayout = connected.layout.toMutableMap()
            connected.selectedKind?.let { kind ->
                newLayout[kind] = newLayout[kind]!!.withScale(scale)
            }
            connected.copy(layout = newLayout)
        } ?: _uiState.value
    }

    fun setSelectedOpacity(opacity: Float) {
        _uiState.value = (_uiState.value as? ControllerUiState.Connected)?.let { connected ->
            val newLayout = connected.layout.toMutableMap()
            connected.selectedKind?.let { kind ->
                newLayout[kind] = newLayout[kind]!!.withOpacity(opacity)
            }
            connected.copy(layout = newLayout)
        } ?: _uiState.value
    }

    fun commitLayout() {
        viewModelScope.launch {
            (_uiState.value as? ControllerUiState.Connected)?.layout?.let { layoutRepository.save(it) }
        }
    }

    fun hideSelected() {
        _uiState.value = (_uiState.value as? ControllerUiState.Connected)?.let { connected ->
            connected.selectedKind?.let { kind ->
                val newLayout = connected.layout.toMutableMap()
                newLayout[kind] = newLayout[kind]!!.withVisibility(false)
                connected.copy(layout = newLayout, selectedKind = null)
            } ?: connected
        } ?: _uiState.value
        commitLayout()
    }

    fun restoreKind(kind: Kind) {
        _uiState.value = (_uiState.value as? ControllerUiState.Connected)?.let { connected ->
            val newLayout = connected.layout.toMutableMap()
            newLayout[kind] = kind.defaultLayout().withPosition(0.5f, 0.5f)
            connected.copy(layout = newLayout, selectedKind = kind)
        } ?: _uiState.value
        commitLayout()
    }

    fun resetLayout() {
        viewModelScope.launch { layoutRepository.reset() }
    }

    fun flipPanel() {
        // Handled in UI
    }

    fun onDisconnect() {
        viewModelScope.launch { ps4Repository.disconnect() }
    }

    fun onChangeController() {
        viewModelScope.launch {
            (_uiState.value as? ControllerUiState.Connected)?.let { connected ->
                ps4Repository.pads.first().find { it.mine }?.pad?.let { ps4Repository.leavePad(it) }
            }
        }
    }

    fun toggleTapHaptics() {
        tapHaptics = !tapHaptics
    }
}