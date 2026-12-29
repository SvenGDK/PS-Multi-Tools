package com.psmultitools.core.formats

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.math.BigDecimal
import java.util.Locale

/** How a value is shown and edited. */
enum class SfoDisplay {
    Text,
    LongText,
    Number,

    /** A version stored as digits of a hexadecimal number: 0x05050000 is 5.05. */
    Version,

    /** One of several known values. */
    Choice,

    /** A number whose bits are switches. */
    Flags,

    /** Bytes that are no text. */
    Data,
}

/** A known value of a parameter. */
class SfoChoice(val value: String, private val text: String) {
    val label: String get() = t(text)
}

/** One switch inside of a number. [isHelper] belongs to other switches and is not worth a mention in a description. [needs] are switches that have to be on together with this one. */
class SfoFlag(val mask: Long, private val text: String, val isHelper: Boolean = false, val needs: Long = 0) {
    val label: String get() = t(text)
}

/**
 * What is known about one parameter.
 * @property choices Known values of a [SfoDisplay.Choice].
 * @property example Example of the expected form, for example "01.00".
 * @property isRare Only some files have it, so forms show it when the file contains it.
 */
class SfoKeyInfo(
    val key: String,
    private val text: String,
    val type: SfoType,
    val maxLength: Int,
    val display: SfoDisplay,
    val choices: List<SfoChoice> = emptyList(),
    val example: String = "",
    val isRare: Boolean = false,
) {
    val label: String get() = t(text)
}

/** The known parameters of PARAM.SFO with names, sizes and the meaning of their values. */
object SfoKeys {
    private val levels = listOf(SfoChoice("0", mark("0 (not set)"))) + (1..11).map { SfoChoice(it.toString(), it.toString()) }
    private val buttonPatterns = listOf(mark("Pattern 1"), mark("Pattern 2"), mark("Pattern 3"), mark("Pattern 4"), mark("Pattern 5"), mark("Pattern 6"), mark("Pattern 7"), mark("Pattern 8"))
    private val noYes = listOf(SfoChoice("0", mark("No")), SfoChoice("1", mark("Yes")))
    private val bootable = listOf(SfoChoice("0", mark("No")), SfoChoice("1", mark("Yes (mode 1)")), SfoChoice("2", mark("Yes (mode 2)")))

    private val ps3Categories = listOf(

        SfoChoice("HG", mark("HDD game")), SfoChoice("DG", mark("Disc game")), SfoChoice("GD", mark("Game data")), SfoChoice("SD", mark("Save data")), SfoChoice("1P", mark("PS1 classic")), SfoChoice("2P", mark("PS2 classic")), SfoChoice("2G", mark("PS2 game, installed")), SfoChoice("2D", mark("PS2 data")),
        SfoChoice("MN", mark("PSP mini")), SfoChoice("PE", mark("PSP remaster")), SfoChoice("PP", mark("PSP game")), SfoChoice("MS", mark("PSP save data")), SfoChoice("AP", mark("Photo app")), SfoChoice("AM", mark("Music app")), SfoChoice("AV", mark("Video app")), SfoChoice("AT", mark("TV app")), SfoChoice("AS", mark("App streaming")),
        SfoChoice("BV", mark("Broadcast video")), SfoChoice("WT", mark("Web TV")), SfoChoice("HM", mark("PlayStation Home")), SfoChoice("CB", mark("Network")), SfoChoice("SF", mark("Storefront")), SfoChoice("AR", mark("Autoinstall folder")), SfoChoice("DP", mark("Disc packages")), SfoChoice("IP", mark("Installation package")),
        SfoChoice("TR", mark("Theme folder")), SfoChoice("VR", mark("Video folder")), SfoChoice("VI", mark("Video")), SfoChoice("XR", mark("Extra folder")), SfoChoice("DM", mark("Disc movie")),
    )

    private val pspCategories = listOf(

        SfoChoice("UG", mark("UMD game")), SfoChoice("MG", mark("Memory Stick game")), SfoChoice("EG", mark("PSP game for the internal storage")), SfoChoice("ME", mark("PS1 classic")), SfoChoice("PG", mark("Game update")), SfoChoice("MA", mark("App")), SfoChoice("MS", mark("Save data")), SfoChoice("WG", mark("WLAN game")),
    )

