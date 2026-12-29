package com.psmultitools.app.tools.editors

import android.util.AtomicFile
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.util.Base64
import java.util.concurrent.Executors

/**
 * A file with changes that the user has not saved yet.
 * @property content The file with the changes, as Base64.
 * @property original The file without them, null for a new one.
 * @property address Where it was opened, null for a new one.
 * @property consolePath Its place on the console, when it comes from there.
 * @property backup The folder of the backup that gets the file.
 */
@Serializable
internal data class Draft(val content: String, val original: String? = null, val name: String = "", val address: String? = null, val consolePath: String? = null, val backup: String? = null) {
    companion object {
        fun encode(data: ByteArray): String = Base64.getEncoder().encodeToString(data)

        fun decode(text: String): ByteArray? = try {
            Base64.getDecoder().decode(text)
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}

/** Keeps the changes of an editor in the folder of the app, because Android can end an app in the background at any time. Editors call [write] when the user leaves the page or stops typing. */
internal class DraftStore(tool: String) {
    private val file = AtomicFile(File(AppHost.context.filesDir, "drafts/$tool.json"))
    private var last: Draft? = null

    fun read(): Draft? = try {
        Json.decodeFromString<Draft>(file.readFully().toString(Charsets.UTF_8)).also { last = it }
    } catch (_: FileNotFoundException) {
        null
    } catch (error: IOException) {
        AppLog.error(TAG, "The draft could not be read", error)
        null
    } catch (error: SerializationException) {
        AppLog.error(TAG, "The draft is damaged", error)
        null
    }

    /** Replaces the draft. Null removes it. */
    fun write(draft: Draft?) {
        if (draft == last) return
        last = draft
        writer.execute {
            if (draft == null) {
                file.delete()
                return@execute
            }
            try {
                file.baseFile.parentFile?.mkdirs()
                val stream = file.startWrite()
                try {
                    stream.write(Json.encodeToString(draft).toByteArray())
                    file.finishWrite(stream)
                } catch (error: IOException) {
                    file.failWrite(stream)
                    throw error
                }
            } catch (error: IOException) {
                AppLog.error(TAG, "The draft could not be saved", error)
            }
        }
    }

    companion object {
        /** Time after the last change until the draft is written, in milliseconds. */
        const val WAIT = 1500L
        private const val TAG = "Drafts"
        private val writer = Executors.newSingleThreadExecutor()
    }
}
