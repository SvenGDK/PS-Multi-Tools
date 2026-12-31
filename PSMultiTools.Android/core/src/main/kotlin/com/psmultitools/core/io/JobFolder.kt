package com.psmultitools.core.io

/** A folder that remembers what a job creates in it, so a job that fails or that the user cancels leaves nothing behind. */
class JobFolder private constructor(val folder: StorageFolder, private val record: Record, private val isNew: Boolean) : StorageFolder by folder {
    private class Record {
        /** The new files and folders. The content of a new folder is not part of the list. */
        val made = mutableListOf<StorageEntry>()

        /** New folders that other jobs can use, too. */
        val shared = mutableListOf<StorageFolder>()
        var files = 0
    }

    constructor(folder: StorageFolder) : this(folder, Record(), false)

    /** Number of files that are complete. */
    val fileCount: Int get() = record.files

    /** The folder for the results of several tools. Another job may write into it at the same time, so each file in it counts on its own. */
    fun shared(name: String): JobFolder {
        val isMissing = !exists(name)
        val child = folder.folder(name)
        if (isMissing) record.shared += child
        return JobFolder(child, record, false)
    }

    override fun folder(name: String): JobFolder {
        val isMissing = !isNew && !exists(name)
        val child = folder.folder(name)
        if (isMissing) record.made += child
        return JobFolder(child, record, isNew || isMissing)
    }

    override fun create(name: String): PendingFile {
        // A new folder goes as a whole. A file that replaces another one stays, because nothing brings the older one back.
        val isKept = isNew || exists(name)
        val file = folder.create(name)
        return object : PendingFile by file {
            override fun commit(): StorageFile = file.commit().also {
                record.files++
                if (!isKept) record.made += it
            }
        }
    }

    /** [find] reads the complete folder when nothing has exactly this name. That would take very long for archives with many files. */
    private fun exists(name: String): Boolean = if (folder is DiskFolder) folder.file.resolve(name).exists() else folder.find(name) != null

    /** Deletes the new files and folders. A folder for several tools stays when something else is in it. */
    fun undo() {
        record.made.asReversed().forEach { quietly { it.delete() } }
        // The system only deletes empty folders this way.
        record.shared.forEach { quietly { if (it is DiskFolder) it.file.delete() else if (it.list().isEmpty()) it.delete() } }
    }

    /** Runs a job that writes into this folder. When it fails, it leaves nothing behind. */
    inline fun <T> orNothing(block: (JobFolder) -> T): T = try {
        block(this)
    } catch (error: Throwable) {
        undo()
        throw error
    }
}