    /// <summary>PS4 and PS Vita share these codes.</summary>
    private val appCategories = listOf(

        SfoChoice("gd", mark("Game or app")), SfoChoice("gp", mark("Update")), SfoChoice("ac", mark("Add-on")), SfoChoice("sd", mark("Save data")), SfoChoice("bd", mark("Blu-ray disc")), SfoChoice("gc", mark("Game content")), SfoChoice("gda", mark("System app")), SfoChoice("gdb", mark("System app (gdb)")), SfoChoice("gdc", mark("Large app")),
        SfoChoice("gdd", mark("Background app")), SfoChoice("gde", mark("Mini app or video service")), SfoChoice("gdk", mark("Video service, web app")), SfoChoice("gdl", mark("PS Cloud beta app")), SfoChoice("gdO", mark("PS2 classic")), SfoChoice("gpc", mark("Update of a large app")), SfoChoice("gpd", mark("Update of a background app")),
        SfoChoice("gpe", mark("Update of a mini app")), SfoChoice("gpk", mark("Update of a web app")), SfoChoice("gpl", mark("Update of a PS Cloud beta app")), SfoChoice("la", mark("LiveArea")), SfoChoice("wda", mark("System app (wda)")),
    )

    private val languages = listOf(

        mark("Japanese"), mark("English (US)"), mark("French"), mark("Spanish"), mark("German"), mark("Italian"), mark("Dutch"), mark("Portuguese"), mark("Russian"), mark("Korean"), mark("Chinese (traditional)"), mark("Chinese (simplified)"), mark("Finnish"), mark("Swedish"), mark("Danish"), mark("Norwegian"), mark("Polish"),
        mark("Portuguese (Brazil)"), mark("English (UK)"), mark("Turkish"), mark("Spanish (Latin America)"), mark("Arabic"), mark("French (Canada)"), mark("Czech"), mark("Hungarian"), mark("Greek"), mark("Romanian"), mark("Thai"), mark("Vietnamese"), mark("Indonesian"), mark("Ukrainian"),
    )

    private val resolutions = listOf(SfoFlag(8, "1080p"), SfoFlag(4, "720p"), SfoFlag(32, "576p (16:9)"), SfoFlag(2, "576p"), SfoFlag(16, "480p (16:9)"), SfoFlag(1, "480p"))

    private val soundFormats = listOf(SfoFlag(0x10, "LPCM 7.1"), SfoFlag(0x4, "LPCM 5.1"), SfoFlag(0x1, "LPCM 2.0"), SfoFlag(0x200, "DTS", needs = 0x2), SfoFlag(0x100, mark("Dolby Digital"), needs = 0x2), SfoFlag(0x2, mark("Needed for Dolby Digital and DTS"), isHelper = true))

    private val deniedRegions = listOf(

        SfoFlag(0x1, mark("Japan")), SfoFlag(0x2, mark("USA and Canada")), SfoFlag(0x4, mark("Europe, Middle East and Africa")), SfoFlag(0x8, mark("Korea")), SfoFlag(0x10, mark("United Kingdom and Ireland")), SfoFlag(0x20, mark("Mexico, Central and South America")),
        SfoFlag(0x40, mark("Australia and New Zealand")), SfoFlag(0x80, mark("Singapore and Malaysia")), SfoFlag(0x100, mark("Taiwan")), SfoFlag(0x200, mark("Russia, Ukraine, India and Central Asia")), SfoFlag(0x400, mark("China")), SfoFlag(0x800, mark("Hong Kong")),
    )

    private val ps3Attributes = listOf(

        SfoFlag(0x1, mark("Remote Play on the PSP")), SfoFlag(0x4, mark("Remote Play on the PSP, version 2 (with version 1)"), needs = 0x1), SfoFlag(0x80, mark("Remote Play on the PS Vita")), SfoFlag(0x2, mark("Can be copied to the PSP")),
        SfoFlag(0x8, mark("XMB is always on in the game")), SfoFlag(0x10, mark("XMB is off in the game")), SfoFlag(0x20, mark("Your own background music in the game")), SfoFlag(0x40, mark("System voice chat")),
        SfoFlag(0x800000, mark("Supports the Move controller")), SfoFlag(0x100, mark("Warning: Move controller")), SfoFlag(0x200, mark("Warning: navigation controller (with Move)"), needs = 0x100), SfoFlag(0x400, mark("Warning: PlayStation Eye (with Move)"), needs = 0x100),
        SfoFlag(0x800, mark("Notice: Move calibration")), SfoFlag(0x1000, mark("Warning: stereoscopic 3D")), SfoFlag(0x2000, mark("Notice: PlayStation Now beta")),
        SfoFlag(0x10000, mark("Disc installs data")), SfoFlag(0x20000, mark("Disc has packages (PS3_EXTRA)")), SfoFlag(0x80000, mark("Game can be bought")), SfoFlag(0x100000, mark("License rule")), SfoFlag(0x400000, mark("No license logo")),
        SfoFlag(0x200000, mark("PC Engine emulator")), SfoFlag(0x4000000, mark("NEOGEO emulator (with PC Engine)"), needs = 0x200000),
    )

