package com.psmultitools.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Surface
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.core.text.t

/** A menu behind an icon, usually for less frequent actions. */
@Composable
fun IconMenu(icon: ImageVector = AppIcons.EllipsisVertical, label: String = t("More options"), content: @Composable ColumnScope.(close: () -> Unit) -> Unit) {
    var isOpen by remember { mutableStateOf(false) }
    Box {
        IconAction(icon, label) { isOpen = true }
        DropdownMenu(isOpen, { isOpen = false }, containerColor = palette.bgPopup) { content { isOpen = false } }
    }
}

@Composable
fun MenuItem(text: String, icon: ImageVector, enabled: Boolean = true, onClick: () -> Unit) = DropdownMenuItem(
    { Text(text, style = MaterialTheme.typography.bodyLarge, color = if (enabled) palette.fg else palette.fgDisabled) },
    onClick,
    Modifier.heightIn(min = 48.dp),
    leadingIcon = { Icon(icon, null, Modifier.size(20.dp), if (enabled) palette.fgDim else palette.fgDisabled) },
    enabled = enabled,
)

/** One of several choices in a menu. The chosen one has a check mark. */
@Composable
fun MenuChoice(text: String, isChosen: Boolean, onClick: () -> Unit) = DropdownMenuItem(
    { Text(text, style = MaterialTheme.typography.bodyLarge, color = if (isChosen) palette.accentText else palette.fg) },
    onClick,
    Modifier.heightIn(min = 48.dp).semantics { selected = isChosen },
    leadingIcon = { if (isChosen) Icon(AppIcons.Check, null, Modifier.size(20.dp), palette.accentText) else Spacer(Modifier.size(20.dp)) },
)

/** A sheet at the lower edge for the details of one thing on the page. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BottomSheet(onClose: () -> Unit, title: String = "", content: @Composable ColumnScope.() -> Unit) {
    val state = rememberBottomSheetState(SheetValue.Hidden, setOf(SheetValue.Hidden, SheetValue.Expanded))
    // The bars at the sides only cover a sheet that is as wide as the window.
    val bars = WindowInsets.navigationBars.union(WindowInsets.displayCutout).asPaddingValues()
    val free = ((LocalWindowInfo.current.containerDpSize.width - BottomSheetDefaults.SheetMaxWidth) / 2).coerceAtLeast(0.dp)
    val direction = LocalLayoutDirection.current
    val start = (bars.calculateStartPadding(direction) - free).coerceAtLeast(0.dp)
    val end = (bars.calculateEndPadding(direction) - free).coerceAtLeast(0.dp)
    ModalBottomSheet(onClose, sheetState = state, containerColor = palette.bgPopup, contentColor = palette.fg) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = Edge + start, end = Edge + end, bottom = 16.dp + bars.calculateBottomPadding()), Arrangement.spacedBy(Gap)) {
            if (title.isNotEmpty()) Text(title, style = MaterialTheme.typography.titleLarge)
            content()
        }
    }
}

/** The main action of a page with a long list. It stays at the lower edge. */
@Composable
fun ActionBar(content: @Composable RowScope.() -> Unit) = Surface(color = palette.bgCard) {
    Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = Edge, vertical = 10.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically, content)
}
