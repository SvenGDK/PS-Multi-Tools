package com.psmultitools.app

import android.annotation.SuppressLint
import android.app.Application
import android.os.Environment
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.jobs.DownloadCenter
import com.psmultitools.app.jobs.Job
import com.psmultitools.app.jobs.JobCenter
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.Notifications
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.pages.DownloadsState
import com.psmultitools.app.settings.Languages
import com.psmultitools.app.settings.SettingsStore
import com.psmultitools.app.settings.SystemClock
import com.psmultitools.app.shell.AppIconMenu
import com.psmultitools.app.shell.Dialogs
import com.psmultitools.app.shell.Navigator
import com.psmultitools.app.shell.Page
import com.psmultitools.app.shell.Permissions
import com.psmultitools.app.shell.Pickers
import com.psmultitools.app.shell.Updates
import com.psmultitools.app.storage.AndroidDatabase
import com.psmultitools.app.storage.DataFiles
import com.psmultitools.app.storage.OutputFolder
import com.psmultitools.app.storage.TemporaryFiles
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolRegistry
import com.psmultitools.app.tools.allTools
import com.psmultitools.app.tools.connection.SenderTool
import com.psmultitools.app.tools.library.LIBRARY
import com.psmultitools.app.tools.library.LibraryTool
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.downloads.DownloadCatalog
import com.psmultitools.core.downloads.DownloadResolver
import com.psmultitools.core.downloads.GuideCatalog
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.SqlDatabases
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.shownPath
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.Web
import com.psmultitools.core.ps5.ConsoleBackups
import com.psmultitools.core.ps5.GitHubReleases
import com.psmultitools.core.ps5.PayloadStore
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileNotFoundException

/** Everything that exists once in the app. */
@SuppressLint("StaticFieldLeak") // Its parts only hold the application, which lives as long as they do.
object AppHost {
    private const val SENDER = "ps5.pkg-sender"
    private const val BACKUPS = "Backups"
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    lateinit var context: Application
        private set
    lateinit var settings: SettingsStore
        private set
    lateinit var network: HomeNetwork
        private set
    lateinit var output: OutputFolder
        private set
    lateinit var jobs: JobCenter
        private set
    lateinit var permissions: Permissions
        private set
    lateinit var tools: ToolRegistry
        private set

    val downloads = DownloadCenter()

    /** The download list. It is empty for a moment after the start. */
    var catalog by mutableStateOf(DownloadCatalog("[]"))
        private set
    var guides by mutableStateOf(GuideCatalog("[]"))
        private set

    /** Finds the newest files of the projects in the list. */
    val resolver = DownloadResolver()

    /** Address of the server for files without an official source, null when neither the settings nor this version have one. */
    val downloadServer: String? get() = catalog.mirrorOr(settings.current.downloadServer)

    /** Payloads from the release pages of their projects. */
    val payloads by lazy { PayloadStore(DiskFolder(File(context.cacheDir, "Payloads")), GitHubReleases(resolver)) }

    /** Original files of consoles from before a change, in the folder Backups of the output folder. */
    val backups by lazy { ConsoleBackups(TemporaryFiles.folder(context)) { isNeeded -> if (isNeeded) output.open().folder(BACKUPS) else output.find()?.find(BACKUPS) as? StorageFolder } }

    /** Lists of game titles that the user has given to the app. */
    val dataFiles by lazy { DataFiles(DiskFolder(File(context.filesDir, "lists")), context.assets) }

    val navigator = Navigator()
    val dialogs = Dialogs()
    val pickers = Pickers()
    val snackbars = SnackbarHostState()

    /** True while the user sees the app. */
    var isVisible by mutableStateOf(false)

    /** Changes with the language. The whole user interface is drawn again then. */
    var textVersion by mutableIntStateOf(0)
        private set

