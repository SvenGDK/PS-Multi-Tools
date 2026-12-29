package com.psmultitools.app.tools.discs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.storage.DataFile
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.PickedRow
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.ps3.DiscKeys
import com.psmultitools.core.ps3.Ps3GameSummary
import com.psmultitools.core.ps3.Ps3Iso
import com.psmultitools.core.ps3.Ps3IsoDecryption
import com.psmultitools.core.ps3.Ps3IsoJobs
import com.psmultitools.core.ps3.Ps3IsoTask
import com.psmultitools.core.ps3.Ps3IsoTools
import com.psmultitools.core.ps3.SplitFiles
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Creates, extracts, patches, splits, joins and decrypts PS3 disc images. The chosen file or folder decides which of these jobs the page offers. */
internal class Ps3IsoTool(info: ToolInfo) : DiscTool(info) {
    override val folderName = "Disc images"

    private val source = SourceState()
    private val gameFolder = FolderState()
    private var details by mutableStateOf<Details?>(null)
    private var task by mutableStateOf(Ps3IsoTask.Extract)
    private val name = NameState()
    private val key = DiscKeyState()

    /** Number of discs in the key table at the last search. */
    private var searchedDiscs: Int? = null
    private var splitsImage by mutableStateOf(false)
    private var splitsFiles by mutableStateOf(false)
    private var version by mutableStateOf(Ps3IsoTools.patchVersions.first())

    /**
     * What the app knows about the chosen file or folder.
     * @property game Null for parts of a game file and of other images. The app can only join them.
     * @property parts Number of parts, 1 for a complete file.
     * @property isAlone True for a part without the others.
     * @property expectedSize Size that the image should have, 0 when unknown.
     */
    private class Details(val game: Ps3GameSummary?, val parts: Int, val isAlone: Boolean, val size: Long, val expectedSize: Long) {
        val isEncrypted: Boolean get() = game?.isEncrypted == true
        val isIncomplete: Boolean get() = isAlone || size < expectedSize
    }

    private val isPart: Boolean get() = source.file?.let { SplitFiles.isPart(it.name) } == true