    /// <summary>An update carries over these groups of values into the installed game.</summary>
    private val ps3UpdateAttributes = listOf(

        SfoFlag(0x40000, mark("Replaces resolutions, sound formats and Remote Play")), SfoFlag(0x100000, mark("Replaces the XMB settings")), SfoFlag(0x200000, mark("Replaces the Move warnings")), SfoFlag(0x400000, mark("Replaces the 3D warning")), SfoFlag(0x800000, mark("Replaces the Move support")),
    )

    private val ps4Attributes = listOf(

        SfoFlag(0x1, mark("Supports logout of the first user")), SfoFlag(0x2, mark("Cross is the enter button in system dialogs")), SfoFlag(0x20, mark("The system chooses the enter button in dialogs")), SfoFlag(0x4, mark("PS Move warning in the options menu")),
        SfoFlag(0x8, mark("Supports stereoscopic 3D")), SfoFlag(0x10, mark("Is suspended by the PS button")), SfoFlag(0x100, mark("Is suspended by the PS button in special resolutions")), SfoFlag(0x40, mark("Changes the Share menu")), SfoFlag(0x80, mark("Automatic scaling")),
        SfoFlag(0x200, mark("HDCP is on")), SfoFlag(0x400, mark("HDCP is off (apps that are not games)")), SfoFlag(0x10000000, mark("Is not suspended when HDCP is lowered")), SfoFlag(0x40000000, mark("Expects HDCP 2.2 at startup")),
        SfoFlag(0x4000, mark("Supports PlayStation VR")), SfoFlag(0x4000000, mark("Needs PlayStation VR")), SfoFlag(0x1000000, mark("Supports large VR apps")), SfoFlag(0x800000, mark("Supports PS4 Pro (NEO mode)")), SfoFlag(0x20000000, mark("Supports HDR")),
        SfoFlag(0x8000, mark("CPU mode with 6 cores")), SfoFlag(0x10000, mark("CPU mode with 7 cores")), SfoFlag(0x800, mark("No limit for USB folders")), SfoFlag(0x1000, mark("Checks the sign-up")), SfoFlag(0x2000, mark("Update over 25 GB")), SfoFlag(0x40000, mark("Uses extra USB sound")),
        SfoFlag(0x80000, mark("Save data over 1 GB")), SfoFlag(0x100000, mark("Uses the HEVC decoder")), SfoFlag(0x200000, mark("Limits background downloads")), SfoFlag(0x400000, mark("Better NP signaling messages")), SfoFlag(0x2000000, mark("Text to speech")),
        SfoFlag(0x8000000, mark("Shrinks the download data")), SfoFlag(0x80000000L, mark("Checks the license on the disc")),
    )

    private val ps4Attributes2 = listOf(

        SfoFlag(0x1, mark("Initial data for the disc")), SfoFlag(0x2, mark("Supports video recording")), SfoFlag(0x4, mark("Supports content search")), SfoFlag(0x8, mark("Compatible content format")), SfoFlag(0x10, mark("PS VR: eye distance is off")), SfoFlag(0x20, mark("PS VR: eye distance can change")),
        SfoFlag(0x40, mark("Can resize the download data")), SfoFlag(0x2000, mark("Can resize the download data 1")), SfoFlag(0x400, mark("Download data version 2")), SfoFlag(0x80, mark("No system speech in the bitstream")), SfoFlag(0x100, mark("Separate broadcast mode")),
        SfoFlag(0x200, mark("No dummy load for PS Move tracking")), SfoFlag(0x800, mark("One-on-one matches with an old SDK")), SfoFlag(0x1000, mark("Team tournaments with an old SDK")), SfoFlag(0x40000, mark("Free-for-all tournaments")), SfoFlag(0x4000, mark("256 MB of additional flexible memory")),
        SfoFlag(0x8000, mark("2 MB pages (1)")), SfoFlag(0x10000, mark("2 MB pages (2)")), SfoFlag(0x20000, mark("Save data backup uses the disk budget of the app")), SfoFlag(0x400000, mark("Faster save data")), SfoFlag(0x100000, mark("Uses the scheduler of SDK 6.50")), SfoFlag(0x200000, mark("Uses the library HubAppUtil")),
    )

