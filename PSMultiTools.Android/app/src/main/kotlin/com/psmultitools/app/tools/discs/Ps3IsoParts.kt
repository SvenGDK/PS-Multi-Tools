package com.psmultitools.app.tools.discs

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.storage.DataFile
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.DataFileRow
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.rememberPicture
import com.psmultitools.core.ps3.DiscKeys
import com.psmultitools.core.ps3.Ps3GameSummary
import com.psmultitools.core.text.t

/**
 * A chosen game with its picture.
 * @param place Name and folder of the chosen file.
 */
@Composable
internal fun GameRow(game: Ps3GameSummary, fallback: ImageVector, place: String, enabled: Boolean, onClear: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        // The pictures of PS3 games have 320 x 176 dots.
        Box(Modifier.size(96.dp, 53.dp).clip(MaterialTheme.shapes.small).background(palette.bgSunken), Alignment.Center) {
            val picture = rememberPicture(game.cover, 320)
            if (picture == null) Icon(fallback, null, Modifier.size(26.dp), palette.fgDim) else Image(picture, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
        }
        Text(game.title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, color = palette.fg, maxLines = 3, overflow = TextOverflow.Ellipsis)
        IconAction(AppIcons.X, t("Remove"), enabled = enabled, onClick = onClear)
    }
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(game.description, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
        Hint(place, maxLines = 2)
    }
}

/** The key of a disc. It belongs to one image. */
internal class DiscKeyState {
    var text by mutableStateOf("")
        private set

    /** Where the key comes from, or what to do without one. */
    var note by mutableStateOf("")
    var error by mutableStateOf<String?>(null)

    /** True when the key opens the image. Null when the app does not know it. */
    var isRight by mutableStateOf<Boolean?>(null)

    /** Not 0 when the page has to scroll to the field, because the user has to do something there. */
    var calls by mutableIntStateOf(0)

    val isMissing: Boolean get() = DiscKeys.parse(text) == null

    /** Folder with many key files, which have the names of the images. The app remembers it. */
    val folder = FolderState("ps3.key-folder")

    fun set(text: String, note: String = "") {
        this.text = text
        this.note = note
        error = null
        isRight = null
    }
}

/** The field for the key of a disc, with the other ways to get one. */
@Composable
internal fun KeyInput(state: DiscKeyState, enabled: Boolean, onText: (String) -> Unit, onChooseFile: () -> Unit, onFolder: () -> Unit) {
    Called(state.calls, { state.calls = 0 }) {
        TextInput(
            state.text,
            onText,
            t("Key"),
            help = state.note,
            error = state.error,
            enabled = enabled,
            isCode = true,
            lines = 2,
            keyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false),
            trailing = if (state.isRight == true) ({ Icon(AppIcons.CircleCheck, t("Matches"), Modifier.size(22.dp), palette.ok) }) else null,
        )
    }
    SecondaryButton(t("Choose file"), AppIcons.KeyRound, enabled = enabled, onClick = onChooseFile)
    FolderInput(state.folder, t("Keys (.dkey files)"), enabled = enabled, canClear = true) { onFolder() }
    if (state.isMissing) DataFileRow(DataFile.Redump)
}
