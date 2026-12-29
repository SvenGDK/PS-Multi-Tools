package com.psmultitools.app.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import com.psmultitools.app.shell.DialogRequest
import com.psmultitools.app.shell.Dialogs
import com.psmultitools.app.theme.*
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.text.t

/** Draws the open question of the app. */
@Composable
fun DialogHost(dialogs: Dialogs) {
    val request = dialogs.current ?: return
    key(request) {
        when (request) {
            is DialogRequest.Confirm -> ConfirmDialog(request)
            is DialogRequest.Prompt -> PromptDialog(request)
            is DialogRequest.Choose -> ChooseDialog(request)
        }
    }
}

@Composable
private fun ConfirmDialog(request: DialogRequest.Confirm) = AlertDialog(
    onDismissRequest = { request.close(false) },
    title = { Text(request.title, style = MaterialTheme.typography.titleLarge) },
    text = { Text(request.text, Modifier.verticalScroll(rememberScrollState()), style = MaterialTheme.typography.bodyMedium) },
    confirmButton = { if (request.isDangerous) SecondaryButton(request.action, isDangerous = true) { request.close(true) } else PrimaryButton(request.action) { request.close(true) } },
    dismissButton = request.cancel?.let { text -> { LinkButton(text, modifier = Modifier.heightIn(min = 48.dp)) { request.close(false) } } },
    containerColor = palette.bgPopup,
    titleContentColor = palette.fg,
    textContentColor = palette.fgDim,
)

@Composable
private fun PromptDialog(request: DialogRequest.Prompt) {
    var text by remember { mutableStateOf(TextFieldValue(request.value, TextRange(0, FileNames.stem(request.value).length))) }
    var error by remember { mutableStateOf<String?>(null) }
    val focus = remember { FocusRequester() }
    fun finish() {
        error = request.check(text.text)
        if (error == null) request.close(text.text)
    }
    AlertDialog(
        onDismissRequest = { request.close(null) },
        title = { Text(request.title, style = MaterialTheme.typography.titleLarge) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (request.text.isNotEmpty()) Text(request.text, style = MaterialTheme.typography.bodyMedium)
                PromptInput(text, { text = it; error = null }, request.label, error, Modifier.focusRequester(focus), KeyboardOptions(imeAction = ImeAction.Done), KeyboardActions { finish() })
            }
        },
        confirmButton = { PrimaryButton(request.action, onClick = ::finish) },
        dismissButton = { LinkButton(t("Cancel"), modifier = Modifier.heightIn(min = 48.dp)) { request.close(null) } },
        containerColor = palette.bgPopup,
        titleContentColor = palette.fg,
        textContentColor = palette.fgDim,
    )
    LaunchedEffect(Unit) { focus.requestFocus() }
}

@Composable
private fun ChooseDialog(request: DialogRequest.Choose) = AlertDialog(
    onDismissRequest = { request.close(null) },
    title = { Text(request.title, style = MaterialTheme.typography.titleLarge) },
    text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (request.text.isNotEmpty()) Text(request.text, style = MaterialTheme.typography.bodyMedium)
            LazyColumn {
                items(request.choices) { choice ->
                    Row(Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).clickable { request.close(choice) }.heightIn(min = 56.dp).padding(horizontal = 8.dp, vertical = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                        choice.icon?.let { Icon(it(), null, Modifier.size(22.dp), palette.accentText) }
                        Column(Modifier.weight(1f)) {
                            Text(choice.title, style = MaterialTheme.typography.bodyLarge, color = palette.fg)
                            if (choice.text.isNotEmpty()) Hint(choice.text)
                        }
                    }
                }
            }
        }
    },
    confirmButton = { LinkButton(t("Cancel"), modifier = Modifier.heightIn(min = 48.dp)) { request.close(null) } },
    containerColor = palette.bgPopup,
    titleContentColor = palette.fg,
    textContentColor = palette.fgDim,
)
