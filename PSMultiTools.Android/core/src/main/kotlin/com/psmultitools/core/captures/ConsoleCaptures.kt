package com.psmultitools.core.captures

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.FtpFailure
import com.psmultitools.core.packages.Ps5ParamInfo
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.abs

/** A screenshot or video on a PS4 or PS5. [titleId] is "" when the path names no game. [taken] is in the time zone of the console. */
data class Capture(val path: String, val size: Long, val titleId: String, val taken: LocalDateTime, val isVideo: Boolean) {
    val name: String get() = path.substringAfterLast('/')

    /** True for the HDR screenshots of the PS5. They are JPEG XR files, which most programs cannot open. */
    val isHdr: Boolean get() = FileNames.extension(name) == ".jxr"
}

/** What a copy has done. [files] has the new files and the ones that were in the folder already. */
data class CaptureCopy(val files: List<StorageFile>, val copied: Int, val existing: Int, val failures: List<FtpFailure>)

/**
 * The screenshots and videos that a PS4 or PS5 keeps in /user/av_contents: photo/NPXS40087/PPSA01234/0ff/20260131_201500_00526534.jxr.
 * The folder "thumbnails" next to them has a small picture of each.
 */
object ConsoleCaptures {
    private const val ROOT = "/user/av_contents"
    private const val MAX_PREVIEW = 8 shl 20
    private const val MAX_PICTURE = 256 shl 20
    private val pictures = setOf(".jpg", ".jpeg", ".png", ".jxr", ".avif")
    private val videos = setOf(".mp4", ".webm", ".m4v", ".mov")
    private val titleId = Regex("(?!NPXS)[A-Z]{4}\\d{5}")
    private val nameTime = DateTimeFormatter.ofPattern("yyyyMMdd_HHmmss")

    /** All screenshots and videos, the newest first. */
    fun list(ftp: ConsoleFtp, operation: Operation): List<Capture> {
        operation.begin(t("Looking for screenshots and videos"))
        return listOf(Triple("photo", false, pictures), Triple("video", true, videos)).flatMap { (folder, isVideo, extensions) ->
            val root = "$ROOT/$folder"
            if (!ftp.exists(root, operation)) return@flatMap emptyList()
            ftp.listTree(root, operation).filter { !it.isFolder && FileNames.extension(it.name) in extensions }.map { Capture(it.path, it.size, titleIdOf(it.path), timeOf(it), isVideo) }
        }.sortedWith(compareByDescending<Capture> { it.taken }.thenByDescending { it.name })
    }

    /** The names of games from the data that the console keeps for its home screen. IDs without a name are left out. */
    fun names(ftp: ConsoleFtp, titleIds: Collection<String>, operation: Operation): Map<String, String> {
        val names = HashMap<String, String>()
        for (id in titleIds.toSet()) {
            if (id.isEmpty()) continue
            val folder = "/user/appmeta/$id"
            try {
                val name = ftp.read("$folder/param.json", operation)?.let { Ps5ParamInfo.parse(it.decodeToString()).title }
                    ?: ftp.read("$folder/param.sfo", operation)?.let { SfoFile.tryParse(it)?.text("TITLE") }
                if (!name.isNullOrBlank()) names[id] = name.lines().joinToString(" ").trim()
            } catch (error: UserException) {
                // The page shows the ID instead of the name.
                operation.log(error.message.orEmpty())
            }
        }
        return names
    }

    /** A small picture of a capture as the console has it, or null when there is none. */
    fun preview(ftp: ConsoleFtp, capture: Capture, operation: Operation): ByteArray? {
        ftp.read(previewPathOf(capture), operation, MAX_PREVIEW)?.takeIf { it.isNotEmpty() }?.let { return it }
        // A normal picture is small enough to stand in for its preview.
        return if (capture.isVideo || capture.isHdr || capture.size > MAX_PREVIEW) null else ftp.read(capture.path, operation, MAX_PREVIEW)
    }

