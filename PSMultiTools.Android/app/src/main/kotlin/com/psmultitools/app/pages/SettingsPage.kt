package com.psmultitools.app.pages

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.settings.ConsoleAddress
import com.psmultitools.app.settings.Languages
import com.psmultitools.app.shell.Page
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.ui.CardRow
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.DataFilesCard
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.HostInput
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PasswordInput
import com.psmultitools.app.ui.PortInput
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.flush
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.net.Web
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

@Composable
fun SettingsPage() {
    PageFrame(t("Settings")) {
        ScrollContent {
            Hint(t("Changes are saved immediately."))
            Appearance()
            Section(t("Console addresses"), help = t("Used by all tools that connect to a console. The IP address is shown in the network settings of the console.")) {
                ConsoleInfo.connected.forEachIndexed { index, console ->
                    if (index > 0) HorizontalDivider(Modifier.padding(vertical = 4.dp), color = palette.line)
                    ConsoleAddressFields(console)
                }
            }
            Section(t("Files")) { OutputRow() }
            DataFilesCard()
            Downloads()
            StorageSpace()
            Section(t("About")) { CardRow(t("About PS Multi Tools"), t("Version, updates, help and licenses"), AppIcons.Info, inset = 0.dp) { AppHost.navigator.open(Page.About) } }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Appearance() {
    val settings = AppHost.settings.current
    Section(t("Appearance and system")) {
        FlowRow(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Arrangement.spacedBy(10.dp), maxItemsInEachRow = 5) {
            ThemeChoice.entries.forEach { choice -> ThemeTile(choice, settings.theme == choice, Modifier.weight(1f)) { AppHost.settings.update { it.copy(theme = choice) } } }
        }
        Hint(settings.theme.description)
        ChoiceInput(
            Language.find(settings.language),
            listOf<Language?>(null) + Language.all,
            { language ->
                Languages.choose(AppHost.context, AppHost.settings, language)
                AppHost.onLanguageChanged()
            },
            t("Language"),
            Modifier.fillMaxWidth(),
        ) { it?.name ?: t("Automatic") }
        LinkButton(t("Improve the translation"), AppIcons.ExternalLink, Modifier.flush()) { FileActions.browse(guideForTranslations()) }
        CardRow(t("Notifications and permissions"), t("Opens the page of this app in the Android settings"), AppIcons.Bell, trailing = AppIcons.ExternalLink, inset = 0.dp) {
            AppHost.context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", AppHost.context.packageName, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}

/** The guide in the language of the app. */
private fun guideForTranslations(): String {
    val folder = Texts.current.code.let { if (it == Language.English.code) "" else "$it/" }
    return "https://github.com/SvenGDK/PS-Multi-Tools/blob/main/Docs/${folder}Translations.md"
}

/** A small picture of the app in the colors of a theme. */
@Composable
private fun ThemeTile(choice: ThemeChoice, isSelected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val colors = choice.palette(isSystemInDarkTheme())
    Column(modifier.width(88.dp).selectable(isSelected, role = Role.RadioButton, onClick = onClick), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        Surface(shape = MaterialTheme.shapes.medium, border = if (isSelected) BorderStroke(2.dp, palette.accent) else BorderStroke(1.dp, palette.lineStrong)) {
            Column(Modifier.fillMaxWidth().height(62.dp).background(colors.background).padding(8.dp), Arrangement.spacedBy(5.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).clip(CircleShape).background(colors.accent))
                    Box(Modifier.width(26.dp).height(5.dp).clip(CircleShape).background(colors.fgDim))
                }
                repeat(2) { Box(Modifier.fillMaxWidth().height(12.dp).clip(RoundedCornerShape(4.dp)).background(colors.bgCard)) }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            if (isSelected) Icon(AppIcons.CircleCheck, null, Modifier.size(14.dp), palette.accentText)
            Text(choice.label, style = MaterialTheme.typography.labelMedium, color = if (isSelected) palette.accentText else palette.fgDim)
        }
    }
}

/** Address, ports and sign-in data of one console. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ConsoleAddressFields(console: ConsoleId) {
    val address = AppHost.settings.current.console(console)
    val set = { value: ConsoleAddress -> AppHost.settings.setConsole(console, value) }
    var isOpen by remember(console) { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        val hostError = if (address.host.isEmpty() || HostNames.isValid(address.host)) null else t("Enter an IP address such as 192.168.0.20.")
        HostInput(console, address.host, { set(AppHost.settings.current.console(console).copy(host = it)) }, hostError)
        if (isOpen) {
            val port = { value: Int -> if (value in 1..65535) null else t("Enter a port from 1 to 65535.") }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp), maxItemsInEachRow = 2) {
                PortInput(address.ftpPort, { set(address.copy(ftpPort = it ?: 0)) }, t("FTP port"), port(address.ftpPort), Modifier.weight(1f))
                if (console != ConsoleId.PS3) PortInput(address.payloadPort, { set(address.copy(payloadPort = it ?: 0)) }, t("Payload port"), port(address.payloadPort), Modifier.weight(1f))
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp), maxItemsInEachRow = 2) {
                TextInput(address.user, { set(address.copy(user = it)) }, t("FTP user"), Modifier.weight(1f), placeholder = "anonymous")
                PasswordInput(address.password, { set(address.copy(password = it)) }, t("FTP password"), Modifier.weight(1f))
            }
        }
        LinkButton(t("Ports and sign-in"), if (isOpen) AppIcons.ChevronUp else AppIcons.ChevronDown, Modifier.flush()) { isOpen = !isOpen }
    }
}

@Composable
private fun Downloads() {
    val settings = AppHost.settings.current
    Section(t("Downloads")) {
        var text by remember { mutableStateOf(settings.downloadServer) }
        TextInput(
            text,
            { value ->
                text = value
                if (value.isBlank() || Web.isAddress(value.trim())) AppHost.settings.update { it.copy(downloadServer = value.trim()) }
            },
            t("Download server"),
            placeholder = "https://",
            help = t("Used for older firmware and files that have no official page. Leave it empty to use the server of this build."),
            error = if (text.isBlank() || Web.isAddress(text.trim())) null else t("Enter an address that starts with http:// or https://."),
            keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
        )
        SwitchRow(settings.checksForUpdates, { value -> AppHost.settings.update { it.copy(checksForUpdates = value) } }, t("Check for new versions of PS Multi Tools at startup"))
        SwitchRow(settings.loadsCovers, { value -> AppHost.settings.update { it.copy(loadsCovers = value) } }, t("Download missing covers from the internet"))
    }
}

@Composable
private fun StorageSpace() {
    val scope = rememberCoroutineScope()
    var size by remember { mutableLongStateOf(0) }
    LaunchedEffect(Unit) { size = withContext(Dispatchers.IO) { sizeOf(AppHost.context.cacheDir) } }
    Section(t("Storage space")) {
        Hint(t("Covers and temporary files: {0}", ByteSize.format(size)))
        SecondaryButton(t("Delete temporary files"), AppIcons.Trash, enabled = size > 0 && AppHost.jobs.running.isEmpty()) {
            scope.launch {
                size = withContext(Dispatchers.IO) {
                    AppHost.context.cacheDir.listFiles().orEmpty().forEach { it.deleteRecursively() }
                    sizeOf(AppHost.context.cacheDir)
                }
            }
        }
    }
}

private fun sizeOf(folder: File): Long = folder.walkBottomUp().filter { it.isFile }.sumOf { it.length() }
