package com.psmultitools.app.storage

import android.content.res.AssetManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableStateSetOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppLog
import com.psmultitools.core.files.GameTitles
import com.psmultitools.core.files.RedumpTitles
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.write
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException

/** A list that some tools can use. It belongs to other developers. Complete releases contain it, in other builds the user adds it once. */
enum class DataFile(val fileName: String, private val content: String) {
    Redump(RedumpTitles.FILE_NAME, mark("Names of PS3 discs from the Redump database and their disc keys")),
    Ps1Titles("ps1ids.txt", mark("Titles of PS1 games")),
    Ps2Titles("ps2ids.txt", mark("Titles of PS2 games")),
    ;

    val description: String get() = t(content)
}

/** The lists that the user has added, else the ones of the release. */
class DataFiles(private val folder: StorageFolder, private val assets: AssetManager) {
    private val counts = mutableStateMapOf<DataFile, Int>()

    /** The lists with a copy that the user has added. */
    private val own = mutableStateSetOf<DataFile>()
    private val included = assets.list(FOLDER).orEmpty().toSet()

    private val firstRead = CompletableDeferred<Unit>()

    /** Number of games in a list, null when there is none. */
    fun countOf(kind: DataFile): Int? = counts[kind]

    /** True for a list that the user has added. The ones of the release cannot be removed. */
    fun isOwn(kind: DataFile): Boolean = kind in own

    fun find(kind: DataFile): StorageFile? = findOwn(kind) ?: if (kind.fileName in included) AssetFile(assets, "$FOLDER/${kind.fileName}") else null

    private fun findOwn(kind: DataFile) = folder.find(kind.fileName) as? StorageFile

    /** Reads the lists in the background. */
    suspend fun load() {
        try {
            for (kind in DataFile.entries) load(kind)
        } finally {
            firstRead.complete(Unit)
        }
    }

    /** Waits until the lists are read after the start of the app. Backups that are read before would only have the names of their files. */
    suspend fun awaitLoaded() = firstRead.await()

    private suspend fun load(kind: DataFile) {
        val (count, isOwn) = withContext(Dispatchers.IO) {
            try {
                find(kind)?.let { read(kind, it) } to (findOwn(kind) != null)
            } catch (error: Exception) {
                AppLog.error("DataFiles", "${kind.fileName} could not be read", error)
                null to false
            }
        }
        if (count == null) return
        counts[kind] = count
        if (isOwn) own += kind
    }

    /** Checks a list, keeps a copy of it and uses it from now on. Fails with a message when it is another kind of file. */
    suspend fun add(kind: DataFile, file: StorageFile) {
        counts[kind] = withContext(Dispatchers.IO) {
            read(kind, file).also { folder.write(kind.fileName, file.open().use { source -> source.readAll() }) }
        }
        own += kind
    }

    /** Deletes the copy of a list that the user has added. The one of the release takes its place. */
    suspend fun remove(kind: DataFile) {
        counts -= kind
        own -= kind
        when (kind) {
            DataFile.Redump -> RedumpTitles.current = null
            DataFile.Ps1Titles -> GameTitles.ps1 = GameTitles("")
            DataFile.Ps2Titles -> GameTitles.ps2 = GameTitles("")
        }
        withContext(Dispatchers.IO) { findOwn(kind)?.delete() }
        load(kind)
    }

    private fun read(kind: DataFile, file: StorageFile): Int = when (kind) {
        DataFile.Redump -> RedumpTitles.read(file).also { RedumpTitles.current = it }.size
        DataFile.Ps1Titles -> readTitles(file).also { GameTitles.ps1 = it }.size
        DataFile.Ps2Titles -> readTitles(file).also { GameTitles.ps2 = it }.size
    }

    private fun readTitles(file: StorageFile): GameTitles {
        val titles = GameTitles.read(file)
        if (titles.size == 0) throw UserException(t("{0} is not a list of titles. Each line needs an ID, a semicolon and the title.", file.name))
        return titles
    }

    private companion object {
        const val FOLDER = "lists"
    }
}

/** A file in the package of the app. */
private class AssetFile(private val assets: AssetManager, override val location: String) : StorageFile {
    private val data by lazy { assets.open(location).use { it.readBytes() } }

    override val name: String = location.substringAfterLast('/')
    override val modified: Long = 0
    override val size: Long get() = data.size.toLong()

    override fun open(): RandomSource = MemorySource(data)

    override fun edit(): RandomTarget = refuse()

    override fun replace(data: ByteArray) = refuse()

    override fun rename(name: String): StorageEntry = refuse()

    override fun delete() = refuse()

    private fun refuse(): Nothing = throw IOException("The files of the app cannot be changed.")
}