    private val vitaAttributes = listOf(

        SfoFlag(0x2, mark("Uses the location")), SfoFlag(0x80, mark("Shows the information bar at startup")), SfoFlag(0x100, mark("White information bar")), SfoFlag(0x200, mark("Transparent information bar")), SfoFlag(0x400, mark("Trial that can be upgraded")),
        SfoFlag(0x200000, mark("Health warning in the manual")), SfoFlag(0x2000000, mark("Uses the Twitter dialog")), SfoFlag(0x8000, mark("No communication zone")), SfoFlag(0x10000, mark("No LiveArea screenshot")), SfoFlag(0x4000000, mark("Runs in the background")),
        SfoFlag(0x8000000, mark("Teleport")), SfoFlag(0x10000000, mark("No touch emulation")),
    )

    private val known: Map<ConsoleId, List<SfoKeyInfo>> = mapOf(

        ConsoleId.PS3 to listOf(

            text("TITLE", mark("Title"), 128), text("TITLE_ID", mark("Title ID"), 16, "NPEB00001"), text("CONTENT_ID", mark("Content ID"), 48, "EP0001-NPEB00001_00-0000000000000000"), choice("CATEGORY", mark("Category"), ps3Categories, SfoType.Text, 4),
            text("VERSION", mark("Version"), 8, "01.00"), text("APP_VER", mark("App version"), 8, "01.00"), text("PS3_SYSTEM_VER", mark("Required firmware"), 8, "04.8000"), choice("PARENTAL_LEVEL", mark("Parental level"), levels), choice("BOOTABLE", mark("Can be started"), bootable),
            text("NP_COMMUNICATION_ID", mark("NP communication ID"), 16, "NPWR00001_00"), flags("RESOLUTION", mark("Resolutions")), flags("SOUND_FORMAT", mark("Sound formats")), flags("ATTRIBUTE", mark("Attributes")),
            text("TARGET_APP_VER", mark("App version to update"), 8, "01.00", isRare = true), flags("REGION_DENY", mark("Blocked regions"), isRare = true), text("SUB_TITLE", mark("Subtitle"), 128, isRare = true), long("DETAIL", mark("Details"), 1024), long("LICENSE", mark("License text"), 512),
            text("GAMEDATA_ID", mark("Game data ID"), 32, isRare = true), text("PATCH_FILE", mark("Patch file"), 32, isRare = true), number("ITEM_PRIORITY", mark("Priority in the list")), number("LANG", mark("Language number")), number("XMB_APPS", mark("XMB apps")),
            text("SAVEDATA_DIRECTORY", mark("Save data folder"), 64, isRare = true), text("SAVEDATA_LIST_PARAM", mark("Save data list value"), 8, isRare = true), SfoKeyInfo("ACCOUNT_ID", mark("Account ID"), SfoType.TextUnterminated, 16, SfoDisplay.Text, isRare = true),
            data("PARAMS", mark("Save data settings"), 1024), data("PARAMS2", mark("Save data settings 2"), 12), text("NPCOMMID", mark("NP communication ID"), 16, isRare = true), data("PADDING", mark("Filler"), 8), number("SOURCE", mark("Source")),
            choice("PARENTAL_LEVEL_A", mark("Parental level (America)"), levels, isRare = true), choice("PARENTAL_LEVEL_C", mark("Parental level (China)"), levels, isRare = true),
            choice("PARENTAL_LEVEL_E", mark("Parental level (Europe)"), levels, isRare = true), choice("PARENTAL_LEVEL_H", mark("Parental level (Hong Kong)"), levels, isRare = true),
            choice("PARENTAL_LEVEL_J", mark("Parental level (Japan)"), levels, isRare = true), choice("PARENTAL_LEVEL_K", mark("Parental level (Korea)"), levels, isRare = true),
        ),
        ConsoleId.PS4 to listOf(

            text("TITLE", mark("Title"), 128), text("TITLE_ID", mark("Title ID"), 12, "CUSA00001"), text("CONTENT_ID", mark("Content ID"), 48, "EP0001-CUSA00001_00-0000000000000000"), choice("CATEGORY", mark("Category"), appCategories, SfoType.Text, 4),
            text("VERSION", mark("Version"), 8, "01.00"), text("APP_VER", mark("App version"), 8, "01.00"), version("SYSTEM_VER", mark("Required firmware"), "05050000"), choice("PARENTAL_LEVEL", mark("Parental level"), levels),
            choice("APP_TYPE", mark("App type"), listOf(SfoChoice("0", mark("Not set")), SfoChoice("1", mark("Paid app")), SfoChoice("2", mark("App that can be upgraded")), SfoChoice("3", mark("Demo")), SfoChoice("4", mark("Freemium app")))),
            choice("DOWNLOAD_DATA_SIZE", mark("Download data size"), listOf(SfoChoice("0", mark("None")), SfoChoice("64", mark("64 MB (SDK 4 and older)")), SfoChoice("128", mark("128 MB (SDK 4 and older)")), SfoChoice("256", mark("256 MB")), SfoChoice("512", mark("512 MB")), SfoChoice("1024", mark("1 GB")))),
            text("PUBTOOLINFO", mark("Tool information"), 512, "c_date=20200101"), version("PUBTOOLVER", mark("Tool version"), "03870000"), flags("ATTRIBUTE", mark("Attributes")), flags("ATTRIBUTE2", mark("Attributes 2")),
            version("PUBTOOLMINVER", mark("Lowest tool version"), "02990000", isRare = true), text("FORMAT", mark("Format"), 4, "obs", isRare = true), number("DOWNLOAD_DATA_SIZE_1", mark("Download data size 1 (MB)")),
            choice("REMOTE_PLAY_KEY_ASSIGN", mark("Remote Play buttons"), listOf(SfoChoice("0", mark("Not set"))) + buttonPatterns.mapIndexed { i, name -> SfoChoice((i + 1).toString(), name) }, isRare = true),
            choice("IRO_TAG", mark("Theme type"), listOf(SfoChoice("0", mark("None")), SfoChoice("1", mark("SHAREfactory theme")), SfoChoice("2", mark("System theme"))), isRare = true), text("INSTALL_DIR_SAVEDATA", mark("Shares the save data of"), 12, "CUSA00001", isRare = true),
            *listOf(mark("Uses the add-ons of (1)"), mark("Uses the add-ons of (2)"), mark("Uses the add-ons of (3)"), mark("Uses the add-ons of (4)"), mark("Uses the add-ons of (5)"), mark("Uses the add-ons of (6)"), mark("Uses the add-ons of (7)"))
                .mapIndexed { i, label -> text("SERVICE_ID_ADDCONT_ADD_" + (i + 1), label, 20, "EP0001-CUSA00001_00", isRare = true) }.toTypedArray(),
            *listOf(mark("Custom value 1"), mark("Custom value 2"), mark("Custom value 3"), mark("Custom value 4")).mapIndexed { i, label -> number("USER_DEFINED_PARAM_" + (i + 1), label) }.toTypedArray(),
            number("DEV_FLAG", mark("Development switch")), number("PT_PARAM", mark("PT value")), number("SELF_2MIB_PAGE_AMOUNT", mark("Memory in 2 MB pages")), text("TARGET_APP_VER", mark("App version to update"), 8, "01.00", isRare = true),
            text("MAINTITLE", mark("Save data title"), 128, isRare = true), text("SUBTITLE", mark("Subtitle"), 128, isRare = true), long("DETAIL", mark("Details"), 1024), text("SAVEDATA_DIRECTORY", mark("Save data folder"), 32, isRare = true), number("SAVEDATA_LIST_PARAM", mark("Save data list value")),
            data("SAVEDATA_BLOCKS", mark("Save data blocks"), 8), data("ACCOUNT_ID", mark("Account ID"), 8), data("PARAMS", mark("Save data settings"), 1024),
        ),
        ConsoleId.PSP to listOf(

            text("TITLE", mark("Title"), 128), text("DISC_ID", mark("Disc ID"), 16, "ULES00001"), choice("CATEGORY", mark("Category"), pspCategories, SfoType.Text, 4), text("DISC_VERSION", mark("Version"), 8, "1.00"),
            text("PSP_SYSTEM_VER", mark("Required firmware"), 8, "6.60"), choice("PARENTAL_LEVEL", mark("Parental level"), levels), choice("BOOTABLE", mark("Can be started"), bootable), number("DISC_NUMBER", mark("Disc number"), isRare = false), number("DISC_TOTAL", mark("Number of discs"), isRare = false),
            choice("REGION", mark("Region"), listOf(SfoChoice("32768", mark("All regions")))), choice("MEMSIZE", mark("More memory (PSP-2000 and later)"), noYes), choice("USE_USB", mark("Uses USB accessories"), noYes), text("APP_VER", mark("App version"), 8, "01.00", isRare = true),
            number("ATTRIBUTE", mark("Attributes")), number("HRKGMP_VER", mark("Library version (HRKGMP)")), text("TARGET_APP_VER", mark("App version to update"), 8, "01.00", isRare = true), text("GAMEDATA_ID", mark("Game data ID"), 32, isRare = true), text("PBOOT_TITLE", mark("Title of the update"), 128, isRare = true),
            text("UPDATER_VER", mark("Firmware of the updater"), 8, "6.60", isRare = true), text("DRIVER_PATH", mark("Driver path"), 64, isRare = true), text("SAVEDATA_TITLE", mark("Save data title"), 128, isRare = true), long("SAVEDATA_DETAIL", mark("Save data details"), 1024),
            text("SAVEDATA_DIRECTORY", mark("Save data folder"), 64, isRare = true), data("SAVEDATA_FILE_LIST", mark("Save data files"), 3168), data("SAVEDATA_PARAMS", mark("Save data settings"), 128),
        ),
        ConsoleId.Vita to listOf(

            text("TITLE", mark("Title"), 128), text("STITLE", mark("Short title"), 52), text("TITLE_ID", mark("Title ID"), 12, "PCSB00001"), text("CONTENT_ID", mark("Content ID"), 48, "EP0001-PCSB00001_00-0000000000000000"), choice("CATEGORY", mark("Category"), appCategories, SfoType.Text, 4),
            text("VERSION", mark("Version"), 8, "01.00"), text("APP_VER", mark("App version"), 8, "01.00"), text("PSP2_DISP_VER", mark("Displayed firmware"), 8, "03.600"), version("PSP2_SYSTEM_VER", mark("Required firmware"), "03600000"), choice("PARENTAL_LEVEL", mark("Parental level"), levels),
            number("SAVEDATA_MAX_SIZE", mark("Maximum save data size (KB)"), isRare = false), text("INSTALL_DIR_ADDCONT", mark("Shares the add-ons of"), 12, "PCSB00001"), text("INSTALL_DIR_SAVEDATA", mark("Shares the save data of"), 12, "PCSB00001"),
            text("NP_COMMUNICATION_ID", mark("NP communication ID"), 16, "NPWR00001_00"), text("PUBTOOLINFO", mark("Tool information"), 512, "c_date=20140101"), flags("ATTRIBUTE", mark("Attributes")),
            choice("ATTRIBUTE2", mark("Memory"), listOf(SfoChoice("0", mark("amount of memory", "Standard")), SfoChoice("4", mark("29 MB more")), SfoChoice("8", mark("77 MB more")), SfoChoice("12", mark("109 MB more")))), number("ATTRIBUTE_MINOR", mark("More attributes")), flags("REGION_DENY", mark("Blocked regions"), isRare = true),
            number("GC_RO_SIZE", mark("Game card: size of the read-only part")), number("GC_RW_SIZE", mark("Game card: size of the writable part")), text("PARENT_DIRECTORY", mark("Folder"), 64, isRare = true), text("SUB_TITLE", mark("Subtitle"), 128, isRare = true), long("DETAIL", mark("Details"), 1024),
            data("ACCOUNT_ID", mark("Account ID"), 8), data("PARAMS", mark("Save data settings"), 1024),
        ),
    )

