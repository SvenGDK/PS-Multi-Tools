package com.psmultitools.app.jobs

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.MainActivity
import com.psmultitools.app.R
import com.psmultitools.core.text.t

/**
 * Keeps the app alive while a job runs, also with the screen off, and shows the progress in a notification.
 * It has no own work: the jobs belong to the [JobCenter].
 */
class JobService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var isRunning = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CANCEL) {
            AppHost.jobs.cancelAll()
            return START_NOT_STICKY
        }
        // The system expects the notification within a few seconds, even when the job is done already.
        show()
        if (!isRunning) {
            isRunning = true
            lock()
            update()
        }
        return START_NOT_STICKY
    }

    /** Android ends the work on files after six hours in the background. The connection to a console or drive may go on. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        AppHost.jobs.running.filter { it.kind == JobKind.Work }.forEach {
            it.log.add(t("Android stops this kind of work after six hours in the background. Open the app and start it again."))
            AppHost.jobs.cancel(it)
        }
        if (AppHost.jobs.running.any { it.kind.hasNoLimit }) show(hasFiles = false) else end()
    }

    override fun onDestroy() {
        isRunning = false
        unlock()
        super.onDestroy()
    }

    private fun update() {
        if (!isRunning) return
        if (AppHost.jobs.running.none { it.kind != JobKind.Short }) {
            end()
            return
        }
        show()
        Main.post(1000, ::update)
    }

    private fun end() {
        isRunning = false
        unlock()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    @SuppressLint("InlinedApi") // ServiceCompat leaves the type out where Android does not know it.
    private fun show(hasFiles: Boolean = true) {
        val jobs = AppHost.jobs.running.filter { it.kind != JobKind.Short }
        var type = 0
        if (jobs.isEmpty() || jobs.any { it.kind.hasNoLimit }) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
        if (hasFiles && jobs.any { it.kind == JobKind.Work }) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        try {
            ServiceCompat.startForeground(this, NOTIFICATION, Notifications.progress(this, jobs), type)
        } catch (error: IllegalStateException) {
            // The time for this kind of work is used up for today, or the app is no longer in front. The jobs go on as long as the app is open.
            AppLog.warn("JobService", "The service could not start", error)
        }
    }

    @SuppressLint("WakelockTimeout") // The lock ends with the service, and the service ends with the last job.
    private fun lock() {
        wakeLock = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "PSMultiTools:job").apply { acquire() }
        // Up to Android 13 only this mode also works with the screen off. Android 14 has turned it off.
        @Suppress("DEPRECATION")
        val mode = if (Build.VERSION.SDK_INT >= 34) WifiManager.WIFI_MODE_FULL_LOW_LATENCY else WifiManager.WIFI_MODE_FULL_HIGH_PERF
        wifiLock = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager).createWifiLock(mode, "PSMultiTools:job").apply { acquire() }
    }

    private fun unlock() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wifiLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        wifiLock = null
    }

    companion object {
        private const val ACTION_CANCEL = "com.psmultitools.CANCEL"
        private const val NOTIFICATION = 1

        fun start(context: Context) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, JobService::class.java))
            } catch (error: IllegalStateException) {
                // Only possible when a job starts while the app is in the background.
                AppLog.warn("JobService", "The service could not start", error)
            }
        }

        internal fun cancelIntent(context: Context): PendingIntent =
            PendingIntent.getService(context, 1, Intent(context, JobService::class.java).setAction(ACTION_CANCEL), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
}

/** The notifications of the app. */
object Notifications {
    private const val PROGRESS = "progress"
    private const val RESULTS = "results"
    private const val RESULT = 2

    val permission: String? = if (Build.VERSION.SDK_INT >= 33) android.Manifest.permission.POST_NOTIFICATIONS else null

    fun isAllowed(context: Context): Boolean = permission == null || context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    /** Creates the channels, or renames them after a change of the language. */
    fun createChannels(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(PROGRESS, t("Running jobs"), NotificationManager.IMPORTANCE_LOW))
        manager.createNotificationChannel(NotificationChannel(RESULTS, t("Finished jobs"), NotificationManager.IMPORTANCE_DEFAULT))
    }

    fun progress(context: Context, jobs: List<Job>): Notification {
        val first = jobs.firstOrNull()
        val builder = NotificationCompat.Builder(context, PROGRESS)
            .setSmallIcon(R.drawable.notification)
            .setContentIntent(openIntent(context, first?.toolId))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        if (first == null) return builder.setContentTitle(context.getString(R.string.app_name)).build()
        val fraction = first.progress.fraction
        val percent = ((fraction ?: 0.0) * 100).toInt()
        builder.setContentTitle(if (jobs.size == 1) first.title else t(jobs.size, "{0} job is running", "{0} jobs are running", jobs.size))
            .setContentText(first.amount.ifEmpty { first.progress.status })
            .setStyle(NotificationCompat.ProgressStyle().setProgressIndeterminate(fraction == null).setProgress(percent))
            .addAction(0, t("Cancel"), JobService.cancelIntent(context))
            .setRequestPromotedOngoing(true)
        if (fraction != null) builder.setShortCriticalText("$percent %")
        return builder.build()
    }

    /** Takes the result of the last job of a tool away, because a new one has started. */
    fun clearResult(context: Context, toolId: String) = NotificationManagerCompat.from(context).cancel(toolId, RESULT)

    /** Tells about the end of a job that ran in the background. */
    fun result(context: Context, job: Job) {
        if (!isAllowed(context)) return
        val message = job.result?.message ?: return
        val notification = NotificationCompat.Builder(context, RESULTS)
            .setSmallIcon(R.drawable.notification)
            .setContentTitle(job.title)
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setContentIntent(openIntent(context, job.toolId))
            .setAutoCancel(true)
            .build()
        try {
            NotificationManagerCompat.from(context).notify(job.toolId, RESULT, notification)
        } catch (error: SecurityException) {
            AppLog.warn("Notifications", "Not allowed", error)
        }
    }

    private fun openIntent(context: Context, toolId: String?): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra(MainActivity.TOOL, toolId)
        return PendingIntent.getActivity(context, toolId.hashCode(), intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
}