    /** The jobs that make sense with the chosen file or folder. */
    private val tasks: List<Ps3IsoTask>
        get() {
            if (gameFolder.folder != null) return listOf(Ps3IsoTask.Create)
            val details = details ?: return emptyList()
            val game = details.game ?: return listOf(Ps3IsoTask.Join)
            return listOfNotNull(
                Ps3IsoTask.Join.takeIf { isPart },
                Ps3IsoTask.Extract,
                Ps3IsoTask.Patch,
                Ps3IsoTask.Split.takeIf { !isPart && details.size > SplitFiles.ISO_PART_SIZE },
                Ps3IsoTask.Decrypt.takeIf { game.isEncrypted != false },
            )
        }

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        val folder = files.firstOrNull() as? StorageFolder
        if (folder != null) choose(folder) else files.onlyFiles().let { if (it.isNotEmpty()) choose(it) }
    }

    /** @param wanted The job that the user has already decided on. */
    private fun choose(files: List<StorageFile>, wanted: Ps3IsoTask? = null) {
        val sorted = files.sortedBy { it.name.lowercase() }
        val main = sorted.firstOrNull { FileNames.extension(it.name) == ".iso" }
            ?: sorted.firstOrNull { SplitFiles.isPart(it.name) && !SplitFiles.isLaterPart(it.name) }
            ?: sorted.firstOrNull { SplitFiles.isPart(it.name) }
            ?: sorted[0]
        clear()
        source.set(main, files)
        readImage(wanted)
    }

    private fun choose(folder: StorageFolder) {
        clear()
        gameFolder.set(folder)
        read({ Ps3IsoJobs.readGame(folder, operation = it) }) { result ->
            result.onSuccess {
                details = Details(it, 1, false, it.size, 0)
                aim(Ps3IsoTask.Create)
            }.onFailure {
                gameFolder.set(null)
                gameFolder.error = describe(it)
            }
        }
    }

    /** Forgets the chosen file or folder. A key belongs to one disc, so it goes, too. */
    private fun clear() {
        stopReading()
        clearJob()
        source.set(null)
        gameFolder.set(null)
        details = null
        key.set("")
    }

    /** @param wanted The job to select, null for the one that fits best. */
    private fun readImage(wanted: Ps3IsoTask? = null) {
        val file = source.file ?: return clear()
        val near = source.near
        details = null
        read({ detailsOf(file, near, it) }) { result ->
            result.onSuccess {
                details = it
                val usual = if (it.isEncrypted && !isPart) Ps3IsoTask.Decrypt else Ps3IsoJobs.taskFor(file, task)
                aim((wanted ?: usual).takeIf { chosen -> chosen in tasks } ?: tasks.first())
                if (it.game != null && it.game.isEncrypted != false) findKey()
            }.onFailure {
                if (it is MissingFilesException) source.missing = it else source.error = describe(it)
                source.calls++
            }
        }
    }

    private fun detailsOf(file: StorageFile, near: Neighbours, operation: Operation): Details {
        if (!SplitFiles.isPart(file.name)) return detailsOf(Ps3IsoJobs.readGame(file, near, operation), file, near)
        val parts = SplitFiles.partsOf(file, near)
        return try {
            detailsOf(Ps3IsoJobs.readGame(file, near, operation), file, near)
        } catch (_: UserException) {
            // Large files of a game and images for other consoles have the same kind of parts.
            Details(null, parts.size, parts.size == 1, parts.sumOf { it.size }, 0)
        }
    }

    private fun detailsOf(game: Ps3GameSummary, file: StorageFile, near: Neighbours): Details =
        Ps3Iso.open(file, near).use { Details(game, it.parts.size, it.parts.size == 1 && SplitFiles.isPart(file.name), it.data.size, it.expectedSize) }

    private fun aim(task: Ps3IsoTask) {
        this.task = task
        val file = source.file?.name.orEmpty()
        name.set(
            when (task) {
                Ps3IsoTask.Create -> details?.game?.let(Ps3IsoJobs::imageName).orEmpty()
                Ps3IsoTask.Join -> SplitFiles.joinedName(file)
                Ps3IsoTask.Decrypt -> Ps3IsoDecryption.suggestName(file)
                else -> ""
            },
        )
    }

    /** Looks for the key next to the image, in the folder with key files and in the key table. */
    private fun findKey() {
        val file = source.file ?: return
        val near = source.near
        val folder = key.folder.folder
        searchedDiscs = AppHost.dataFiles.countOf(DataFile.Redump)
        read({ Ps3IsoJobs.findKey(file, near, folder, AppHost.dataFiles.find(DataFile.Redump)) }) { result ->
            result.onSuccess { (found, note) ->
                key.set(found?.key.orEmpty(), note)
                if (found != null) checkKey()
            }.onFailure { key.note = describe(it) }
        }
    }

    private fun enterKey(text: String, note: String = "") {
        key.set(text, note)
        if (DiscKeys.parse(text) != null) checkKey() else stopReading()
    }

    private fun chooseKeyFile() {
        launch { AppHost.pickers.file()?.let(::readKey) }
    }

    private fun readKey(file: StorageFile) = read({ DiscKeys.readFile(file) }) { result ->
        result.onSuccess { enterKey(it, t("Found in {0}.", file.location)) }.onFailure { key.error = describe(it) }
    }

    /** A wrong key gives a useless image, so the page tries the key at once. */
    private fun checkKey() {
        val file = source.file ?: return
        val near = source.near
        val text = key.text
        read({ Ps3IsoDecryption.isRightKey(file, near, text) }) { result ->
            result.onSuccess {
                key.isRight = it
                if (it == false) key.error = t("The key does not belong to this image. The game files are still not readable after decrypting them.")
            }.onFailure { key.error = describe(it) }
        }
    }

    private fun startTask() = start {
        val folder = gameFolder.folder
        if (folder != null) {
            create(folder)
            return@start
        }
        val file = source.require() ?: return@start
        val near = source.near
        when (task) {
            Ps3IsoTask.Extract -> extract(file, near)
            Ps3IsoTask.Patch -> {
                val version = version
                run(t("Patching {0}", file.name)) { Ps3IsoJobs.patch(file, near, version, it) } ?: return@start
                // The card shows the new firmware.
                read({ detailsOf(file, near, it) }) { result -> result.onSuccess { details = it } }
            }
            Ps3IsoTask.Split -> if (canReplaceParts(file.name)) write(t("Splitting {0}", file.name)) { operation, target -> Ps3IsoJobs.split(file, target, operation) }
            Ps3IsoTask.Join -> {
                val wanted = name.require(FileNames.extension(SplitFiles.joinedName(file.name))) ?: return@start
                val target = chooseName(wanted) ?: return@start
                write(t("Creating {0}", target)) { operation, output -> Ps3IsoJobs.join(file, near, output, target, operation) }
            }
            Ps3IsoTask.Decrypt -> decrypt(file, near)
            Ps3IsoTask.Create -> Unit
        }
    }

    private suspend fun create(folder: StorageFolder) {
        val wanted = name.require(".iso") ?: return
        val splits = splitsImage
        if (splits && !canReplaceParts(wanted)) return
        val target = chooseName(wanted) ?: return
        write(t("Creating {0}", target)) { operation, output -> Ps3IsoJobs.create(folder, output, target, splits, operation) }
    }

    /** Asks when the parts of an image exist already. True when the job can start. */
    private suspend fun canReplaceParts(image: String): Boolean {
        val question = look { findTarget()?.let { Ps3IsoJobs.questionBeforeSplitting(it, image) } }.getOrElse {
            showError(it)
            return false
        }
        return question == null || AppHost.dialogs.confirm(t("Replace parts"), question, t("Replace"))
    }

    private suspend fun extract(file: StorageFile, near: Neighbours) {
        val folderName = Ps3IsoJobs.folderName(file.name)
        val splits = splitsFiles
        val question = look { (findTarget()?.find(folderName) as? StorageFolder)?.let(Ps3IsoJobs::questionBeforeExtracting) }.getOrElse { return showError(it) }
        if (question != null && !AppHost.dialogs.confirm(t("Folder is not empty"), question, t("Extract"))) return
        write(t("Extracting {0}", file.name), { if (it.isWarning) listOf(ResultAction(t("Decrypt the image"), { AppIcons.LockOpen }) { change(Ps3IsoTask.Decrypt) }) else emptyList() }) { operation, output ->
            Ps3IsoJobs.extract(file, near, output.folder(folderName), splits, operation)
        }
    }

    private suspend fun decrypt(file: StorageFile, near: Neighbours) {
        val text = try {
            DiscKeys.fromInput(key.text)
        } catch (error: UserException) {
            key.error = error.message
            key.calls++
            return
        }
        val wanted = name.require(".iso") ?: return
        val target = chooseName(wanted) ?: return
        write(t("Decrypting {0}", file.name), ::nextSteps) { operation, output -> Ps3IsoJobs.decrypt(file, near, text, output, target, operation) }
    }

    /** What to do with the decrypted image. */
    private fun nextSteps(outcome: JobOutcome): List<ResultAction> {
        val image = outcome.files.onlyFiles()
        return listOf(
            ResultAction(t("Extract it"), { AppIcons.FolderOutput }) { choose(image, Ps3IsoTask.Extract) },
            ResultAction(t("Patch it"), { AppIcons.Wrench }) { choose(image, Ps3IsoTask.Patch) },
        )
    }

    /** The user has chosen another job. The result of the last one does not belong to it. */
    private fun change(task: Ps3IsoTask) {
        if (task !in tasks) return
        clearJob()
        aim(task)
    }

    @Composable
    override fun Page() = ToolPage(this) {
        Source()
        if (details != null) {
            TaskCard()
            val hasName = task == Ps3IsoTask.Create || task == Ps3IsoTask.Join || task == Ps3IsoTask.Decrypt
            // The card above says why the app cannot patch an encrypted image, and has the button for the next step.
            val isBlocked = task == Ps3IsoTask.Patch && details?.isEncrypted == true
            if (!isBlocked) SaveCard(task.action, iconOf(task), !isLocked && !isReading, ::startTask, hasOutput = task != Ps3IsoTask.Patch) { if (hasName) NameInput(name, !isLocked) }
        }
    }

    private fun iconOf(task: Ps3IsoTask) = when (task) {
        Ps3IsoTask.Create -> AppIcons.Disc3
        Ps3IsoTask.Extract -> AppIcons.FolderOutput
        Ps3IsoTask.Patch -> AppIcons.Wrench
        Ps3IsoTask.Split -> AppIcons.Split
        Ps3IsoTask.Join -> AppIcons.Merge
        Ps3IsoTask.Decrypt -> AppIcons.LockOpen
    }

    @Composable
    private fun Source() = AppCard {
        val folder = gameFolder.folder
        val file = source.file
        val game = details?.game
        val entry = folder ?: file
        when {
            game != null && entry != null -> {
                val location = if (details!!.parts > 1) Texts.listOf(listOf(entry.location, t(details!!.parts, "{0} part", "{0} parts", details!!.parts))) else entry.location
                GameRow(game, if (folder != null) AppIcons.Folder else AppIcons.Disc3, location, !isLocked, ::clear)
            }
            folder != null -> PickedRow(AppIcons.Folder, folder.name, folder.location, t("Choose folder"), false, !isLocked, ::clear) {}
            else -> {
                SourceInput(source, t("ISO file"), t("A complete image, or the first part of a split one (.iso.0 or .66600)."), !isLocked, { choose(it) }) { if (source.file == null) clear() else readImage() }
                if (file == null || source.error != null) {
                    FolderChoice(gameFolder, t("Game folder"), t("The folder that contains PS3_GAME. The firmware in PS3_UPDATE is left out. Backups do not need it."), !isLocked) { if (it != null) choose(it) }
                }
                details?.let { FactRow(AppIcons.CircleCheck, Texts.listOf(listOf(t(it.parts, "{0} part", "{0} parts", it.parts), ByteSize.format(it.size))), color = palette.ok) }
            }
        }
        if (isReading) ReadingRow(if (details == null) t("Reading the disc") else t("Searching"))
        if (details?.isIncomplete == true && file != null) Incomplete(file, details!!)
    }

    /** The image is shorter than its file system says, or the app has only found one of its parts. For a split file both mean that parts are missing. */
    @Composable
    private fun Incomplete(file: StorageFile, details: Details) {
        val text = if (details.size < details.expectedSize) {
            t("{0} is incomplete: {1} of {2}.", SplitFiles.joinedName(file.name), ByteSize.format(details.size), ByteSize.format(details.expectedSize))
        } else {
            t("{0} has no second part. All parts have to be in the same folder.", file.name)
        }
        if (!isPart) {
            Notice(text, AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
            return
        }
        val whole = SplitFiles.joinedName(file.name)
        val next = whole + if (file.name.drop(whole.length).startsWith(".666")) ".666" + details.parts.toString().padStart(2, '0') else ".${details.parts}"
        MissingFiles(MissingFilesException(listOf(next), text), file, source.folder == null, !isLocked, { source.use(it); readImage(task) }) { source.add(it); readImage(task) }
    }

    @Composable
    private fun TaskCard() = Section(t("What to do")) {
        if (tasks.size > 1) ChipChoice(task, tasks, ::change, enabled = !isLocked) { it.label }
        Hint(task.help)
        when (task) {
            Ps3IsoTask.Create -> SwitchRow(splitsImage, { splitsImage = it }, t("Split into parts of 4 GB for FAT32 drives"), enabled = !isLocked)
            Ps3IsoTask.Extract -> SwitchRow(
                splitsFiles, { splitsFiles = it }, t("Split files over 4 GB for FAT32 drives"),
                help = t("Large files become parts with the extensions .66600, .66601 and so on. Backup managers on the console read them."), enabled = !isLocked,
            )
            Ps3IsoTask.Patch -> if (details?.isEncrypted == true) {
                Notice(t("The image is encrypted. Decrypt it first, then change the firmware version."), AppIcons.Lock, palette.warn, palette.warnSoft) {
                    SecondaryButton(t("Decrypt the image"), AppIcons.LockOpen, enabled = !isLocked) { change(Ps3IsoTask.Decrypt) }
                }
            } else {
                ChoiceInput(
                    version, Ps3IsoTools.patchVersions, { version = it }, t("Lowest firmware"),
                    help = t("Higher requirements in PARAM.SFO and in the programs of the game are lowered to this version."), enabled = !isLocked,
                ) { it }
                Notice(t("The ISO file itself is changed. Copy it first if you may need the original."), AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
            }
            Ps3IsoTask.Decrypt -> {
                KeyInput(key, !isLocked, ::enterKey, ::chooseKeyFile, ::findKey)
                // The user may have added the table in the meantime, here or in the settings.
                val discs = AppHost.dataFiles.countOf(DataFile.Redump)
                LaunchedEffect(discs) { if (discs != searchedDiscs && key.text.isBlank()) findKey() }
            }
            Ps3IsoTask.Split, Ps3IsoTask.Join -> Unit
        }
    }
}