    /** The consoles that use PARAM.SFO. */
    val consoles: List<ConsoleId> = listOf(ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PSP, ConsoleId.Vita)

    /** The known parameters of a console in the order of a form. */
    fun of(console: ConsoleId): List<SfoKeyInfo> = known[console].orEmpty()

    /** The console the parameters belong to, or null when nothing tells it. */
    fun consoleOf(sfo: SfoFile): ConsoleId? {
        if (sfo.find("PS3_SYSTEM_VER") != null) return ConsoleId.PS3
        if (sfo.find("PSP2_SYSTEM_VER") != null || sfo.find("PSP2_DISP_VER") != null) return ConsoleId.Vita
        if (sfo.find("PSP_SYSTEM_VER") != null || sfo.find("DISC_ID") != null) return ConsoleId.PSP
        // Add-ons and themes of the PS4 have no SYSTEM_VER.
        if (sfo.find("SYSTEM_VER") != null || sfo.text("FORMAT") == "obs") return ConsoleId.PS4

        val id = sfo.text("TITLE_ID")
        val category = sfo.text("CATEGORY")
        if (id.startsWith("CUSA")) return ConsoleId.PS4
        if (id.startsWith("PCS")) return ConsoleId.Vita
        if (category != "MS" && ps3Categories.any { it.value == category }) return ConsoleId.PS3
        return if (pspCategories.any { it.value == category }) ConsoleId.PSP else null
    }

