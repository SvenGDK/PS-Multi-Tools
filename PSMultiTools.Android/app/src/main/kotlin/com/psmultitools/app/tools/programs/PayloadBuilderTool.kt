package com.psmultitools.app.tools.programs

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.*
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.archives.ArchiveExtractor
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.walk
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.payloads.AppTitleSource
import com.psmultitools.core.payloads.OriginalIcons
import com.psmultitools.core.payloads.PayloadBuild
import com.psmultitools.core.payloads.PayloadBuildException
import com.psmultitools.core.payloads.PayloadRepository
import com.psmultitools.core.payloads.PayloadSource
import com.psmultitools.core.payloads.SelfDecrypterSource
import com.psmultitools.core.payloads.TitlePlace
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Builds two payloads with own settings in a GitHub repository of the user and restores the icons that "App titles" has changed. */
internal class PayloadBuilderTool(info: ToolInfo) : Tool(info) {
    /** What the page does. Both texts are marked. */
    private enum class Work(val title: String, val help: String) {
        Decrypter(mark("SELF decrypter"), mark("Dumps decrypted programs and libraries of the PS5.")),
        Titles(mark("App titles"), mark("Writes the name of each app on its icon on the home screen.")),
        Restore(mark("Restore original icons"), mark("Removes the names that \"App titles\" has written on the icons. This works over FTP and needs no build.")),
    }

