package com.psmultitools.app.ui

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenu
import androidx.compose.material3.ExposedDropdownMenuAnchorType
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedSecureTextField
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
private fun fieldColors() = OutlinedTextFieldDefaults.colors(
    focusedContainerColor = palette.bgSunken,
    unfocusedContainerColor = palette.bgSunken,
    disabledContainerColor = palette.bgSunken,
    errorContainerColor = palette.bgSunken,
    focusedBorderColor = palette.accent,
    unfocusedBorderColor = palette.lineStrong,
    disabledBorderColor = palette.line,
    focusedLabelColor = palette.accentText,
    unfocusedLabelColor = palette.fgDim,
    unfocusedPlaceholderColor = palette.fgMuted,
    focusedPlaceholderColor = palette.fgMuted,
    unfocusedLeadingIconColor = palette.fgMuted,
    focusedLeadingIconColor = palette.accentText,
    unfocusedTrailingIconColor = palette.fgDim,
    focusedTrailingIconColor = palette.accentText,
)

/** An input line. Below it stands the error, else the warning, else the help. */
@Composable
fun TextInput(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    placeholder: String = "",
    help: String = "",
    error: String? = null,
    enabled: Boolean = true,
    isCode: Boolean = false,
    lines: Int = 1,
    keyboard: KeyboardOptions = KeyboardOptions.Default,
    warning: String? = null,
    trailing: (@Composable () -> Unit)? = null,
) {
    OutlinedTextField(
        value,
        { onValueChange(Texts.withoutMarks(it)) },
        modifier.fillMaxWidth(),
        enabled,
        textStyle = if (isCode) codeStyle() else fieldStyle(),
        label = { FieldLabel(label) },
        placeholder = if (placeholder.isEmpty()) null else ({ Text(placeholder) }),
        trailingIcon = trailing,
        supportingText = below(error, warning, help),
        isError = !error.isNullOrEmpty(),
        keyboardOptions = keyboard,
        singleLine = lines == 1,
        minLines = if (lines == 1) 1 else minOf(lines, 3),
        maxLines = lines,
        shape = MaterialTheme.shapes.medium,
        colors = fieldColors(),
    )
}

/** An input line for code whose cursor the page knows, so buttons can write something into it. */
@Composable
fun TextInput(
    value: TextFieldValue,
    onValueChange: (TextFieldValue) -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    help: String = "",
    error: String? = null,
    enabled: Boolean = true,
    keyboard: KeyboardOptions = KeyboardOptions(autoCorrectEnabled = false),
) {
    OutlinedTextField(
        value,
        onValueChange,
        modifier.fillMaxWidth(),
        enabled,
        textStyle = codeStyle(),
        label = { FieldLabel(label) },
        supportingText = below(error, null, help),
        isError = !error.isNullOrEmpty(),
        keyboardOptions = keyboard,
        singleLine = true,
        shape = MaterialTheme.shapes.medium,
        colors = fieldColors(),
    )
}

/** A long label uses a second line instead of losing its end. */
@Composable
internal fun FieldLabel(text: String) = Text(text, maxLines = 2, overflow = TextOverflow.Ellipsis)

/** The first letter decides about the direction, because titles are often in another language than the app. The text starts on the side of its label. */
@Composable
private fun fieldStyle(): TextStyle = MaterialTheme.typography.bodyLarge.copy(
    textDirection = TextDirection.Content,
    textAlign = if (LocalLayoutDirection.current == LayoutDirection.Rtl) TextAlign.Right else TextAlign.Left,
)

/** Paths, addresses and IDs run from left to right in every language. */
@Composable
private fun codeStyle(): TextStyle = fieldStyle().copy(fontFamily = FontFamily.Monospace, textDirection = TextDirection.Ltr)

private fun below(error: String?, warning: String?, help: String): (@Composable () -> Unit)? = when {
    !error.isNullOrEmpty() -> ({ ErrorText(error) })
    !warning.isNullOrEmpty() -> ({ Text(warning, style = MaterialTheme.typography.bodySmall, color = palette.warn) })
    help.isNotEmpty() -> ({ Hint(help) })
    else -> null
}

