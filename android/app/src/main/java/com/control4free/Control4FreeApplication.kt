package com.control4free

import android.app.Application
import com.control4free.common.di.startKoin

class Control4FreeApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        startKoin(this)
    }
}