    fun start(app: Application) {
        AppLog.start(app)
        context = app
        settings = SettingsStore(app)
        network = HomeNetwork(app)
        permissions = Permissions(app)
        output = OutputFolder(app, settings, permissions)
        jobs = JobCenter(app)
        Connections.binder = network
        Web.userAgent = "PSMultiTools/${BuildConfig.VERSION_NAME}"
        SqlDatabases.register(AndroidDatabase::open)
        val storage = Environment.getExternalStorageDirectory().path + "/"
        shownPath = { it.path.removePrefix(storage) }
        SystemClock.use(app)
        Languages.apply(app, settings)
        tools = ToolRegistry(allTools())
        Notifications.createChannels(app)
        scope.launch(Dispatchers.IO) {
            TemporaryFiles.clear(app)
            AppIconMenu.update(app)
        }
        scope.launch { dataFiles.load() }
        scope.launch {
            val (downloads, links) = withContext(Dispatchers.IO) { DownloadCatalog(readData("downloads.json")!!, readData("mirror.txt")) to GuideCatalog(readData("guides.json")!!) }
            catalog = downloads
            guides = links
        }
        if (settings.current.checksForUpdates) Updates.check(isSilent = true)
    }

    /** Reads a list that is part of the app, null when this version does not have it. */
    private fun readData(name: String): String? = try {
        context.assets.open("data/$name").use { it.readBytes().decodeToString() }
    } catch (_: FileNotFoundException) {
        null
    }

    /** Called when the language of the app or of the system may have changed. */
    fun refreshLanguage() {
        val before = Texts.current
        Languages.apply(context, settings)
        if (Texts.current != before) onLanguageChanged()
    }

    fun onLanguageChanged() {
        textVersion++
        Notifications.createChannels(context)
        scope.launch(Dispatchers.IO) { AppIconMenu.update(context) }
    }

    /** Opens the page of a tool, with files when there are some. */
    fun openTool(id: String, files: List<StorageEntry> = emptyList()) {
        if (id == DownloadCenter.ID) {
            navigator.open(Page.Downloads)
            return
        }
        val info = tools.find(id) ?: return
        val tool = tools.page(info)
        settings.update { it.copy(recentTools = (listOf(id) + (it.recentTools - id)).take(8)) }
        navigator.open(Page.Tool(id))
        AppIconMenu.reportUse(context, id)
        if (files.isNotEmpty()) tool.open(files)
    }

    /** Opens the page that has started a job. */
    fun openJob(job: Job) {
        downloads.entryOf(job)?.let(DownloadsState::show)
        openTool(job.toolId)
    }

    /** Opens the library with the backups of one console. */
    fun openLibrary(console: ConsoleId) {
        openTool(LIBRARY)
        (tools.find(LIBRARY)?.let(tools::page) as? LibraryTool)?.show(console)
    }

    /** Adds a package from the internet to the list of the sender. */
    fun openLink(address: String) {
        openTool(SENDER)
        (tools.find(SENDER)?.let(tools::page) as? SenderTool)?.openAddress(address)
    }

    fun isShown(tool: Tool): Boolean = isVisible && navigator.current == pageOf(tool.info.id)

    private fun pageOf(id: String): Page = if (id == DownloadCenter.ID) Page.Downloads else Page.Tool(id)

    /** Tells the user about the end of a job when its page is not visible. */
    fun onJobEnd(job: Job) {
        if (job.state == JobState.Cancelled || (isVisible && navigator.current == pageOf(job.toolId))) return
        val message = job.result?.message.orEmpty()
        if (message.isEmpty()) return
        if (isVisible) toast(message, t("Show")) { openJob(job) } else Notifications.result(context, job)
    }

    /** Shows a short message at the bottom of the screen. */
    fun toast(message: String, action: String? = null, onAction: () -> Unit = {}) {
        scope.launch {
            snackbars.currentSnackbarData?.dismiss()
            if (snackbars.showSnackbar(message, action, duration = if (action == null) SnackbarDuration.Short else SnackbarDuration.Long) == SnackbarResult.ActionPerformed) onAction()
        }
    }
}