/** The input line of a search or filter. */
@Composable
fun SearchInput(value: String, onValueChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier, takesFocus: Boolean = false) {
    val focus = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    if (takesFocus) LaunchedEffect(Unit) { focus.requestFocus() }
    OutlinedTextField(
        value,
        { onValueChange(Texts.withoutMarks(it)) },
        modifier.fillMaxWidth().focusRequester(focus),
        textStyle = fieldStyle(),
        placeholder = { Text(placeholder, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        leadingIcon = { Icon(AppIcons.Search, null, Modifier.size(20.dp)) },
        trailingIcon = if (value.isEmpty()) null else ({ IconAction(AppIcons.X, t("Clear")) { onValueChange("") } }),
        keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
        // The results change with each letter, so the key only has to make room for them.
        keyboardActions = KeyboardActions(onSearch = { focusManager.clearFocus() }),
        singleLine = true,
        shape = MaterialTheme.shapes.medium,
        colors = fieldColors(),
    )
}

/** An input line that hides its text. */
@Composable
fun PasswordInput(value: String, onValueChange: (String) -> Unit, label: String, modifier: Modifier = Modifier, enabled: Boolean = true, help: String = "", error: String? = null) {
    val state = rememberTextFieldState(value)
    val change by rememberUpdatedState(onValueChange)
    var reported by remember { mutableStateOf(value) }
    LaunchedEffect(state) {
        snapshotFlow { state.text.toString() }.drop(1).collect {
            reported = it
            change(it)
        }
    }
    // Another value than the reported one comes from elsewhere, for example from a reset of the settings.
    SideEffect {
        if (value != reported) {
            reported = value
            state.setTextAndPlaceCursorAtEnd(value)
        }
    }
    OutlinedSecureTextField(
        state,
        modifier.fillMaxWidth(),
        enabled,
        label = { FieldLabel(label) },
        supportingText = below(error, null, help),
        isError = !error.isNullOrEmpty(),
        shape = MaterialTheme.shapes.medium,
        colors = fieldColors(),
    )
}

/** An input line for whole numbers. Null stands for an empty line. */
@Composable
fun NumberInput(value: Int?, onValueChange: (Int?) -> Unit, label: String, modifier: Modifier = Modifier, help: String = "", error: String? = null, enabled: Boolean = true) =
    TextInput(
        value?.toString().orEmpty(),
        { text -> if (text.isEmpty()) onValueChange(null) else text.filter(Char::isDigit).take(9).toIntOrNull()?.let(onValueChange) },
        label,
        modifier,
        help = help,
        error = error,
        enabled = enabled,
        keyboard = KeyboardOptions(keyboardType = KeyboardType.Number),
    )

/** A list that opens below the line. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun <T> ChoiceInput(selected: T, choices: List<T>, onSelect: (T) -> Unit, label: String, modifier: Modifier = Modifier, help: String = "", enabled: Boolean = true, detail: (T) -> String = { "" }, text: (T) -> String) {
    var isOpen by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(isOpen && enabled, { isOpen = it && enabled }, modifier) {
        OutlinedTextField(
            text(selected),
            {},
            Modifier.fillMaxWidth().menuAnchor(ExposedDropdownMenuAnchorType.PrimaryNotEditable, enabled),
            enabled,
            readOnly = true,
            label = { FieldLabel(label) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(isOpen) },
            supportingText = if (help.isEmpty()) null else ({ Hint(help) }),
            maxLines = 3,
            shape = MaterialTheme.shapes.medium,
            colors = fieldColors(),
        )
        ExposedDropdownMenu(isOpen && enabled, { isOpen = false }, containerColor = palette.bgPopup) {
            choices.forEach { choice ->
                DropdownMenuItem(
                    text = {
                        Column {
                            Text(text(choice), color = if (choice == selected) palette.accentText else palette.fg)
                            detail(choice).let { if (it.isNotEmpty()) Hint(it) }
                        }
                    },
                    onClick = {
                        isOpen = false
                        onSelect(choice)
                    },
                )
            }
        }
    }
}

/** Two to five short choices side by side. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun <T> ChipChoice(selected: T, choices: List<T>, onSelect: (T) -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, icon: ((T) -> ImageVector)? = null, text: (T) -> String) {
    FlowRow(modifier, Arrangement.spacedBy(8.dp)) { choices.forEach { choice -> Chip(text(choice), choice == selected, enabled, icon?.invoke(choice)) { onSelect(choice) } } }
}

@Composable
fun Chip(text: String, isSelected: Boolean, enabled: Boolean = true, icon: ImageVector? = null, onClick: () -> Unit) {
    FilterChip(
        isSelected,
        onClick,
        { Text(text) },
        enabled = enabled,
        leadingIcon = if (icon == null) null else ({ Icon(icon, null, Modifier.size(17.dp)) }),
        shape = MaterialTheme.shapes.small,
        colors = FilterChipDefaults.filterChipColors(
            containerColor = palette.bgControl,
            labelColor = palette.fgDim,
            iconColor = palette.fgDim,
            selectedContainerColor = palette.accentSoft,
            selectedLabelColor = palette.accentText,
            selectedLeadingIconColor = palette.accentText,
        ),
        border = FilterChipDefaults.filterChipBorder(enabled, isSelected, borderColor = palette.line, selectedBorderColor = palette.accentSelection, selectedBorderWidth = 1.dp),
    )
}

/** A switch with its name and an explanation. The whole row reacts. */
@Composable
fun SwitchRow(isOn: Boolean, onChange: (Boolean) -> Unit, label: String, modifier: Modifier = Modifier, help: String = "", enabled: Boolean = true) {
    Row(
        modifier.fillMaxWidth().toggleable(isOn, enabled, Role.Switch, onValueChange = onChange).heightIn(min = 48.dp).padding(vertical = 4.dp),
        Arrangement.spacedBy(14.dp),
        Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(label, style = MaterialTheme.typography.bodyLarge, color = if (enabled) palette.fg else palette.fgDisabled)
            if (help.isNotEmpty()) Hint(help)
        }
        Switch(
            isOn,
            null,
            enabled = enabled,
            colors = SwitchDefaults.colors(checkedTrackColor = palette.accent, checkedThumbColor = palette.fgOnAccent, uncheckedTrackColor = palette.bgControl, uncheckedThumbColor = palette.fgMuted, uncheckedBorderColor = palette.lineStrong),
        )
    }
}

/** A chosen file with the error of the last check. */
class FileState {
    var file by mutableStateOf<StorageFile?>(null)
        private set
    var error by mutableStateOf<String?>(null)

    fun set(value: StorageFile?) {
        file = value
        error = null
    }

    /** The file, or null with an error at the field when none is chosen. */
    fun require(): StorageFile? {
        if (file == null) error = t("Choose a file.")
        return file
    }
}

/** A chosen folder. With a key the app remembers it for the next start. */
class FolderState(private val key: String? = null) {
    var folder by mutableStateOf<StorageFolder?>(null)
        private set
    var error by mutableStateOf<String?>(null)

    /** For [Documents.folder], also after a restart of the app. */
    val address: String get() = folder?.let { Documents.addressOf(it) }?.toString().orEmpty()

    init {
        val saved = key?.let { AppHost.settings.value(it) }
        if (saved != null) {
            // The folder can be gone, for example with its USB drive. Then the field stays empty.
            folder = runCatching { Documents.folder(AppHost.context, saved.toUri()) }.getOrNull()
        }
    }

    fun set(value: StorageFolder?) {
        folder = value
        error = null
    }

    internal fun set(uri: Uri) {
        try {
            Documents.keepAccess(AppHost.context, uri)
            set(Documents.folder(AppHost.context, uri))
            if (key != null) AppHost.settings.setValue(key, uri.toString())
        } catch (failure: Exception) {
            error = describe(failure)
        }
    }

    fun clear() {
        set(null as StorageFolder?)
        if (key != null) AppHost.settings.setValue(key, null)
    }

    fun require(): StorageFolder? {
        if (folder == null) error = t("Choose a folder.")
        return folder
    }
}

/** Several chosen files in their order. */
class FilesState {
    val files = mutableStateListOf<StorageFile>()
    var error by mutableStateOf<String?>(null)

    fun set(value: List<StorageFile>) {
        files.clear()
        files += value
        error = null
    }

    fun add(value: List<StorageFile>) {
        files += value.filter { new -> files.none { it.location == new.location && it.size == new.size } }
        error = null
    }

    fun require(): List<StorageFile>? {
        if (files.isEmpty()) error = t("Add at least one file.")
        return files.toList().ifEmpty { null }
    }
}

/** Reads name and size of the files that the system picker has returned. The app that offers them can take its time, for example with files on the internet. */
internal fun readFiles(uris: List<Uri>, onError: (String) -> Unit, onFiles: (List<StorageFile>) -> Unit) {
    if (uris.isEmpty()) return
    AppHost.scope.launch {
        val problems = ArrayList<String>()
        val files = withContext(Dispatchers.IO) {
            uris.mapNotNull { uri ->
                try {
                    Documents.file(AppHost.context, uri)
                } catch (error: Exception) {
                    problems += describe(error)
                    null
                }
            }
        }
        if (files.isNotEmpty()) onFiles(files)
        if (problems.isNotEmpty()) onError(problems.distinct().joinToString("\n"))
    }
}

/** A line that shows the chosen file or folder and opens the system picker. */
@Composable
private fun PickerRow(label: String, icon: ImageVector, name: String?, detail: String, empty: String, error: String?, help: String, enabled: Boolean, onClear: (() -> Unit)?, onClick: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, style = MaterialTheme.typography.labelLarge, color = palette.fgDim)
        PickedRow(icon, name, detail, empty, error != null, enabled, onClear, onClick)
        if (error == null) {
            if (help.isNotEmpty()) Hint(help)
        } else {
            ErrorText(error)
        }
    }
}

