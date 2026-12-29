package com.psmultitools.app

import android.app.Application

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        AppHost.start(this)
    }
}
