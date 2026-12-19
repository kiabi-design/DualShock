package com.control4free.controller

import android.app.Application

class C4FApp : Application() {
    /** The root controller lives as long as the process, so rotation / activity recreation never drops the PS4 link. */
    lateinit var controller: AppController
        private set

    override fun onCreate() {
        super.onCreate()
        Prefs.init(this)
        Lang.load()
        com.control4free.controller.ui.Theme.load()
        InputManager.init(this)
        NetworkBinder.start(this)
        controller = AppController(this)
    }
}
