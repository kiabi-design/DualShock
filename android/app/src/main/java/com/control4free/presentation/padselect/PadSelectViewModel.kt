package com.control4free.presentation.padselect

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.control4free.domain.model.PadInfo
import com.control4free.domain.repository.PS4Repository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch

sealed interface PadSelectUiState {
    data class Loading : PadSelectUiState
    data class Ready(
        val pads: List<PadInfo>,
        val message: String? = null,
        val isReconnecting: Boolean = false
    ) : PadSelectUiState
    data class Claiming(val padIndex: Int) : PadSelectUiState
    data class Error(val message: String) : PadSelectUiState
}

class PadSelectViewModel(
    private val ps4Repository: PS4Repository
) : ViewModel() {

    private val _uiState = MutableStateFlow<PadSelectUiState>(PadSelectUiState.Loading())
    val uiState = _uiState.asStateFlow()

    init {
        observe()
    }

    private fun observe() {
        viewModelScope.launch {
            combine(
                ps4Repository.pads,
                ps4Repository.state
            ) { pads, state ->
                when (state) {
                    is com.control4free.domain.model.ClientState.Reconnecting -> {
                        PadSelectUiState.Ready(pads, "Переподключение…", true)
                    }
                    is com.control4free.domain.model.ClientState.Connected -> {
                        PadSelectUiState.Ready(pads)
                    }
                    else -> PadSelectUiState.Loading()
                }
            }.collect { _uiState.value = it }
        }
    }

    fun onPadClick(padIndex: Int) {
        _uiState.value = PadSelectUiState.Claiming(padIndex)
        viewModelScope.launch {
            ps4Repository.claimPad(padIndex).onFailure { e ->
                _uiState.value = PadSelectUiState.Error(e.message ?: "Не удалось занять контроллер")
            }
        }
    }

    fun onDisconnectClick() {
        viewModelScope.launch {
            ps4Repository.disconnect()
        }
    }

    private fun describe(info: PadInfo): String {
        if (info.clients == 1 && !info.mine) return "Занят на другом устройстве"
        return when (info.state) {
            "free" -> "Свободен"
            "connecting" -> "Создаётся…"
            "select" -> "Ждёт выбора пользователя"
            "ready" -> if (info.user.isBlank()) "Готов" else info.user
            "paused" -> "Пауза"
            "error" -> "Ошибка"
            else -> info.state
        }
    }
}