package com.psmultitools.core.files

import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** What happens with an entry of a rename list. */
enum class RenameState {
    /** Gets a new name. */
    Ready,

    /** Already has the name. */
    Unchanged,

    /** The new name is taken. */
    Conflict,

    /** Cannot be renamed, the note says why. */
    Skipped,

    /** The user does not want to rename it. */
    Excluded,

    /** Was renamed in this run. */
    Done,

    /** The system refused the new name. */
    Failed,
}

/** A choice above the list. */
enum class RenameFilter(private val text: String, private val states: Set<RenameState>) {
    All(mark("All"), RenameState.entries.toSet()),
    Changing(mark("To rename"), setOf(RenameState.Ready, RenameState.Done)),
    Conflicts(mark("Conflicts"), setOf(RenameState.Conflict, RenameState.Failed)),
    Others(mark("No change"), setOf(RenameState.Unchanged, RenameState.Skipped, RenameState.Excluded)),
    ;

    val label: String get() = t(text)

    fun shows(row: RenameRow): Boolean = row.state in states
}

/** A line of the rename list, as it is at one moment. */
data class RenameRow(
    /** Number of the entry. It stays the same as long as the list exists. */
    val index: Int,
    /** Present name. */
    val name: String,
    /** What the line shows in the first place: the new name, or the present one when nothing changes. */
    val headline: String,
    /** The present name when another one is shown in the first place, else "". */
    val oldName: String,
    /** Its place below the chosen folder. */
    val path: String,
    /** "PS3", "PS Vita" and so on, "" when it is not known. */
    val console: String,
    val kind: FileKind,
    val isFolder: Boolean,
    val state: RenameState,
    /** What the user should know, translated: the reason of a conflict, how many files move along, and so on. */
    val note: String,
    /** False when the user has taken the entry out of the run. */
    val isIncluded: Boolean,
) {
    /** Entries without a new name have nothing to choose. */
    val canChoose: Boolean get() = state == RenameState.Ready || state == RenameState.Excluded || state == RenameState.Conflict
}

/** An entry with its new name. The names of files belong to the folder [place]. */
internal class RenameItem(private val index: Int, private val backup: FoundBackup) {
    val place: KnownFolder? = backup.place
    val info: BackupInfo? = backup.info
    val size: Long = backup.size

    /** Why the entry cannot be renamed at all, or null. */
    val problem: String? = backup.problem ?: if (place == null) t("To rename {0}, choose the folder that contains it.", backup.name) else null

    /** Present name with extension. */
    var name = backup.name
        private set

    /** The part of the name that changes. */
    var stem = backup.stem
        private set

    /** Names of the other files that belong to the entry and get the same name. The tracks of a disc are in [sheet]. */
    var parts = if (backup.sheet == null) backup.files.map { it.name }.filter { it != backup.name } else emptyList()
        private set

    /** Other files with the same name, for example covers. They are only renamed when the user wants it. */
    var companions = backup.companions
        private set

    var sheet = backup.sheet
        private set

    var isIncluded = true

    /** New name with extension, "" when there is none. */
    var newName = ""

    var state = RenameState.Skipped

    /** Reason for a conflict, a skipped entry or an error. */
    var note = ""

    /** The end of the name that always stays, for example ".iso" or "_0.pkg". */
    val ending: String get() = name.substring(stem.length)

    val newStem: String get() = newName.dropLast(ending.length)

    val path: String get() = place?.pathOf(name) ?: name

    /** Takes over the new names after a run. */
    fun use(moves: List<Move>) {
        val names = moves.associate { it.from to it.to }
        fun now(name: String) = names[name] ?: name
        val nextStem = newStem
        parts = parts.map { now(it) }
        companions = companions.map { now(it) }
        sheet = sheet?.let { old -> Sheet(old.files.map { if (it.isInFolder) SheetEntry(now(it.name), it.track, true) else it }, old.trackCount) }
        name = newName
        stem = nextStem
    }

    fun toRow(): RenameRow {
        val isChanging = state == RenameState.Ready || state == RenameState.Conflict || state == RenameState.Excluded || state == RenameState.Failed
        val more = parts.size + sheet?.files.orEmpty().count { it.isInFolder }
        val shown = when (state) {
            RenameState.Ready -> if (more > 0) t(more, "with {0} more file", "with {0} more files", more) else ""
            RenameState.Unchanged -> t("Already has this name.")
            RenameState.Excluded -> t("Not chosen.")
            RenameState.Done -> t("Renamed.")
            else -> note
        }
        val console = info?.let { NamePattern.nameOf(it.console) }.orEmpty()
        return RenameRow(index, name, if (isChanging) newName else name, if (isChanging) name else "", path, console, backup.kind, backup.isFolder, state, shown, isIncluded)
    }
}
