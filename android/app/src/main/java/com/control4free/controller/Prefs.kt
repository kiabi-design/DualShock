package com.control4free.controller

import android.content.Context
import android.content.SharedPreferences

/** SharedPreferences wrapper: the Android counterpart of UserDefaults (same key names as the iOS app). */
object Prefs {
    private lateinit var sp: SharedPreferences

    /** True when the app starts with no saved data at all: a new install, not an update. */
    var isFreshInstall = false
        private set

    fun init(context: Context) {
        sp = context.applicationContext.getSharedPreferences("control4free", Context.MODE_PRIVATE)
        isFreshInstall = sp.all.isEmpty()
    }

    fun has(key: String) = sp.contains(key)
    fun remove(key: String) = sp.edit().remove(key).apply()

    fun string(key: String): String? = sp.getString(key, null)
    fun putString(key: String, value: String?) {
        if (value == null) sp.edit().remove(key).apply() else sp.edit().putString(key, value).apply()
    }

    fun bool(key: String, default: Boolean = false): Boolean = sp.getBoolean(key, default)
    fun putBool(key: String, value: Boolean) = sp.edit().putBoolean(key, value).apply()

    fun float(key: String, default: Float = 0f): Float =
        try { sp.getFloat(key, default) } catch (e: ClassCastException) { default }
    fun putFloat(key: String, value: Float) = sp.edit().putFloat(key, value).apply()

    fun int(key: String, default: Int = 0): Int =
        try { sp.getInt(key, default) } catch (e: ClassCastException) { default }
    fun putInt(key: String, value: Int) = sp.edit().putInt(key, value).apply()

    fun string(key: String, default: String): String = sp.getString(key, default) ?: default

    fun double(key: String, default: Double = 0.0): Double = float(key, default.toFloat()).toDouble()
    fun putDouble(key: String, value: Double) = putFloat(key, value.toFloat())
}