    /** What is known about a key. Without a console the first one that knows the key counts. */
    fun find(key: String, console: ConsoleId?): SfoKeyInfo? {
        val language = languageOf(key)
        if (language != null) return if (key.startsWith("STITLE")) text(key, t("Short title, {0}", language), 52, isRare = true) else text(key, t("Title, {0}", language), 128, isRare = true)
        return (if (console != null) of(console) else consoles.flatMap { of(it) }).firstOrNull { it.key == key }
    }

    /** Usual field size of a text in bytes, or null for unknown keys. */
    fun usualLength(key: String, console: ConsoleId?): Int? = find(key, console)?.takeIf { it.type != SfoType.Number }?.maxLength

    /** Language of a title such as TITLE_04, or null for other keys. */
    fun languageOf(key: String): String? {
        val number = if (key.startsWith("STITLE_")) key.substring(7) else if (key.startsWith("TITLE_")) key.substring(6) else ""
        if (number.length !in 1..2 || !number.all { it in '0'..'9' }) return null
        return languages.getOrNull(number.toInt())?.let { t(it) }
    }

    /** Key and name of every language. The PSP writes the numbers without a leading zero. */
    fun titleLanguages(console: ConsoleId, prefix: String = "TITLE"): List<SfoChoice> =
        languages.take(if (console == ConsoleId.PSP) 12 else languages.size).mapIndexed { i, name -> SfoChoice(prefix + "_" + if (console == ConsoleId.PSP) i.toString() else i.toString().padStart(2, '0'), name) }