    private var work by mutableStateOf(Work.Decrypter)
    private var host by mutableStateOf("")
    private var port by mutableStateOf<Int?>(null)
    private var toUsb by mutableStateOf(false)
    private var withSystem by mutableStateOf(false)
    private var fontSize by mutableStateOf<Int?>(60)
    private var place by mutableStateOf(TitlePlace.Bottom)
    private var repository by mutableStateOf(AppHost.settings.value(REPOSITORY).orEmpty())
    private var branch by mutableStateOf(AppHost.settings.value(BRANCH) ?: "main")
    private var token by mutableStateOf("")
    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)

    /** Fields show what is wrong after the first try. */
    private var isChecked by mutableStateOf(false)

    private val hostError: String? get() = if (host.isEmpty() || HostNames.isValid(host)) null else t("Enter an IP address such as 192.168.0.10.")
    private val portError: String? get() = if (port.let { it == null || HostNames.isValidPort(it) }) null else t("Enter a port from 1 to 65535.")
    private val sizeError: String? get() = if (fontSize.let { it != null && it in SIZES }) null else t("Enter a number from {0} to {1}.", SIZES.first, SIZES.last)
    private val repositoryError: String? get() = if (PayloadRepository.parseName(repository) != null) null else t("Enter the repository as owner/name.")
    private val branchError: String? get() = if (branch.isNotBlank()) null else t("Enter a value.")
    private val tokenError: String? get() = if (token.isNotBlank()) null else t("Enter a value.")

    private val source: PayloadSource
        get() = if (work == Work.Titles) AppTitleSource(fontSize ?: SIZES.first, place) else SelfDecrypterSource(host.ifEmpty { null }, port, toUsb, withSystem)

    private fun build() = launch {
        isChecked = true
        val own = if (work == Work.Titles) listOf(sizeError) else listOf(hostError, portError)
        if ((own + repositoryError + branchError + tokenError).any { it != null }) return@launch
        AppHost.settings.setValue(REPOSITORY, repository.trim())
        AppHost.settings.setValue(BRANCH, branch.trim())
        val payload = source
        val target = PayloadRepository(PayloadRepository.parseName(repository) ?: return@launch, branch.trim(), token.trim())
        perform(t("Building the payload")) { operation ->
            val folder = AppHost.output.open().folder("Payloads")
            val archive = try {
                PayloadBuild(target).run(payload, folder, folder.uniqueName(payload.downloadName), operation)
            } catch (error: PayloadBuildException) {
                val address = error.logAddress
                val actions = if (address.isEmpty()) emptyList() else listOf(ResultAction(t("Open the build on GitHub"), { AppIcons.Globe }) { FileActions.browse(address) })
                return@perform ToolResult(error.message.orEmpty(), ResultState.Bad, actions = actions)
            }
            val content = folder.folder(folder.uniqueName(FileNames.stem(archive.name), isFolder = true))
            ArchiveExtractor.extract(archive, content, operation)
            quietly { archive.delete() }
            val program = content.walk(operation).firstNotNullOfOrNull { (_, entry) -> (entry as? StorageFile)?.takeIf { FileNames.extension(it.name) == ".elf" } }
            // The page of the decrypter shows what the payload prints.
            val sender = AppHost.tools.find(if (payload is SelfDecrypterSource) "ps5.self" else "payload.sender")
            val send = if (program == null || sender == null) null else ResultAction(t("Send to the PS5"), sender.icon) { AppHost.openTool(sender.id, listOf(program)) }
            ToolResult(t("The payload was built and downloaded."), files = listOf(content), actions = listOfNotNull(send))
        }
    }

    private fun restore() = launch {
        val address = console.require() ?: return@launch
        perform(t("Restoring icons"), JobKind.Console) { operation ->
            operation.begin(t("Connecting to the PS5"))
            // Without a guard: after "Cancel" the connection still has to remove the unfinished file.
            ConsoleFtp.connectToAny(address.ftp, operation).use { ftp ->
                operation.begin(t("Looking for icons"))
                val icons = OriginalIcons.find(ftp, operation)
                if (icons.isEmpty()) throw UserException(t("There are no original icons in /user/appmeta on the console."))
                val question = t(
                    icons.size,
                    "The icon0.png file of {0} app in /user/appmeta will be replaced by its original picture.",
                    "The icon0.png files of {0} apps in /user/appmeta will be replaced by their original pictures.",
                    icons.size,
                )
                if (!AppHost.dialogs.ask(operation) { confirm(t("Restore the icons?"), question, t("Restore")) }) return@use ToolResult(t("Nothing was changed."), ResultState.Warning)
                val outcome = OriginalIcons.restore(ftp, icons, operation)
                ToolResult(outcome.message, if (outcome.state == OutcomeState.Good) ResultState.Good else ResultState.Warning)
            }
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard {
            ChipChoice(work, Work.entries, ::choose, enabled = !isBusy) { t(it.title) }
            Hint(t(work.help))
            when (work) {
                Work.Decrypter -> DecrypterFields()
                Work.Titles -> TitleFields()
                Work.Restore -> {
                    ConsoleField(console, !isBusy)
                    PrimaryButton(t("Restore icons"), AppIcons.RotateCcw, Modifier.fillMaxWidth(), !isBusy, ::restore)
                }
            }
        }
        if (work != Work.Restore) BuildCard()
    }

    private fun choose(value: Work) {
        if (value == work) return
        work = value
        isChecked = false
        result = null
        log.clear()
    }

    @Composable
    private fun DecrypterFields() {
        ChoiceInput(toUsb, listOf(false, true), { toUsb = it }, t("Save the files to"), enabled = !isBusy) { if (it) t("USB drive (/mnt/usb0/PS5)") else t("Internal storage (/data/dump)") }
        SwitchRow(withSystem, { withSystem = it }, t("Also dump kernel files and system libraries"), enabled = !isBusy)
        TextInput(
            host,
            { host = it.trim() },
            t("Computer that receives the messages"),
            placeholder = "192.168.0.10",
            help = t("Empty: the address in the source is kept."),
            error = if (isChecked) hostError else null,
            enabled = !isBusy,
            isCode = true,
            keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
        )
        NumberInput(port, { port = it }, t("Port on this computer"), help = t("Empty: the port in the source is kept."), error = if (isChecked) portError else null, enabled = !isBusy)
    }

    @Composable
    private fun TitleFields() {
        NumberInput(fontSize, { fontSize = it }, t("Font size"), error = sizeError, enabled = !isBusy)
        Hint(t("Position of the name"))
        ChipChoice(place, TitlePlace.entries, { place = it }, enabled = !isBusy) { it.label }
    }

    @Composable
    private fun BuildCard() = Section(t("Build on GitHub")) {
        val payload = source
        Hint(
            t(
                "The repository has to contain {0} and the workflow .github/workflows/{1}. The settings are saved there as a commit, then GitHub Actions builds the payload.",
                payload.sourcePath,
                payload.workflow,
            ),
        )
        val address = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri)
        TextInput(repository, { repository = it }, t("Repository"), placeholder = "owner/name", error = if (isChecked) repositoryError else null, enabled = !isBusy, isCode = true, keyboard = address)
        TextInput(branch, { branch = it }, t("Branch"), error = if (isChecked) branchError else null, enabled = !isBusy, isCode = true, keyboard = address)
        PasswordInput(
            token,
            { token = it },
            t("Access token"),
            enabled = !isBusy,
            help = t("Needs the rights to read and write contents and actions of this repository. It is only sent to GitHub and forgotten when the program closes."),
            error = if (isChecked) tokenError else null,
        )
        OutputRow(!isBusy)
        PrimaryButton(t("Build payload"), AppIcons.Hammer, Modifier.fillMaxWidth(), !isBusy, ::build)
    }

    private companion object {
        const val REPOSITORY = "payload.repository"
        const val BRANCH = "payload.branch"
        val SIZES = 8..200
    }
}
