package com.control4free.data.prefs

import android.content.Context
import com.control4free.domain.model.ElementLayout
import com.control4free.domain.model.Kind
import com.control4free.domain.repository.LayoutRepository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.withContext
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/**
 * Layout repository using SharedPreferences for persistence.
 * Matches iOS LayoutStore.swift logic.
 */
class LayoutRepositoryImpl(
    private val context: Context,
    private val json: Json = Json { ignoreUnknownKeys = true }
) : LayoutRepository {

    private val prefs = context.getSharedPreferences("layout", Context.MODE_PRIVATE)
    private val KEY = "layout.v1"

    private val _layout = MutableStateFlow<Map<Kind, ElementLayout>>(emptyMap())
    override val layout: Flow<Map<Kind, ElementLayout>> = _layout

    init {
        load()
    }

    override suspend fun save(layout: Map<Kind, ElementLayout>) = withContext(Dispatchers.IO) {
        val raw = layout.mapKeys { it.key.name }
        prefs.edit().putString(KEY, json.encodeToString(raw)).apply()
        _layout.value = layout
    }

    override suspend fun reset() = withContext(Dispatchers.IO) {
        prefs.edit().remove(KEY).apply()
        load()
    }

    private fun load() {
        val saved = prefs.getString(KEY, "") ?: ""
        val defaults = getDefaults()
        if (saved.isBlank()) {
            _layout.value = defaults
            return
        }
        try {
            val decoded = json.decodeFromString<Map<String, ElementLayout>>(saved) ?: emptyMap()
            val merged = mutableMapOf<Kind, ElementLayout>()
            for (kind in Kind.values()) {
                merged[kind] = decoded[kind.name] ?: defaults[kind]!!
            }
            _layout.value = merged
        } catch (e: Exception) {
            _layout.value = defaults
        }
    }

    private fun getDefaults(): Map<Kind, ElementLayout> {
        return mapOf(
            Kind.L2 to ElementLayout(0.07f, 0.08f, 1f, true, 1f),
            Kind.L1 to ElementLayout(0.19f, 0.08f, 1f, true, 1f),
            Kind.R1 to ElementLayout(0.81f, 0.08f, 1f, true, 1f),
            Kind.R2 to ElementLayout(0.93f, 0.08f, 1f, true, 1f),
            Kind.SHARE to ElementLayout(0.37f, 0.09f, 1f, true, 1f),
            Kind.OPTIONS to ElementLayout(0.63f, 0.09f, 1f, true, 1f),
            Kind.GYRO_TOGGLE to ElementLayout(0.50f, 0.09f, 1f, true, 1f),
            Kind.TOUCHPAD to ElementLayout(0.50f, 0.36f, 1f, true, 1f),
            Kind.UP to ElementLayout(0.13f, 0.28f, 1f, true, 1f),
            Kind.LEFT to ElementLayout(0.06f, 0.42f, 1f, true, 1f),
            Kind.RIGHT to ElementLayout(0.20f, 0.42f, 1f, true, 1f),
            Kind.DOWN to ElementLayout(0.13f, 0.56f, 1f, true, 1f),
            Kind.TRIANGLE to ElementLayout(0.87f, 0.28f, 1f, true, 1f),
            Kind.SQUARE to ElementLayout(0.80f, 0.42f, 1f, true, 1f),
            Kind.CIRCLE to ElementLayout(0.94f, 0.42f, 1f, true, 1f),
            Kind.CROSS to ElementLayout(0.87f, 0.56f, 1f, true, 1f),
            Kind.LEFT_STICK to ElementLayout(0.32f, 0.72f, 1f, true, 1f),
            Kind.RIGHT_STICK to ElementLayout(0.68f, 0.72f, 1f, true, 1f),
            Kind.PS to ElementLayout(0.50f, 0.64f, 1f, true, 1f),
            Kind.L3 to ElementLayout(0.42f, 0.88f, 1f, true, 1f),
            Kind.R3 to ElementLayout(0.58f, 0.88f, 1f, true, 1f)
        )
    }
}