    /** The switches of a number. On the PS3 their meaning depends on the category. */
    fun flagsOf(key: String, console: ConsoleId?, category: String): List<SfoFlag> = when {
        key == "RESOLUTION" -> resolutions
        key == "SOUND_FORMAT" -> soundFormats
        key == "REGION_DENY" -> deniedRegions
        key == "ATTRIBUTE" && console == ConsoleId.PS3 -> when (category) {
            "SD" -> listOf(SfoFlag(0x1, mark("Cannot be copied")))
            "TR", "VR", "DP", "XR", "AR" -> listOf(SfoFlag(0x1, mark("Folder is used")))
            "GD" -> ps3UpdateAttributes
            else -> ps3Attributes
        }
        key == "ATTRIBUTE" && console == ConsoleId.PS4 -> ps4Attributes
        key == "ATTRIBUTE2" && console == ConsoleId.PS4 -> ps4Attributes2
        key == "ATTRIBUTE" && console == ConsoleId.Vita -> vitaAttributes
        else -> emptyList()
    }

    /** The value in words: "Disc game", "720p, 1080p", "5.05". Numbers without known meaning are shown as they are. */
    fun describe(entry: SfoEntry, sfo: SfoFile): String {
        val console = sfo.console
        val info = find(entry.key, console)
        if (entry.isNumber && info?.display == SfoDisplay.Version) return versionText(entry.number)
        if (info?.display == SfoDisplay.Choice) info.choices.firstOrNull { it.value == entry.text }?.let { return it.label }
        if (entry.isNumber) flagsOf(entry.key, console, sfo.text("CATEGORY")).takeIf { it.isNotEmpty() }?.let { return describeFlags(entry.number, it) }
        if (entry.isData) return t(entry.length, "{0} byte of data", "{0} bytes of data", entry.length)
        return entry.text
    }

