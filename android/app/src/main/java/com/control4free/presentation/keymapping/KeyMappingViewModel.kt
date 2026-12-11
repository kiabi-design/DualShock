package com.control4free.presentation.keymapping

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.control4free.domain.model.Kind
import com.control4free.domain.repository.InputRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

sealed interface KeyMappingUiState {
    data class Ready(val mappings: List<MappingItem>) : KeyMappingUiState
    data class Editing(val keyCode: String, val currentKind: Kind?) : KeyMappingUiState
    object Adding : KeyMappingUiState
}

data class MappingItem(val keyCode: String, val kind: Kind, val displayName: String)

class KeyMappingViewModel(
    private val inputRepository: InputRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow<KeyMappingUiState>(KeyMappingUiState.Ready(emptyList()))
    val uiState = _uiState.asStateFlow()

    private val allKinds = Kind.values().filter { it != Kind.LEFT_STICK && it != Kind.RIGHT_STICK }
        .sortedBy { it.titleKey }

    init {
        loadMappings()
    }

    private fun loadMappings() {
        viewModelScope.launch {
            inputRepository.keyMapping.collect { mapping ->
                val items = mapping.entries.toList().sortedBy { it.key }.map { entry ->
                    MappingItem(entry.key, entry.value, formatKeyCode(entry.key))
                }
                _uiState.value = KeyMappingUiState.Ready(items)
            }
        }
    }

    fun onEditClick(keyCode: String, kind: Kind?) {
        _uiState.value = KeyMappingUiState.Editing(keyCode, kind)
    }

    fun onAddClick() {
        _uiState.value = KeyMappingUiState.Adding
    }

    fun onKindSelected(keyCode: String, kind: Kind?) {
        viewModelScope.launch {
            inputRepository.setKeyMapping(keyCode, kind)
        }
        _uiState.value = KeyMappingUiState.Ready(emptyList()) // will reload
    }

    fun onDeleteClick(keyCode: String) {
        viewModelScope.launch {
            inputRepository.setKeyMapping(keyCode, null)
        }
    }

    fun onResetClick() {
        viewModelScope.launch {
            inputRepository.resetKeyMapping()
        }
    }

    fun onDone() {
        loadMappings()
    }

    private fun formatKeyCode(code: String): String {
        return when (code) {
            "KEYCODE_A" -> "A"; "KEYCODE_B" -> "B"; "KEYCODE_C" -> "C"; "KEYCODE_D" -> "D"
            "KEYCODE_E" -> "E"; "KEYCODE_F" -> "F"; "KEYCODE_G" -> "G"; "KEYCODE_H" -> "H"
            "KEYCODE_I" -> "I"; "KEYCODE_J" -> "J"; "KEYCODE_K" -> "K"; "KEYCODE_L" -> "L"
            "KEYCODE_M" -> "M"; "KEYCODE_N" -> "N"; "KEYCODE_O" -> "O"; "KEYCODE_P" -> "P"
            "KEYCODE_Q" -> "Q"; "KEYCODE_R" -> "R"; "KEYCODE_S" -> "S"; "KEYCODE_T" -> "T"
            "KEYCODE_U" -> "U"; "KEYCODE_V" -> "V"; "KEYCODE_W" -> "W"; "KEYCODE_X" -> "X"
            "KEYCODE_Y" -> "Y"; "KEYCODE_Z" -> "Z"
            "KEYCODE_0" -> "0"; "KEYCODE_1" -> "1"; "KEYCODE_2" -> "2"; "KEYCODE_3" -> "3"
            "KEYCODE_4" -> "4"; "KEYCODE_5" -> "5"; "KEYCODE_6" -> "6"; "KEYCODE_7" -> "7"
            "KEYCODE_8" -> "8"; "KEYCODE_9" -> "9"
            "KEYCODE_SPACE" -> "Space"; "KEYCODE_ENTER" -> "Enter"; "KEYCODE_ESCAPE" -> "Esc"
            "KEYCODE_TAB" -> "Tab"; "KEYCODE_SHIFT_LEFT" -> "L-Shift"; "KEYCODE_SHIFT_RIGHT" -> "R-Shift"
            "KEYCODE_CTRL_LEFT" -> "L-Ctrl"; "KEYCODE_CTRL_RIGHT" -> "R-Ctrl"
            "KEYCODE_ALT_LEFT" -> "L-Alt"; "KEYCODE_ALT_RIGHT" -> "R-Alt"
            "KEYCODE_META_LEFT" -> "L-Cmd"; "KEYCODE_META_RIGHT" -> "R-Cmd"
            "KEYCODE_DPAD_UP" -> "↑"; "KEYCODE_DPAD_DOWN" -> "↓"
            "KEYCODE_DPAD_LEFT" -> "←"; "KEYCODE_DPAD_RIGHT" -> "→"
            "KEYCODE_F1" -> "F1"; "KEYCODE_F2" -> "F2"; "KEYCODE_F3" -> "F3"; "KEYCODE_F4" -> "F4"
            "KEYCODE_F5" -> "F5"; "KEYCODE_F6" -> "F6"; "KEYCODE_F7" -> "F7"; "KEYCODE_F8" -> "F8"
            "KEYCODE_F9" -> "F9"; "KEYCODE_F10" -> "F10"; "KEYCODE_F11" -> "F11"; "KEYCODE_F12" -> "F12"
            "KEYCODE_BACKSPACE" -> "Backspace"; "KEYCODE_MINUS" -> "-"; "KEYCODE_EQUALS" -> "="
            "KEYCODE_LEFT_BRACKET" -> "["; "KEYCODE_RIGHT_BRACKET" -> "]"
            "KEYCODE_BACKSLASH" -> "\\"; "KEYCODE_SEMICOLON" -> ";"
            "KEYCODE_APOSTROPHE" -> "'"; "KEYCODE_GRAVE" -> "`"
            "KEYCODE_COMMA" -> ","; "KEYCODE_PERIOD" -> "."; "KEYCODE_SLASH" -> "/"
            "KEYCODE_CAPS_LOCK" -> "Caps"
            else -> code
        }
    }
}