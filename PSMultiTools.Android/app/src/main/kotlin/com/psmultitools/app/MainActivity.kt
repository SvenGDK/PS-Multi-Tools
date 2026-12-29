package com.psmultitools.app

import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.View
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.IntentCompat
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import com.psmultitools.app.shell.AppScreen
import com.psmultitools.app.shell.FileOpener
import com.psmultitools.app.shell.styleSystemBars

/** The only window of the app. Everything it shows belongs to [AppHost], so a new window after a change of the screen goes on where the old one stopped. */
class MainActivity : ComponentActivity() {
    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { AppHost.permissions.onAnswer(it) }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        styleSystemBars()
        super.onCreate(savedInstanceState)
        // The way through the app is only missing when the system has ended the app in the background.
        savedInstanceState?.getString(PAGES)?.let { if (AppHost.navigator.stack.size == 1) AppHost.navigator.restore(it) }
        AppHost.permissions.launcher = permission::launch
        setContent { AppScreen() }
        // Android 8 always gives the focus to something. In a text field, it would open the keyboard without a tap.
        if (Build.VERSION.SDK_INT < 28) findViewById<View>(android.R.id.content).isFocusableInTouchMode = true
        if (savedInstanceState == null) handle(intent)
    }

    override fun onStart() {
        super.onStart()
        AppHost.isVisible = true
        AppHost.refreshLanguage()
    }

    override fun onStop() {
        AppHost.isVisible = false
        super.onStop()
    }

    override fun onDestroy() {
        if (isFinishing) AppHost.permissions.launcher = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        AppHost.refreshLanguage()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(PAGES, AppHost.navigator.save())
    }

    /** Opens the page of a notification, or files and links from other apps. */
    private fun handle(intent: Intent) {
        intent.getStringExtra(TOOL)?.let {
            AppHost.openTool(it)
            return
        }
        // Without this flag, Android would open the same files again when the user returns through the list of apps.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val files: List<Uri> = when (intent.action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND -> listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
            Intent.ACTION_SEND_MULTIPLE -> IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
            else -> return
        }
        if (files.isNotEmpty()) FileOpener.openUris(files) else intent.getStringExtra(Intent.EXTRA_TEXT)?.let(FileOpener::openText)
    }

    companion object {
        const val TOOL = "tool"
        private const val PAGES = "pages"
    }
}
