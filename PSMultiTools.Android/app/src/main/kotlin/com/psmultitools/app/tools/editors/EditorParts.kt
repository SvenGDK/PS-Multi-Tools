package com.psmultitools.app.tools.editors

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.ui.*
import com.psmultitools.core.text.t

/** For IDs, which only have capital letters. */
internal val idKeyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false)

/** For values that no dictionary knows. */
internal val codeKeyboard = KeyboardOptions(autoCorrectEnabled = false)

/**
 * The page of an editor: undo and redo in the title bar, a menu for the rest, and the button to save at the lower edge.
 * @param canSave False while nothing has changed.
 */
@Composable
internal fun EditorPage(
    tool: Tool,
    hasFile: Boolean,
    canUndo: Boolean,
    canRedo: Boolean,
    canSave: Boolean,
    onUndo: () -> Unit,
    onRedo: () -> Unit,
    onSave: () -> Unit,
    menu: @Composable ColumnScope.(close: () -> Unit) -> Unit,
    extra: @Composable RowScope.() -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) = PageFrame(
    tool.info.name,
    actions = {
        if (hasFile) {
            IconAction(AppIcons.Undo2, t("Undo"), enabled = canUndo, onClick = onUndo)
            IconAction(AppIcons.Redo2, t("Redo"), enabled = canRedo, onClick = onRedo)
            IconMenu(content = menu)
        }
    },
) {
    Column(Modifier.weight(1f), content = content)
    // While the user types, the room above the keyboard belongs to the fields.
    if (hasFile && WindowInsets.ime.getBottom(LocalDensity.current) == 0) {
        ActionBar {
            PrimaryButton(t("Save"), AppIcons.Save, Modifier.weight(1f), canSave && !tool.isBusy, onSave)
            extra()
        }
    }
}

/** Name and place of the open file. */
@Composable
internal fun FileHeader(name: String, place: String, isChanged: Boolean) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        IconPlate(AppIcons.FileText, palette.accentText, palette.accentSoft, 42.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(name, style = MaterialTheme.typography.titleMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Hint(place, maxLines = 2)
            if (isChanged) Text(t("Unsaved changes"), style = MaterialTheme.typography.bodySmall, color = palette.warn)
        }
    }
}

/** A value that the file does not have. A tap adds it. */
@Composable
internal fun MissingRow(label: String, text: String, modifier: Modifier = Modifier, enabled: Boolean = true, action: String = t("Add"), onAdd: () -> Unit) {
    Row(
        modifier.fillMaxWidth().clickable(enabled, action, Role.Button, onClick = onAdd).heightIn(min = 48.dp).padding(vertical = 6.dp),
        Arrangement.spacedBy(12.dp),
        Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Text(label, style = MaterialTheme.typography.bodyLarge, color = if (enabled) palette.fgDim else palette.fgDisabled)
            Text(text, style = MaterialTheme.typography.bodySmall, color = if (enabled) palette.fgMuted else palette.fgDisabled)
        }
        Icon(AppIcons.Plus, null, Modifier.size(20.dp), if (enabled) palette.accentText else palette.fgDisabled)
    }
}
