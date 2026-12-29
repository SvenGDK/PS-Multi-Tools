package com.psmultitools.app.tools.builder

import com.psmultitools.core.builder.Ps5Shortcut
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.Serializable

/** What a shortcut opens. */
internal enum class LinkKind(private val text: String) {
    Web(mark("Web page")),
    Homebrew(mark("Homebrew app (websrv)")),
    System(mark("System page")),
    Other(mark("Other address")),
    ;

    val label: String get() = t(text)
}

/** Pages of the PS5 that have an address. */
internal enum class SystemPage(private val text: String, val link: String) {
    DebugSettings(mark("Debug settings"), "pssettings:play?function=debug_settings"),
    PackageInstaller(mark("Package installer"), "pssettings:play?mode=settings&function=pkginstaller"),
    Storage(mark("page of the PS5 settings", "Storage"), "pssettings:play?mode=settings&function=storage&storage=internal&userid="),
    Downloads(mark("Downloads"), "psdlmgmt:show?tab"),
    ;

    val label: String get() = t(text)
}

private val webPattern = Regex("https?://[^\\s/?#]+\\S*", RegexOption.IGNORE_CASE)

/** The inputs that can be wrong, in their order on the page. */
internal enum class ShortcutField { Title, Web, Program, Other, ContentId, Version, Firmware }

/**
 * The copy of a file that the user has chosen.
 * @property copy Its name in the folder of the app.
 * @property name The name that the user knows.
 */
@Serializable
internal data class KeptFile(val copy: String, val name: String)

/** Everything that the page asks for a shortcut. */
@Serializable
internal data class ShortcutForm(
    val contentId: String,
    val title: String = "",
    val isMedia: Boolean = false,
    val kind: LinkKind = LinkKind.Web,
    val web: String = "",
    val program: String = "",
    val arguments: String = "",
    val page: SystemPage = SystemPage.DebugSettings,
    val other: String = "",
    val icon: KeptFile? = null,
    val background: KeptFile? = null,
    val music: KeptFile? = null,
    val version: String = "01.000.000",
    val firmware: String = "",
    val usesHttpCache: Boolean = false,
    val isTwinTurbo: Boolean = false,
) {
    /** The address that the console opens. */
    val link: String
        get() = when (kind) {
            LinkKind.Web -> web
            LinkKind.Homebrew -> Ps5Shortcut.homebrewLink(program, arguments)
            LinkKind.System -> page.link
            LinkKind.Other -> other
        }

    /** What the shortcut opens, for the user. */
    val target: String
        get() = when (kind) {
            LinkKind.Web -> web
            LinkKind.Homebrew -> program
            LinkKind.System -> page.label
            LinkKind.Other -> other
        }

    /** The inputs as the package needs them. The fields themselves keep every letter as it is: a field that changes its text loses letters of quick typing. */
    fun cleaned() = copy(
        contentId = contentId.filterNot(Char::isWhitespace).uppercase(),
        title = title.trim(),
        web = web.trim(),
        program = program.trim(),
        arguments = arguments.trim(),
        other = other.trim(),
        version = version.trim(),
        firmware = firmware.trim(),
    )

    /** What is wrong with the inputs. */
    fun findErrors(): Map<ShortcutField, String> = cleaned().run {
        val errors = LinkedHashMap<ShortcutField, String>()
        fun add(field: ShortcutField, error: String?) {
            if (error != null) errors[field] = error
        }
        add(ShortcutField.Title, if (title.isEmpty()) t("Enter a title.") else null)
        when (kind) {
            LinkKind.Web -> add(ShortcutField.Web, if (webPattern.matches(web)) null else t("Enter an address that starts with http:// or https://."))
            LinkKind.Homebrew -> {
                val isPath = program.length > 1 && program.startsWith('/') && !program.endsWith('/')
                add(ShortcutField.Program, if (isPath) null else t("Enter the full path on the console, for example /data/homebrew/App/app.elf."))
            }
            LinkKind.System -> {}
            LinkKind.Other -> add(ShortcutField.Other, Ps5Shortcut.checkLink(other))
        }
        add(ShortcutField.ContentId, Ps5Shortcut.checkContentId(contentId))
        add(ShortcutField.Version, Ps5Shortcut.checkVersion(version))
        add(ShortcutField.Firmware, if (Ps5Shortcut.parseFirmware(firmware) == null) t("Enter a firmware version such as 04.50.") else null)
        errors
    }
}

/**
 * All that the app remembers of the page.
 * @property form The current inputs, null before the first ones.
 * @property projects The shortcuts that the user has built or saved, with the newest first. Each one has its own content ID.
 */
@Serializable
internal data class ShortcutList(val form: ShortcutForm? = null, val projects: List<ShortcutForm> = emptyList())