    /**
     * Copies captures to this device, with one folder for each game. Files that exist already stay as they are, so a second copy only brings the new ones.
     * Only an incomplete copy is replaced. All files are tried, the result names those that failed.
     * @param folderOf Name of the folder for a capture.
     * @param toJpg Turns an HDR screenshot into a JPG file. Null keeps the files of the console.
     */
    fun copy(ftp: ConsoleFtp, captures: List<Capture>, target: StorageFolder, operation: Operation, folderOf: (Capture) -> String, toJpg: ((ByteArray) -> ByteArray)?): CaptureCopy {
        val total = maxOf(1, captures.sumOf { it.size }).toDouble()
        val folders = HashMap<String, StorageFolder>()
        val files = mutableListOf<StorageFile>()
        val failures = mutableListOf<FtpFailure>()
        var done = 0L
        var existing = 0
        captures.forEachIndexed { i, capture ->
            operation.throwIfCancelled()
            val part = operation.part(done / total, (done + capture.size) / total)
            part.report(0, 1, t("{0} ({1} of {2})", capture.name, i + 1, captures.size))
            done += capture.size
            val converts = toJpg != null && capture.isHdr
            val name = FileNames.clean(if (converts) FileNames.stem(capture.name) + ".jpg" else capture.name)
            val folder = FileNames.clean(folderOf(capture)).let { folders.getOrPut(it) { target.folder(it) } }
            val present = folder.find(name) as? StorageFile
            val time = capture.taken.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            // The console was still recording the video during the first copy. A file that the user has changed has another time.
            val isIncomplete = present != null && !converts && present.size < capture.size && abs(present.modified - time) < 3000
            if (present != null && !isIncomplete) {
                files += present
                existing++
                return@forEachIndexed
            }
            try {
                val file = if (converts) convert(ftp, capture, folder, name, part, toJpg) else ftp.downloadFile(capture.path, folder, name, part)
                file.setModified(time)
                files += file
            } catch (error: UserException) {
                if (!ftp.isAlive(operation)) throw error
                failures += FtpFailure(capture.path, error.message.orEmpty())
                operation.log(Texts.titled(capture.path, error.message.orEmpty()))
            }
        }
        operation.report(1, 1)
        return CaptureCopy(files, files.size - existing, existing, failures)
    }

    private fun convert(ftp: ConsoleFtp, capture: Capture, folder: StorageFolder, name: String, operation: Operation, toJpg: (ByteArray) -> ByteArray): StorageFile {
        val picture = ftp.read(capture.path, operation, MAX_PICTURE) ?: throw UserException(t("{0} does not exist on the console.", capture.path))
        operation.report(8, 10)
        return folder.write(name, toJpg(picture))
    }

    /** The console names a preview after its capture: "X.jpg" has "X.jpg.jpeg", all others have "X.jxr.jxr" or "X.webm.jxr". */
    internal fun previewPathOf(capture: Capture): String {
        val isPlain = !capture.isVideo && FileNames.extension(capture.name) in setOf(".jpg", ".jpeg", ".png")
        return "$ROOT/thumbnails/" + capture.path.removePrefix("$ROOT/") + if (isPlain) ".jpeg" else ".jxr"
    }

    /** The folder that is named like a game. IDs with NPXS belong to the system: the app that has taken the picture, or the menu that it shows. */
    internal fun titleIdOf(path: String): String = path.split('/').lastOrNull { titleId.matches(it) }.orEmpty()

    /** The name starts with date and time: "20260131_201500_00526534". Otherwise the time of the file counts. */
    private fun timeOf(entry: FtpEntry): LocalDateTime = try {
        LocalDateTime.parse(entry.name.take(15), nameTime)
    } catch (_: DateTimeException) {
        LocalDateTime.ofInstant(Instant.ofEpochMilli(entry.modified), ZoneId.systemDefault())
    }
}
