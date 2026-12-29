package com.psmultitools.app.tools.builder

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultLine
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.packages.GameCard
import com.psmultitools.app.tools.packages.GameHead
import com.psmultitools.app.tools.packages.PACKAGES
import com.psmultitools.app.tools.packages.PackageTool
import com.psmultitools.app.tools.packages.PasscodeInput
import com.psmultitools.app.tools.packages.PasscodeState
import com.psmultitools.app.tools.packages.PasteAction
import com.psmultitools.app.tools.packages.SENDER
import com.psmultitools.app.tools.packages.WarningNotice
import com.psmultitools.app.tools.packages.cardOf
import com.psmultitools.app.tools.packages.nextStep
import com.psmultitools.app.tools.packages.packagesFolder
import com.psmultitools.app.ui.*
import com.psmultitools.core.builder.Ps5AppFiles
import com.psmultitools.core.builder.Ps5PackageBuilder
import com.psmultitools.core.builder.Ps5PackageOptions
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Builds a package from the folder of a PS5 app or game. */
internal class BuilderTool(info: ToolInfo) : PackageTool(info) {
    /**
     * What the page shows of the folder.
     * @property problem Names the programs that cannot start.
     */
    private class Found(val head: GameHead, val problem: String?)

    private val source = FolderState()
    private var found by mutableStateOf<Found?>(null)
    private val passcode: PasscodeState = PasscodeState(::checkPasscode)
    private var isPacked by mutableStateOf(true)
    private var isAddOn by mutableStateOf(false)
    private var addOnKey by mutableStateOf("")

    /** Fields show what is wrong after a build that could not start. */
    private var isChecked by mutableStateOf(false)

    /** Changes when the card with the options has to open, because something in it is wrong. */
    private var openings by mutableIntStateOf(0)

    private val entitlementKey: String get() = addOnKey.filterNot(Char::isWhitespace)
    private val keyError: String? get() = entitlementKey.let { if (isAddOn && it.isNotEmpty()) Ps5PackageOptions.checkEntitlementKey(it) else null }

    init {
        passcode.type(Ps5PackageOptions.DEFAULT_PASSCODE)
    }

    private fun checkPasscode() {
        passcode.problem = Ps5PackageOptions.checkPasscode(passcode.text)
    }

    override fun open(files: List<StorageEntry>) = launch {
        val folder = files.firstOrNull() as? StorageFolder ?: return@launch
        if (!isFree()) return@launch
        source.set(folder)
        show(folder)
    }

    private suspend fun show(folder: StorageFolder) {
        found = null
        found = load(t("Reading {0}", folder.name)) { operation ->
            val files = Ps5AppFiles.of(folder, operation)
            val head = cardOf(folder).head
            Found(GameHead(head.title, head.ids, head.tags + Counts.files(files.count) + ByteSize.format(files.size), head.icon), files.findProblem(operation))
        }
        if (found == null) source.error = takeError()
    }

    private fun build() = launch {
        val folder = source.require()
        isChecked = passcode.error != null || keyError != null
        if (isChecked) openings++
        if (folder == null || isChecked) return@launch
        if ("${AppHost.output.label}/$PACKAGES/".startsWith("${folder.location}/")) {
            return@launch showError(UserException(t("Save the package outside of the app folder, otherwise it becomes part of the next package.")))
        }
        val options = Ps5PackageOptions(passcode.text.ifEmpty { Ps5PackageOptions.DEFAULT_PASSCODE }, isPacked, isAddOn, entitlementKey.ifEmpty { Ps5PackageOptions.DEFAULT_ENTITLEMENT_KEY })
        val name = packageName(FileNames.clean(folder.name) + ".pkg") ?: return@launch
        perform(t("Building the package")) { operation ->
            // Files can have changed since the choice of the folder.
            val files = Ps5AppFiles.of(folder, operation)
            files.replacedPrograms.forEach { operation.log(t("{0} is encrypted. The package uses its readable copy.", it)) }
            val built = Ps5PackageBuilder.build(files, packagesFolder(), name, options, operation)
            val file = listOf(built.file)
            ToolResult(
                t("The package was built ({0}).", ByteSize.format(built.file.size)),
                if (built.notes.isEmpty()) ResultState.Good else ResultState.Warning,
                file,
                built.notes.map { ResultLine(ResultState.Warning, it) },
                listOfNotNull(nextStep(SENDER, t("Send to console"), file), nextStep("ps5.pkg.viewer", t("Show package"), file)),
            )
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard {
            FolderInput(
                source,
                t("Folder of the app or game"),
                t("Backups (.esbak) and files that belong to an old package are left out. Encrypted programs are replaced by their readable copies from the folder \"decrypted\"."),
                !isBusy,
            ) { folder -> if (folder != null) launch { show(folder) } }
        }
        found?.let { shown ->
            GameCard(shown.head)
            shown.problem?.let { WarningNotice(it) }
        }
        key(openings) { ExpandCard(t("Options"), summary = summary(), isOpenAtFirst = isChecked && (passcode.error ?: keyError) != null) { Options() } }
        AppCard {
            OutputRow(!isBusy)
            Hint(t("The files go into the folder {0}.", PACKAGES))
            Hint(t("The package is fake-signed, with all of its programs. A console needs kstuff to install and start it."))
            PrimaryButton(t("Build package"), AppIcons.PackagePlus, Modifier.fillMaxWidth(), !isBusy, ::build)
        }
    }

    /** What the closed card says about the options. */
    @Composable
    private fun summary(): String = passcode.error ?: keyError ?: Texts.listOf(
        listOf(
            if (isAddOn) t("Add-on without program") else null,
            if (isPacked) t("Compress files") else null,
            if (passcode.text.any { it != '0' }) t("Passcode") else null,
        ),
    )

    @Composable
    private fun Options() {
        PasscodeInput(passcode, t("Encrypts the network files and licenses in the package. 32 zeros are usual."), !isBusy)
        SwitchRow(isPacked, { isPacked = it }, t("Compress files"), help = t("Makes the package smaller, in the same way as the publishing tools. The build takes longer."), enabled = !isBusy)
        SwitchRow(isAddOn, { isAddOn = it }, t("Add-on without program"), enabled = !isBusy)
        if (isAddOn) {
            val set: (String) -> Unit = { addOnKey = it }
            Column {
                Hint(t("Key of the add-on (only if the game asks for one)"))
                TextInput(
                    addOnKey,
                    set,
                    t("32 characters"),
                    error = if (isChecked) keyError else null,
                    enabled = !isBusy,
                    isCode = true,
                    keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii),
                    trailing = { PasteAction(addOnKey, !isBusy, set) },
                )
            }
        }
    }
}
