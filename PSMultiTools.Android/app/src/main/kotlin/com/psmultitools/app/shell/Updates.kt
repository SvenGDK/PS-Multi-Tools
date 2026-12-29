package com.psmultitools.app.shell

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.BuildConfig
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.t
import com.psmultitools.core.updates.NewVersion
import com.psmultitools.core.updates.UpdateCheck
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Looks for new versions of the app. The user installs them, the app only tells about them. */
object Updates {
    /** What the last check has found, in words for the user. */
    var text by mutableStateOf("")
        private set
    var isChecking by mutableStateOf(false)
        private set
    var found by mutableStateOf<NewVersion?>(null)
        private set

    /** A silent check only reports when there is a new version. */
    fun check(isSilent: Boolean) {
        if (isChecking) return
        isChecking = true
        text = t("Checking for a new version")
        AppHost.scope.launch {
            try {
                val version = withContext(Dispatchers.IO) { UpdateCheck.find(BuildConfig.VERSION_NAME) }
                found = version
                text = if (version == null) t("You have the latest version.") else t("Version {0} is available.", version.name)
                if (isSilent && version != null) AppHost.toast(t("PS Multi Tools {0} is available.", version.name), t("Show")) { AppHost.navigator.open(Page.About) }
            } catch (error: Exception) {
                AppLog.info("Updates", "The check failed", error)
                text = if (isSilent) "" else t("The check failed. {0}", describe(error))
            } finally {
                isChecking = false
            }
        }
    }
}
