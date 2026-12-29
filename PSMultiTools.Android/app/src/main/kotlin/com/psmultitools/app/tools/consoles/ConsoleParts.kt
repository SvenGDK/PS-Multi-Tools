package com.psmultitools.app.tools.consoles

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.settings.ConsoleAddress
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.ui.ActionBar
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.isLowWindow
import com.psmultitools.core.ps5.ConsoleBackup
import com.psmultitools.core.ps5.ConsoleBackups
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Widest content of a page with one column, with its margins. The pages of the kit use the same. */
internal val ONE_COLUMN = 720.dp

/** The original files that a tool has saved before its changes, newest first. */
internal class BackupList(private val toolId: String) {
    var items by mutableStateOf(emptyList<ConsoleBackup>())
        private set

    /** Reads the list again: at every visit of the page, because the user can delete backups in a file manager, and after every change. */
    suspend fun refresh() {
        items = withContext(Dispatchers.IO) {
            try {
                AppHost.backups.list(toolId)
            } catch (error: Exception) {
                // The page works without the list. The output folder can be on a drive that is gone.
                AppLog.warn(toolId, "The app could not list the backups", error)
                emptyList()
            }
        }
    }

    /** Lets the user choose a backup. With a single one there is nothing to choose. */
    suspend fun choose(): ConsoleBackup? =
        if (items.size < 2) items.firstOrNull() else AppHost.dialogs.choose(t("Restore a backup"), items.map { DialogChoice(it, it.title, it.host) })
}

/** Offers the backups of a tool. Before the first change there is nothing to show. */
@Composable
internal fun BackupCard(backups: BackupList, enabled: Boolean, modifier: Modifier = Modifier, onRestore: () -> Unit) {
    val newest = backups.items.firstOrNull() ?: return
    ExpandCard(t("Backups"), modifier, newest.title) {
        Hint(ConsoleBackups.helpFor(backups.items))
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(newest.title, style = MaterialTheme.typography.bodyLarge, color = palette.fg)
            Hint(newest.host)
        }
        SecondaryButton(t("Restore a backup"), AppIcons.RotateCcw, enabled = enabled, onClick = onRestore)
    }
}

/** Shows why a job cannot start. The log of the job before it has nothing to do with that. */
internal fun Tool.refuse(reason: String) {
    log.clear()
    result = ToolResult(reason, ResultState.Bad)
}

/** Removes the message of a finished job when the user goes on with something else. */
internal fun Tool.forgetResult() {
    if (isBusy) return
    log.clear()
    result = null
}

/**
 * The complete address of a console, or null.
 * @param isHidden True when the field stands in a closed card, so its error has to appear elsewhere, too.
 */
internal fun Tool.addressOf(console: ConsoleState, isHidden: Boolean): ConsoleAddress? {
    val address = console.require()
    if (address == null && isHidden) refuse(listOfNotNull(console.hostError, console.portError).joinToString(" "))
    return address
}

/** Margin at both sides of a list that fills the page alone. On wide screens it stays as narrow as the other pages with one column. */
@Composable
internal fun listMargin(): Dp = Edge + ((LocalPageWidth.current - ONE_COLUMN) / 2).coerceAtLeast(0.dp)

/** Buttons that stay at the bottom of a page, for example to save changes. [text] stands above them when its longest word does not fit beside them. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun BottomBar(text: String, buttons: @Composable RowScope.() -> Unit) {
    // When a phone lies on its side, the keyboard leaves no room for the bar and the field together.
    if (isLowWindow() && WindowInsets.isImeVisible) return
    ActionBar {
        FlowRow(Modifier.weight(1f), Arrangement.spacedBy(8.dp, Alignment.End), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = palette.fg)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically, content = buttons)
        }
    }
}


/** The numbered steps of a task that the user does on the console and on this device. */
@Composable
internal fun Steps(steps: List<String>, modifier: Modifier = Modifier) = Column(modifier, Arrangement.spacedBy(8.dp)) {
    steps.forEachIndexed { index, step ->
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                (index + 1).toString(),
                Modifier.background(palette.accentSoft, CircleShape).size(22.dp).padding(top = 2.dp),
                style = MaterialTheme.typography.labelMedium,
                color = palette.accentText,
                textAlign = TextAlign.Center,
            )
            Text(step, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = palette.fg)
        }
    }
}
