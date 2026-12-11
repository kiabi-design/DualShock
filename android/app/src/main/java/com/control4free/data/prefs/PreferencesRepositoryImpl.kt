package com.control4free.data.prefs

import android.content.Context
import com.control4free.domain.repository.PreferencesRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged

/**
 * Preferences repository using SharedPreferences.
 * Matches iOS UserDefaults usage.
 */
class PreferencesRepositoryImpl(private val context: Context) : PreferencesRepository {

    private val prefs = context.getSharedPreferences("app_prefs", Context.MODE_PRIVATE)

    private val _host = MutableStateFlow(prefs.getString("host", "") ?: "")
    override val host = _host.distinctUntilChanged().asStateFlow()

    private val _tapHapticsEnabled = MutableStateFlow(prefs.getBoolean("tapHaptics", true))
    override val tapHapticsEnabled = _tapHapticsEnabled.distinctUntilChanged().asStateFlow()

    private val _globalOpacity = MutableStateFlow(prefs.getFloat("globalOpacity", 1f))
    override val globalOpacity = _globalOpacity.distinctUntilChanged().asStateFlow()

    private val _appLanguage = MutableStateFlow(prefs.getString("appLanguage", null))
    override val appLanguage = _appLanguage.distinctUntilChanged().asStateFlow()

    override suspend fun setHost(host: String) {
        prefs.edit().putString("host", host).apply()
        _host.value = host
    }

    override suspend fun setTapHapticsEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("tapHaptics", enabled).apply()
        _tapHapticsEnabled.value = enabled
    }

    override suspend fun setGlobalOpacity(opacity: Float) {
        prefs.edit().putFloat("globalOpacity", opacity.coerceIn(0f, 1f)).apply()
        _globalOpacity.value = opacity.coerceIn(0f, 1f)
    }

    override suspend fun setAppLanguage(lang: String?) {
        prefs.edit().putString("appLanguage", lang).apply()
        _appLanguage.value = lang
    }
}