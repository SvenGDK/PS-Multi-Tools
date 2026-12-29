package com.psmultitools.core.payloads

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * A payload whose settings are written into its C source before it is built.
 * @property title Marked text.
 * @property sourcePath Source file in the repository.
 * @property workflow File name of the workflow in .github/workflows.
 * @property downloadName Name of the finished ZIP file.
 */
sealed class PayloadSource(val title: String, val sourcePath: String, val workflow: String, val downloadName: String) {
    /** Returns the source with the chosen settings. Settings of an earlier build are replaced. */
    abstract fun apply(source: String): String

    protected fun replace(source: String, pattern: Regex, value: String, what: String): String =
        if (pattern.containsMatchIn(source)) pattern.replace(source) { it.groupValues[1] + value + it.groupValues[2] } else throw missing(what)

    /** Puts one of several known lines in place of the one in the source. */
    protected fun choose(source: String, wanted: String, what: String, known: List<String>): String =
        source.replace(known.firstOrNull { it in source } ?: throw missing(what), wanted)

    private fun missing(what: String) = UserException(t("The source in the repository does not have the setting \"{0}\". It is not the version that this page knows.", what))
}

/**
 * PS5 SELF decrypter: dumps decrypted programs of the running game or of the system.
 * @param host Device that receives the messages, null to leave it as it is.
 * @param toUsb True for a USB drive, false for the internal storage.
 * @param withSystem Also the kernel files and the libraries of the system.
 */
class SelfDecrypterSource(private val host: String?, private val port: Int?, private val toUsb: Boolean, private val withSystem: Boolean) :
    PayloadSource(mark("PS5 SELF decrypter"), "PS5-SELF-Decrypter/source/main.c", "ps5_self_decrypter.yml", "ps5-self-decrypter-payload.zip") {
    override fun apply(source: String): String {
        var text = source
        if (host != null) text = replace(text, hostLine, "\"$host\"", "PC_IP")
        if (port != null) text = replace(text, portLine, port.toString(), "PC_PORT")
        text = choose(text, if (toUsb) USB else INTERNAL, t("dump folder"), listOf(INTERNAL, USB))

        val lineEnd = if ("\r\n" in text) "\r\n" else "\n"
        val lines = text.split(lineEnd).filterTo(ArrayList()) { it.trim() !in systemFolders }
        if (withSystem) {
            val at = lines.indexOfFirst { ANCHOR in it }
            if (at < 0) throw UserException(t("The source in the repository has no place for the system folders. It is not the version that this page knows."))
            lines.addAll(at + 1, systemFolders.map { "    $it" })
        }
        return lines.joinToString(lineEnd)
    }

    private companion object {
        const val ANCHOR = "SOCK_LOG(sock, \"[+] got auth manager: %lu\\n\", authmgr_handle);"
        const val INTERNAL = "dump(sock, authmgr_handle, &offsets, \"/data/dump\");"
        const val USB = "dump(sock, authmgr_handle, &offsets, \"/mnt/usb0/PS5\");"

        val systemFolders = listOf(
            "dump_queue_add_dir(sock, \"/\", 0);", "dump_queue_add_dir(sock, \"/system_ex/common_ex/lib\", 0);", "dump_queue_add_dir(sock, \"/system/common/lib\", 0);",
            "dump_queue_add_dir(sock, \"/system/priv/lib\", 0);", "dump_queue_add_dir(sock, \"/system/vsh\", 1);", "dump_queue_add_dir(sock, \"/system/sys\", 0);",
        )

        val hostLine = Regex("""^([ \t]*#define[ \t]+PC_IP[ \t]+)"[^"\r\n]*"()""", RegexOption.MULTILINE)
        val portLine = Regex("""^([ \t]*#define[ \t]+PC_PORT[ \t]+)\d+()""", RegexOption.MULTILINE)
    }
}

/** Where the title stands on the icon. */
enum class TitlePlace(private val text: String) {
    Bottom(mark("Bottom")),
    Top(mark("Top")),
    Left(mark("Left")),
    Right(mark("Right")),
    ;

    val label: String get() = t(text)
}

/** App titles: draws the name of each app on its icon. */
class AppTitleSource(private val fontSize: Int, private val place: TitlePlace) : PayloadSource(mark("App titles"), "app_title/main.c", "app_title.yml", "app_title_payload.zip") {
    override fun apply(source: String): String {
        var text = replace(source, fontLine, fontSize.toString(), t("font size"))
        text = choose(text, if (place == TitlePlace.Top) TOP else BOTTOM, t("text position"), listOf(BOTTOM, TOP))
        val call = when (place) {
            TitlePlace.Left -> LEFT
            TitlePlace.Right -> RIGHT
            else -> CENTER
        }
        return choose(text, call, t("text alignment"), listOf(CENTER, LEFT, RIGHT))
    }

    private companion object {
        const val BOTTOM = "int x = (w - total_w)/2, y = ascent + 10;"
        const val TOP = "int x = (w - total_w)/2, y = 10;"
        const val CENTER = "draw_text(img,w,h,e->d_name);"
        const val LEFT = "draw_text_left(img,w,h,e->d_name);"
        const val RIGHT = "draw_text_right(img,w,h,e->d_name);"

        val fontLine = Regex("""(float\s+scale\s*=\s*stbtt_ScaleForPixelHeight\(&fi,\s*)\d+(\s*\);)""")
    }
}