    fun describeFlags(value: Long, flags: List<SfoFlag>): String {
        if (value == 0L) return t("None")
        var rest = value
        val names = mutableListOf<String>()
        for (flag in flags) {
            if (value and flag.mask == 0L) continue
            if (!flag.isHelper) names += flag.label
            rest = rest and flag.mask.inv()
        }
        if (rest != 0L) names += "0x" + rest.toString(16).uppercase(Locale.ROOT)
        return Texts.listOf(names)
    }

    /** Name of a category such as "gd" or "HG", or the code itself when it is unknown. */
    fun categoryName(category: String, console: ConsoleId?): String {
        if (category.isEmpty()) return ""
        val list = if (console == ConsoleId.PSP) pspCategories + ps3Categories else ps3Categories + pspCategories + appCategories
        return list.firstOrNull { it.value == category }?.label ?: category
    }

    /** Lowest firmware as "4.60", or "" when the file names none. */
    fun firmware(sfo: SfoFile): String {
        sfo.number("SYSTEM_VER")?.let { return versionText(it) }
        sfo.number("PSP2_SYSTEM_VER")?.takeIf { it > 0 }?.let { return versionText(it) }
        val text = listOf("PS3_SYSTEM_VER", "PSP_SYSTEM_VER", "PSP2_DISP_VER").map { sfo.text(it) }.firstOrNull { it.isNotEmpty() } ?: return ""
        // Only digits and a point. An exponent in a damaged file would lead to a number with millions of digits.
        val version = text.takeIf { it.length <= 30 && it.all { c -> c in '0'..'9' || c == '.' } }?.toBigDecimalOrNull() ?: return ""
        return if (version > BigDecimal.ZERO) version.setScale(2, java.math.RoundingMode.HALF_UP).toPlainString() else ""
    }

    /** 0x05050000 becomes "5.05", 0x09508000 becomes "9.50". 0 becomes "Any". */
    fun versionText(value: Long): String = if (value == 0L) t("Any") else (value ushr 24).toString(16).uppercase(Locale.ROOT) + "." + ((value ushr 16) and 0xFF).toString(16).uppercase(Locale.ROOT).padStart(2, '0')

    /** Reads "5.05", "05050000" or "0x05050000". Null when it is no version. */
    fun parseVersion(text: String): Long? {
        var digits = text.trim()
        val parts = digits.split('.')
        if (digits.startsWith("0x", ignoreCase = true)) digits = digits.substring(2)
        else if (parts.size == 2 && parts[0].length in 1..2 && parts[1].length == 2) digits = parts[0].padStart(2, '0') + parts[1] + "0000"
        return if (digits.length in 1..8 && digits.all { it.digitToIntOrNull(16) != null && it.code < 128 }) digits.toLong(16) else null
    }

    private fun text(key: String, label: String, size: Int, example: String = "", isRare: Boolean = false) = SfoKeyInfo(key, label, SfoType.Text, size, SfoDisplay.Text, example = example, isRare = isRare)

    private fun long(key: String, label: String, size: Int) = SfoKeyInfo(key, label, SfoType.Text, size, SfoDisplay.LongText, isRare = true)

    private fun data(key: String, label: String, size: Int) = SfoKeyInfo(key, label, SfoType.TextUnterminated, size, SfoDisplay.Data, isRare = true)

    private fun number(key: String, label: String, isRare: Boolean = true) = SfoKeyInfo(key, label, SfoType.Number, 4, SfoDisplay.Number, isRare = isRare)

    private fun version(key: String, label: String, example: String, isRare: Boolean = false) = SfoKeyInfo(key, label, SfoType.Number, 4, SfoDisplay.Version, example = example, isRare = isRare)

    private fun flags(key: String, label: String, isRare: Boolean = false) = SfoKeyInfo(key, label, SfoType.Number, 4, SfoDisplay.Flags, isRare = isRare)

    private fun choice(key: String, label: String, choices: List<SfoChoice>, type: SfoType = SfoType.Number, size: Int = 4, isRare: Boolean = false) = SfoKeyInfo(key, label, type, size, SfoDisplay.Choice, choices, isRare = isRare)
}
