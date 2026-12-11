package com.control4free.presentation.connect

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.control4free.domain.repository.DiscoveryRepository
import com.control4free.domain.repository.PS4Repository
import com.control4free.domain.repository.PreferencesRepository
import com.control4free.domain.repository.QRRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

sealed interface ConnectUiState {
    data class Idle(val savedHost: String?) : ConnectUiState
    data class Connecting(val host: String) : ConnectUiState
    data class Testing(val host: String) : ConnectUiState
    data class Scanning : ConnectUiState
    data class Success(val host: String) : ConnectUiState
    data class Error(val message: String) : ConnectUiState
    data class QrScanned(val url: String) : ConnectUiState
}

class ConnectViewModel(
    private val ps4Repository: PS4Repository,
    private val discoveryRepository: DiscoveryRepository,
    private val preferencesRepository: PreferencesRepository,
    private val qrRepository: QRRepository
) : ViewModel() {

    private val _uiState = MutableStateFlow<ConnectUiState>(ConnectUiState.Idle(null))
    val uiState = _uiState.asStateFlow()

    init {
        loadSavedHost()
    }

    private fun loadSavedHost() {
        viewModelScope.launch {
            preferencesRepository.host.first().let { host ->
                _uiState.value = ConnectUiState.Idle(host.takeIf { it.isNotBlank() })
            }
        }
    }

    fun onConnectClick(host: String) {
        val normalized = normalizeHost(host) ?: return
        _uiState.value = ConnectUiState.Connecting(normalized)
        viewModelScope.launch {
            ps4Repository.connect(normalized).onSuccess {
                preferencesRepository.setHost(normalized)
                _uiState.value = ConnectUiState.Success(normalized)
            }.onFailure { e ->
                _uiState.value = ConnectUiState.Error(e.message ?: "Connection failed")
            }
        }
    }

    fun onTestClick(host: String) {
        val normalized = normalizeHost(host) ?: return
        _uiState.value = ConnectUiState.Testing(normalized)
        viewModelScope.launch {
            ps4Repository.testConnection(normalized).onSuccess { msg ->
                _uiState.value = ConnectUiState.Error("$msg — Попробуйте подключиться")
            }.onFailure { e ->
                _uiState.value = ConnectUiState.Error(e.message ?: "Test failed")
            }
        }
    }

    fun onFindClick() {
        _uiState.value = ConnectUiState.Scanning
        viewModelScope.launch {
            discoveryRepository.scan().onSuccess { host ->
                if (host.isNotBlank()) {
                    _uiState.value = ConnectUiState.Connecting(host)
                    ps4Repository.connect(host).onSuccess {
                        preferencesRepository.setHost(host)
                        _uiState.value = ConnectUiState.Success(host)
                    }.onFailure { e ->
                        _uiState.value = ConnectUiState.Error(e.message ?: "Connection failed")
                    }
                } else {
                    _uiState.value = ConnectUiState.Error("PS4 не найдена. Проверьте, что Control4Free запущен на консоли.")
                }
            }.onFailure { e ->
                _uiState.value = ConnectUiState.Error(e.message ?: "Scan failed")
            }
        }
    }

    fun onQrScanned(url: String) {
        val host = extractHostFromUrl(url) ?: return
        _uiState.value = ConnectUiState.QrScanned(host)
        onConnectClick(host)
    }

    private fun normalizeHost(input: String): String? {
        var text = input.trim()
        for (prefix in listOf("http://", "https://")) {
            if (text.startsWith(prefix, ignoreCase = true)) {
                text = text.substring(prefix.length)
            }
        }
        if (text.contains("/")) {
            text = text.substringBefore("/")
        }
        val parts = text.split(":", limit = 2)
        if (parts.size > 2) return null
        val ip = parts[0]
        val octets = ip.split(".")
        if (octets.size != 4) return null
        for (octet in octets) {
            if (octet.length > 3) return null
            val n = octet.toIntOrNull() ?: return null
            if (n < 0 || n > 255) return null
        }
        val port = parts.getOrElse(1) { "4264" }.toIntOrNull() ?: return null
        if (port !in 1..65535) return null
        return "$ip:$port"
    }

    private fun extractHostFromUrl(url: String): String? {
        var text = url.trim()
        for (prefix in listOf("http://", "https://")) {
            if (text.startsWith(prefix, ignoreCase = true)) {
                text = text.substring(prefix.length)
            }
        }
        if (text.contains("/")) text = text.substringBefore("/")
        val parts = text.split(":", limit = 2)
        if (parts.size > 2) return null
        val ip = parts[0]
        val octets = ip.split(".")
        if (octets.size != 4) return null
        for (octet in octets) {
            val n = octet.toIntOrNull() ?: return null
            if (n < 0 || n > 255) return null
        }
        val port = parts.getOrElse(1) { "4264" }
        return "$ip:$port"
    }
}