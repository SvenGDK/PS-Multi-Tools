package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.Web
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.sentence
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.util.Locale

/** A user of the console, or all of them when [id] is null. */
data class NotificationUser(val id: Long?) {
    /** The console names its user folders with the hexadecimal number. */
    val label: String get() = if (id == null) t("All users") else t("User {0} ({1})", "%08x".format(Locale.ROOT, id), id)
}

/** A change that is written with the next upload. */
class PendingChange internal constructor(val text: String, val detail: String, internal val entry: Long?, internal val apply: (SqlDatabase) -> Unit) {
    val isRemoval: Boolean get() = entry != null
}

/** What the page of the notifications shows. */
data class NotificationState(
    /** True when the list of a console was read. */
    val isLoaded: Boolean = false,
    val users: List<NotificationUser> = emptyList(),
    /** Whom new shortcuts are for. */
    val user: NotificationUser? = null,
    /** The notifications that are on the console, newest first. */
    val entries: List<NotificationEntry> = emptyList(),
    /** Changes that are not written yet. */
    val changes: List<PendingChange> = emptyList(),
    /** The pages that the notification with the web browser offers. */
    val pages: List<NotificationBookmark> = emptyList(),
) {
    val countText: String get() = t(entries.size, "{0} notification", "{0} notifications", entries.size)
}

/**
 * Adds shortcuts to the notification list of a PS5 and removes notifications.
 * @param host Start page for exploits that the web browser offers first, null when there is none.
 */
class NotificationEditor(private val backups: ConsoleBackups, host: NotificationBookmark? = null) {
    private val current = MutableStateFlow(
        NotificationState(pages = listOfNotNull(host, NotificationBookmark("Al-Azif", "https://ithaqua.exploit.menu/"), NotificationBookmark("@SvenGDK", "https://twitter.com/SvenGDK"))),
    )

    val state: StateFlow<NotificationState> = current.asStateFlow()

    /** Reads the list of the console. */
    fun load(address: FtpAddress, operation: Operation) = ConsoleFtp.connect(address, operation).use { ftp ->
        val (known, entries) = ConsoleDatabase.readFrom(ftp, NotificationDatabase.REMOTE_PATH, backups.cache, operation) { NotificationDatabase.users(it) to NotificationDatabase.list(it) }
            ?: throw UserException(t("The console has no {0}.", NotificationDatabase.REMOTE_PATH))
        var users = known
        if (users.isEmpty()) {
            ConsoleDatabase.readFrom(ftp, NotificationDatabase.OLD_REMOTE_PATH, backups.cache, operation) { NotificationDatabase.users(it) }?.let {
                operation.log(t("The new list has no users yet. They are read from notification.db."))
                users = it
            }
        }
        if (users.isEmpty()) throw UserException(t("No user has notifications yet. Take a screenshot on the console, which creates one, and load again."))
        val all = listOf(NotificationUser(null)) + users.map { NotificationUser(it) }
        current.update { it.copy(isLoaded = true, users = all, user = all[0], entries = entries) }
    }

    fun choose(user: NotificationUser) = current.update { it.copy(user = user) }

    /** Adds one of [NotificationDatabase.readyLinks]. */
    fun add(link: NotificationBookmark) = add(link.name, link.url)

    /** Adds an own shortcut. Returns what is wrong with it, or null when it was added. */
    fun addLink(name: String, address: String): String? {
        val title = name.trim()
        val target = address.trim()
        val problem = when {
            title.isEmpty() || target.isEmpty() -> t("Enter a name and an address.")
            ':' !in target || ' ' in target -> t("The address needs a scheme such as pssettings: or https:, and no spaces.")
            target.endsWith('=') -> t("This address needs a value at its end, for example a title ID.")
            else -> null
        }
        if (problem == null) add(title, target)
        return problem
    }

    /** Adds a notification that opens the web browser with the pages of the list. */
    fun addBrowser() {
        val now = current.value
        val user = now.user ?: return
        if (now.pages.isEmpty()) return
        val targets = targets(user)
        add(PendingChange(t("Web browser"), Texts.sentences(Texts.sentence(Texts.listOf(now.pages.map { it.name })), user.label), null) { NotificationDatabase.addBrowser(it, targets, now.pages) })
    }

