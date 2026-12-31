package com.psmultitools.app.tools.builder

import android.util.AtomicFile
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.StorageFile
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.Executors

/**
 * Keeps the shortcuts in the folder of the app, with copies of their pictures and their music. Android takes the access to a chosen file back when the app ends, and
 * the user can delete the original.
 */
internal class ShortcutStore {
    private val folder = File(AppHost.context.filesDir, "shortcuts")
    private val copies = File(folder, "files")
    private val file = AtomicFile(File(folder, "shortcuts.json"))
    private var last = ShortcutList()

    /**
     * Reads the list and deletes the copies that no shortcut needs anymore. The user can come back while the list is still being written. Reading at the same time
     * would delete it, so this waits for its turn.
     */
    fun read(): ShortcutList {
        writer.submit(Callable { load() }).get()?.let { last = it }
        return last
    }

    /** Null after an error. */
    private fun load(): ShortcutList? {
        val list = try {
            json.decodeFromString<ShortcutList>(file.readFully().decodeToString())
        } catch (_: FileNotFoundException) {
            ShortcutList()
        } catch (error: IOException) {
            AppLog.error(TAG, "The shortcuts could not be read", error)
            return null
        } catch (error: SerializationException) {
            AppLog.error(TAG, "The list of shortcuts is damaged", error)
            return null
        }
        val needed = (list.projects + listOfNotNull(list.form)).flatMap { listOfNotNull(it.icon, it.background, it.music) }.mapTo(HashSet()) { it.copy }
        copies.listFiles().orEmpty().filter { it.name !in needed }.forEach { it.delete() }
        return list
    }

    fun write(list: ShortcutList) {
        if (list == last) return
        last = list
        writer.execute {
            try {
                folder.mkdirs()
                val stream = file.startWrite()
                try {
                    stream.write(json.encodeToString(list).toByteArray())
                    file.finishWrite(stream)
                } catch (error: IOException) {
                    file.failWrite(stream)
                    throw error
                }
            } catch (error: IOException) {
                AppLog.error(TAG, "The shortcuts could not be saved", error)
            }
        }
    }

    /** Makes a copy with the content of a chosen file. Runs on a worker thread. */
    fun keep(name: String, data: ByteArray): KeptFile {
        val copy = File(copies.apply { mkdirs() }, UUID.randomUUID().toString())
        try {
            copy.writeBytes(data)
        } catch (error: IOException) {
            copy.delete()
            throw error
        }
        return KeptFile(copy.name, name)
    }

    fun find(kept: KeptFile): StorageFile = Copy(DiskFile(File(copies, kept.copy)), kept.name)

    /** Has the name of the original. Its real place says nothing to the user. */
    private class Copy(file: DiskFile, override val name: String) : StorageFile by file {
        override val location: String get() = name
    }

    private companion object {
        const val TAG = "Shortcuts"
        val writer = Executors.newSingleThreadExecutor()

        /** A list of another version of the app can have more values. */
        val json = Json {
            ignoreUnknownKeys = true
            coerceInputValues = true
        }
    }
}
