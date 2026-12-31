package com.psmultitools.app.pages

import android.os.Build
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.BuildConfig
import com.psmultitools.app.R
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.shell.Page
import com.psmultitools.app.shell.Updates
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.CardRow
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.Text
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import com.psmultitools.core.updates.UpdateCheck
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Version, updates, links and licenses. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AboutPage() {
    PageFrame(t("About")) {
        ScrollContent {
            AppCard(padding = PaddingValues(20.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.logo), null, Modifier.width(76.dp).height(48.dp), Color.Unspecified)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                        Text(stringResource(R.string.app_name), style = MaterialTheme.typography.headlineSmall, color = palette.fg)
                        Hint(t("Backup manager and toolbox for PlayStation consoles"))
                        Hint(t("Version {0}", BuildConfig.VERSION_NAME) + ", Android ${Build.VERSION.RELEASE}")
                    }
                }
                Hint(t("Copyright SvenGDK 2011-2027. Free software under the AGPL-3.0 license."))
            }
            Section(t("Updates")) {
                if (Updates.text.isNotEmpty()) Hint(Updates.text)
                Updates.found?.notes?.takeIf { it.isNotEmpty() }?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = palette.fgDim) }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Updates.found?.let { PrimaryButton(t("Download"), AppIcons.Download) { FileActions.browse(it.file) } }
                    SecondaryButton(t("Check for updates"), AppIcons.RefreshCw, enabled = !Updates.isChecking) { Updates.check(isSilent = false) }
                    SecondaryButton(t("All versions"), AppIcons.ExternalLink) { FileActions.browse(UpdateCheck.RELEASES) }
                }
            }
            Section(t("Help")) {
                Hint(t("When you report a problem, describe the steps that lead to it and attach the newest log file."))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    SecondaryButton(t("Project page"), AppIcons.ExternalLink) { FileActions.browse(PROJECT) }
                    SecondaryButton(t("Report a problem"), AppIcons.Bug) { FileActions.browse("$PROJECT/issues") }
                    SecondaryButton(t("Log files"), AppIcons.ScrollText) { AppHost.scope.launch { offerLog() } }
                    SecondaryButton(t("License"), AppIcons.FileText) { AppHost.navigator.open(Page.License(ownCredit.name)) }
                }
            }
            AppCard(padding = PaddingValues(0.dp), spacing = 0.dp) {
                Heading(t("Libraries by other developers"), Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 6.dp))
                credits.forEachIndexed { index, credit ->
                    if (index > 0) HorizontalDivider(color = palette.line)
                    CardRow(credit.name, "${credit.by}, ${credit.license}", AppIcons.CodeXml) { AppHost.navigator.open(Page.License(credit.name)) }
                }
            }
        }
    }
}

private enum class LogAction { Save, Share }

/** Android hides the files of an app from others. So a copy goes to a folder where the browser finds it, or directly to another app. */
private suspend fun offerLog() {
    val log = DiskFile(AppLog.newest ?: return)
    val choices = listOf(
        DialogChoice(LogAction.Save, t("Save"), AppHost.output.label) { AppIcons.Save },
        DialogChoice(LogAction.Share, t(mark("button", "Share"))) { AppIcons.Share2 },
    )
    when (AppHost.dialogs.choose(log.name, choices, Texts.listOf(listOf(ByteSize.format(log.size), Dates.dateTime(log.modified))))) {
        LogAction.Share -> FileActions.share(listOf(log))
        LogAction.Save -> try {
            val saved = withContext(Dispatchers.IO) { AppHost.output.open().let { it.write(it.uniqueName(log.name), log.file.readBytes()) } }
            AppHost.output.announce(listOf(saved))
            AppHost.toast(t("{0} was saved.", saved.name), t("Open folder")) { FileActions.showFolder(saved) }
        } catch (error: Exception) {
            AppHost.toast(describe(error))
        }
        null -> {}
    }
}
