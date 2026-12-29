package com.psmultitools.app.tools.packages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.TextInput
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.launch

/** Most tools build packages with this passcode. */
internal val USUAL_PASSCODE = "0".repeat(32)

/**
 * The passcode of a package and what came out of it.
 * @param onChange Runs for a complete passcode and for an empty field.
 */
internal class PasscodeState(private val onChange: () -> Unit) {
    var text by mutableStateOf("")
        private set

    /** Why the app cannot read the files of the package. */
    var problem by mutableStateOf<String?>(null)

    /** The usual keys do not open the package. The field stays in its place after that. */
    var isNeeded by mutableStateOf(false)
        private set

    /** What is wrong with the input. */
    val error: String?
        get() = when (text.length) {
            0 -> null
            USUAL_PASSCODE.length -> problem
            else -> t("The passcode needs {0} characters, but this one has {1}.", USUAL_PASSCODE.length, text.length)
        }

    /** The error for a closed card with the field in it. */
    val hiddenError: String? get() = error.takeUnless { isNeeded }

    fun type(input: String) {
        text = input.filterNot(Char::isWhitespace).take(USUAL_PASSCODE.length)
        if (text.length == USUAL_PASSCODE.length || text.isEmpty()) onChange()
    }

    /** Starts again for another package. */
    fun clear() {
        text = ""
        problem = null
        isNeeded = false
    }

    /** Tells from the first error of a package whether a passcode would help. */
    fun judge() {
        isNeeded = problem in setOf(
            t("This is not a fake package. It can only be extracted with its passcode."),
            t(mark("LibProsperoPkg", "The passcode or the key is wrong.")),
            t(mark("LibProsperoPkg", "The package is encrypted. Its passcode or its image key is needed.")),
        )
    }

    /** What to show in front of the field while it is empty. */
    val notice: String?
        get() = when {
            text.isNotEmpty() -> null
            // Nobody has entered a wrong one yet.
            problem == t(mark("LibProsperoPkg", "The passcode or the key is wrong.")) -> t("This package needs its passcode.")
            else -> problem
        }
}

/** The button at the end of a field for keys, which nobody types letter by letter. It pastes into an empty field and clears a filled one. */
@Composable
internal fun PasteAction(value: String, enabled: Boolean, onChange: (String) -> Unit) {
    val clipboard = LocalClipboard.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    if (value.isEmpty()) {
        IconAction(AppIcons.ClipboardPaste, t("Paste"), enabled = enabled) {
            scope.launch {
                val clip = clipboard.getClipEntry()?.clipData
                if (clip != null && clip.itemCount > 0) onChange(clip.getItemAt(0).coerceToText(context).toString().trim().take(MOST_LETTERS))
            }
        }
    } else {
        IconAction(AppIcons.X, t("Clear"), enabled = enabled) { onChange("") }
    }
}

/** No key is longer. The clipboard could have a whole book. */
private const val MOST_LETTERS = 4096

@Composable
internal fun PasscodeInput(state: PasscodeState, help: String, enabled: Boolean) =
    TextInput(
        state.text,
        state::type,
        t("Passcode"),
        placeholder = t("32 characters"),
        help = help,
        error = state.error,
        enabled = enabled,
        isCode = true,
        trailing = { PasteAction(state.text, enabled, state::type) },
    )