    /** Adds a page for the web browser. Returns what is wrong with it, or null when it was added. */
    fun addPage(name: String, address: String): String? {
        if (name.isBlank() || !Web.isAddress(address)) return t("Enter a name and an address that starts with http:// or https://.")
        current.update { it.copy(pages = it.pages + NotificationBookmark(name.trim(), address.trim())) }
        return null
    }

    fun removePage(page: NotificationBookmark) = current.update { it.copy(pages = it.pages - page) }

    /** Marks a notification of the console for removal. */
    fun remove(entry: NotificationEntry) {
        if (current.value.changes.any { it.entry == entry.id }) return
        add(PendingChange(entry.text, Texts.sentences(t("Will be removed."), NotificationUser(entry.user).label), entry.id) { NotificationDatabase.remove(it, entry.id) })
    }

    /** Leaves out a change that is not written yet. */
    fun takeBack(change: PendingChange) = current.update { it.copy(changes = it.changes - change) }

    /** Question for the user before [save]. */
    fun saveQuestion(host: String): String = current.value.changes.size.let {
        t(
            it, "{0} change will be written to the PS5 at {1}. Notifications that arrive at that moment can be lost.",
            "{0} changes will be written to the PS5 at {1}. Notifications that arrive at that moment can be lost.", it, host,
        )
    }

    /** Loads the file again, changes it and writes it back at once, so the console has as little time as possible to write to it. */
    fun save(address: FtpAddress, operation: Operation): BackedUpChange {
        val changes = current.value.changes
        if (changes.isEmpty()) throw UserException(t("Nothing was changed."))
        return ConsoleFtp.connect(address, operation).use { ftp ->
            val backup = backups.create(address.host, NotificationDatabase.TOOL_ID, t(changes.size, "{0} notification changed", "{0} notifications changed", changes.size))
            ConsoleDatabase.download(ftp, NotificationDatabase.REMOTE_PATH, backup, operation).use { database ->
                val known = database.read { NotificationDatabase.list(it) }.mapTo(HashSet()) { it.id }
                database.change { file ->
                    for (change in changes) {
                        if (change.entry != null && change.entry !in known) {
                            operation.log(t("{0}: the notification is already gone.", change.text))
                            continue
                        }
                        change.apply(file)
                        operation.log(if (change.isRemoval) t("Removed: {0}", change.text) else t("Added: {0}", change.text))
                    }
                }
                database.upload(ftp, operation)
                val entries = database.read { NotificationDatabase.list(it) }
                current.update { it.copy(entries = entries, changes = it.changes - changes.toSet()) }
            }
            BackedUpChange(Texts.sentences(t("The notifications were written."), lookText), backup)
        }
    }

    /** Question for the user before [restore]. */
    fun restoreQuestion(backup: ConsoleBackup, host: String): String =
        t("The notifications from the backup \"{0}\" will be written to the PS5 at {1}. Newer ones will be lost.", backup.title, host)

    /** Writes the list of a backup to the console and returns a message for the user. */
    fun restore(backup: ConsoleBackup, address: FtpAddress, operation: Operation): String {
        ConsoleFtp.connect(address, operation).use { backup.restore(it, operation) }
        return Texts.sentences(t("The old notifications are back."), lookText)
    }

    /** The known addresses with this text. */
    fun addresses(filter: String = ""): List<String> = NotificationDatabase.actions.filter { it.contains(filter.trim(), ignoreCase = true) }

    /** The console reads the list again when it is opened. This was tried with firmware 10.01. */
    private val lookText: String get() = t("Open the notifications on the PS5. If they have not changed, restart the console.")

    private fun add(name: String, address: String) {
        val user = current.value.user ?: return
        val targets = targets(user)
        add(PendingChange(name, Texts.sentences(Texts.sentence(address), user.label), null) { NotificationDatabase.addLink(it, targets, name, address) })
    }

    private fun add(change: PendingChange) = current.update { it.copy(changes = it.changes + change) }

    private fun targets(user: NotificationUser): List<Long> = if (user.id != null) listOf(user.id) else current.value.users.mapNotNull { it.id }
}
