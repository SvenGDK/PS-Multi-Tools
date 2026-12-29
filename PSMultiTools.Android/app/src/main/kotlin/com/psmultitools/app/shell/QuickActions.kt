package com.psmultitools.app.shell

import android.app.Application
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.graphics.vector.toPath
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.createBitmap
import androidx.core.graphics.drawable.IconCompat
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.MainActivity
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.text.t

/** One of the most common actions. The start page shows them, and so does the menu of the app icon on the home screen. */
internal class QuickAction(val tool: ToolInfo, val title: String, val text: String)

internal fun quickActions(): List<QuickAction> = listOfNotNull(
    quickAction("ps5.pkg-sender", t("Send packages"), t("Install games and updates on a PS4 or PS5")),
    quickAction("payload.sender", t("Send payloads"), t("Start homebrew on a PS4 or PS5")),
    quickAction("ftp.browser", t("Console files"), t("Browse, copy and edit over FTP")),
    quickAction("ps3.netsrv", t("Share games"), t("Play games of this device on a PS3")),
)

private fun quickAction(id: String, title: String, text: String): QuickAction? = AppHost.tools.find(id)?.let { QuickAction(it, title, text) }

/** The menu that appears after a long press on the app icon. */
internal object AppIconMenu {
    /** Size of the picture with the round border that the system cuts off, see "Adaptive icons" in the Android documentation. */
    private const val SIZE = 216
    private const val ICON = 84f

    /** Writes the actions in the current language. */
    fun update(app: Application) = try {
        ShortcutManagerCompat.setDynamicShortcuts(app, quickActions().map { create(app, it) })
    } catch (error: RuntimeException) {
        // The system refuses changes until the user has unlocked the device once.
        AppLog.warn("AppIconMenu", "The menu of the app icon could not be changed", error)
        false
    }

    /** Tells the home screen that the user has opened a tool. Some home screens suggest the actions that a user needs most. */
    fun reportUse(app: Application, tool: String) {
        if (ShortcutManagerCompat.getDynamicShortcuts(app).any { it.id == tool }) ShortcutManagerCompat.reportShortcutUsed(app, tool)
    }

    private fun create(app: Application, action: QuickAction) = ShortcutInfoCompat.Builder(app, action.tool.id)
        .setShortLabel(action.title)
        .setIcon(IconCompat.createWithAdaptiveBitmap(draw(action.tool.icon())))
        .setIntent(Intent(app, MainActivity::class.java).setAction(Intent.ACTION_VIEW).putExtra(MainActivity.TOOL, action.tool.id))
        .build()

    private fun draw(icon: ImageVector): Bitmap {
        val bitmap = createBitmap(SIZE, SIZE)
        val canvas = Canvas(bitmap)
        canvas.drawColor(BACKGROUND)
        canvas.translate((SIZE - ICON) / 2, (SIZE - ICON) / 2)
        canvas.scale(ICON / icon.viewportWidth, ICON / icon.viewportHeight)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        for (path in icon.root.filterIsInstance<VectorPath>()) {
            paint.strokeWidth = path.strokeLineWidth
            canvas.drawPath(path.pathData.toPath().asAndroidPath(), paint)
        }
        return bitmap
    }

    /** The blue of the app. */
    private const val BACKGROUND = 0xFF2F7DF6.toInt()
}