/**
 * The line that shows a chosen file or folder and opens the picker of the system.
 * @param empty What the line says before the choice.
 * @param onClear Takes the choice back. Null for a line without this button.
 */
@Composable
fun PickedRow(icon: ImageVector, name: String?, detail: String, empty: String, isWrong: Boolean, enabled: Boolean, onClear: (() -> Unit)?, onClick: () -> Unit) {
    Surface(shape = MaterialTheme.shapes.medium, color = palette.bgSunken, border = BorderStroke(1.dp, if (isWrong) palette.bad else palette.lineStrong)) {
        Row(Modifier.clickable(enabled, onClickLabel = empty, onClick = onClick).heightIn(min = 60.dp).padding(start = 14.dp, end = 6.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Icon(icon, null, Modifier.size(22.dp), if (name == null) palette.fgMuted else palette.accentText)
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                Text(name ?: empty, style = MaterialTheme.typography.bodyLarge, color = if (name == null) palette.fgMuted else palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (name != null && detail.isNotEmpty() && detail != name) Hint(detail, maxLines = 2)
            }
            if (name != null && onClear != null) IconAction(AppIcons.X, t("Remove"), enabled = enabled, onClick = onClear)
        }
    }
}

@Composable
fun FileInput(state: FileState, label: String, help: String = "", enabled: Boolean = true, canClear: Boolean = false, types: Array<String> = arrayOf("*/*"), onChange: (StorageFile?) -> Unit = {}) {
    val picker = rememberLauncherForActivityResult(ChooseFile) { uri ->
        readFiles(listOfNotNull(uri), { state.error = it }) {
            state.set(it.single())
            onChange(it.single())
        }
    }
    val file = state.file
    PickerRow(
        label,
        AppIcons.File,
        file?.name,
        if (file == null) "" else Texts.listOf(listOf(ByteSize.format(file.size), file.location.substringBeforeLast('/', "").ifEmpty { null })),
        t("Choose file"),
        state.error,
        help,
        enabled,
        if (canClear) ({ state.set(null); onChange(null) }) else null,
    ) { picker.open(types) }
}

@Composable
fun FolderInput(state: FolderState, label: String, help: String = "", enabled: Boolean = true, canClear: Boolean = false, onChange: (StorageFolder?) -> Unit = {}) {
    val picker = rememberLauncherForActivityResult(ChooseFolder) { uri ->
        if (uri != null) {
            state.set(uri)
            state.folder?.let(onChange)
        }
    }
    PickerRow(label, AppIcons.Folder, state.folder?.name, state.folder?.location.orEmpty(), t("Choose folder"), state.error, help, enabled, if (canClear) ({ state.clear(); onChange(null) }) else null) { picker.open(null) }
}

/** A list of files with buttons to add and remove. */
@Composable
fun FilesInput(state: FilesState, label: String, help: String = "", enabled: Boolean = true, onChange: () -> Unit = {}) {
    val picker = rememberLauncherForActivityResult(ChooseFiles) { uris ->
        readFiles(uris, { state.error = it }) {
            state.add(it)
            onChange()
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(label, style = MaterialTheme.typography.labelLarge, color = palette.fgDim)
        if (help.isNotEmpty()) Hint(help)
        if (state.files.isNotEmpty()) {
            Surface(shape = MaterialTheme.shapes.medium, color = palette.bgSunken, border = BorderStroke(1.dp, palette.lineStrong)) {
                Column {
                    state.files.forEach { file ->
                        Row(Modifier.fillMaxWidth().padding(start = 14.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f).padding(vertical = 8.dp)) {
                                Text(file.name, style = MaterialTheme.typography.bodyMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Hint(ByteSize.format(file.size))
                            }
                            IconAction(AppIcons.X, t("Remove"), enabled = enabled) {
                                state.files.remove(file)
                                onChange()
                            }
                        }
                    }
                }
            }
        }
        SecondaryButton(t("Add files"), AppIcons.Plus, enabled = enabled) { picker.open(arrayOf("*/*")) }
        ErrorText(state.error)
    }
}

/** Shows where results are saved and lets the user choose another folder for all tools. */
@Composable
fun OutputRow(enabled: Boolean = true) {
    val picker = rememberLauncherForActivityResult(ChooseFolder) { uri ->
        if (uri != null) {
            Documents.keepAccess(AppHost.context, uri)
            AppHost.settings.update { it.copy(outputFolder = uri.toString()) }
        }
    }
    val folder = AppHost.settings.current.outputFolder
    val label = remember(folder) { AppHost.output.label }
    PickerRow(t("Save to"), AppIcons.FolderOutput, label, "", t("Choose folder"), null, "", enabled, if (folder == null) null else ({ AppHost.settings.update { it.copy(outputFolder = null) } })) { picker.open(null) }
}

/** The entry of a shared or opened file as a file, null for folders. */
fun List<StorageEntry>.onlyFiles(): List<StorageFile> = filterIsInstance<StorageFile>()

/** The input line of a dialog. It starts with a selected text, so the user can type at once. */
@Composable
internal fun PromptInput(
    value: TextFieldValue,
    onValueChange: (TextFieldValue) -> Unit,
    label: String,
    error: String?,
    modifier: Modifier,
    keyboard: KeyboardOptions,
    actions: KeyboardActions,
) = OutlinedTextField(
    value,
    onValueChange,
    modifier.fillMaxWidth(),
    label = { FieldLabel(label) },
    supportingText = if (error == null) null else ({ ErrorText(error) }),
    isError = error != null,
    keyboardOptions = keyboard,
    keyboardActions = actions,
    singleLine = true,
    shape = MaterialTheme.shapes.medium,
    colors = fieldColors(),
)
