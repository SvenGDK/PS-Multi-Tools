package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.ConsoleHttp
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.t
import java.io.IOException

/** Starts programs and titles on the console through the payload websrv, which listens on port 8080. */
object WebSrv {
    const val PORT = 8080

    /** Path of the page that starts homebrew and games. */
    const val START_PAGE = "/"

    /** Path of the page that shows the files of the PS5, read-only. */
    const val FILE_BROWSER = "/fs/"
    private const val CHECK_TIME = 4000

    /** Starts a homebrew with the same request as the page of websrv. A program with a picture ends the running game. */
    fun start(host: String, command: HomebrewCommand, operation: Operation, port: Int = PORT) =
        send(host, port, startPath(command), t("{0} could not be started. Check that the file is on the console and not already running.", RemotePath.nameOf(command.program)), operation)

    /** Starts a title that is registered on the console. */
    fun launch(host: String, titleId: String, operation: Operation, port: Int = PORT) =
        send(host, port, launchPath(titleId), t("The console could not start {0}. Check that it is installed.", titleId), operation)

    /** Address of a page for the web browser of this device. Fails with a message for the user when websrv does not answer. */
    fun pageAddress(host: String, path: String, port: Int = PORT): String {
        val name = host.trim()
        val isOpen = try {
            Connections.isOpen(Connections.resolve(name), port, CHECK_TIME)
        } catch (_: IOException) {
            false
        }
        if (!isOpen) throw noAnswer(name, port, null)
        return "http://$name:$port$path"
    }

    internal fun startPath(command: HomebrewCommand): String {
        val values = linkedMapOf("pipe" to "0", "daemon" to if (command.isBackground) "1" else "0", "path" to command.program)
        if (command.arguments.isNotEmpty()) values["args"] = command.arguments.joinToString(" ") { escape(it) }
        if (command.environment.isNotEmpty()) values["env"] = command.environment.entries.joinToString(" ") { escape("${it.key}=${it.value}") }
        command.folder?.let { values["cwd"] = it }
        return "/hbldr?" + values.entries.joinToString("&") { "${it.key}=${ConsoleHttp.encode(it.value)}" }
    }

    internal fun launchPath(titleId: String): String = "/launch?titleId=${ConsoleHttp.encode(titleId)}"

    /** The payload splits the arguments at spaces. A backslash keeps the next letter. */
    private fun escape(argument: String): String = argument.replace("\\", "\\\\").replace(" ", "\\ ")

    private fun send(host: String, port: Int, path: String, failure: String, operation: Operation) {
        val name = host.trim()
        if (!HostNames.isValid(name)) throw UserException(t("{0} is not a valid IP address.", name))
        val answer = try {
            ConsoleHttp.get(name, port, path, operation)
        } catch (error: IOException) {
            operation.throwIfCancelled()
            throw noAnswer(name, port, error)
        }
        if (answer.isSuccess) return
        throw UserException(
            when (answer.status) {
                503 -> failure
                404 -> t("The program that answers is not websrv, or its version is too old.")
                else -> t("websrv answered with error {0}.", answer.status)
            },
        )
    }

    private fun noAnswer(host: String, port: Int, reason: Exception?) = UserException(t("websrv does not answer at {0}:{1}. Send the websrv payload to the PS5 first.", host, port), reason)
}
