package com.control4free

import android.app.Application

class Control4FreeApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Koin is initialized in MainActivity.onCreate
    }
}