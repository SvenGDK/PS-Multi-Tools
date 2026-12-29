package com.psmultitools.core.install

import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asLong
import com.psmultitools.core.io.long
import com.psmultitools.core.io.text
import com.psmultitools.core.net.ConsoleHttp
import com.psmultitools.core.net.connect
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.SocketTimeoutException

/** The console opens the package before it answers, which can take a while. */
private const val ANSWER_TIME = 120_000

/** Direct Package Installer V2 of etaHEN: a web form. */
class EtaHenInstaller(private val host: String, private val port: Int) : PackageInstaller {
    override fun install(request: InstallRequest, operation: Operation): InstallTask? {
        operation.begin(t("Asking the console to install the package"))
        val answer = try {
            ConsoleHttp.send(host, port, "POST", "/upload", operation, formBody(request.url), "multipart/form-data; boundary=\"$BOUNDARY\"", answerTime = ANSWER_TIME).text.trim()
        } catch (error: SocketTimeoutException) {
            throw UserException(t("etaHEN did not answer in time. Look at the download list of the console."), error)
        } catch (error: IOException) {
            throw UserException(t("No connection to {0}:{1}. Turn on the Direct Package Installer V2 in the etaHEN toolbox under Services.", host.trim(), port), error)
        }
        operation.log("etaHEN: $answer")
        if ("SUCCESS:" in answer) return null
        throw UserException(if (answer.isEmpty()) t("The console did not install the package and gave no reason.") else t("The console did not install the package. etaHEN: {0}", answer.take(300)))
    }

    companion object {
        private const val BOUNDARY = "----DirectPackageInstallerBoundary"

        /** etaHEN takes the address from the field "url", the empty field "file" belongs to its form. */
        internal fun formBody(url: String): ByteArray = (
            "--$BOUNDARY\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\"; filename*=utf-8''%22%22\r\n\r\n\r\n" +
                "--$BOUNDARY\r\nContent-Disposition: form-data; name=\"url\"\r\n\r\n$url\r\n--$BOUNDARY--\r\n"
            ).toByteArray()
    }
}

/** Direct Package Installer of etaHEN, version 1: a JSON message of at most 1024 bytes. */
class EtaHenMessageInstaller(private val host: String, private val port: Int) : PackageInstaller {
    override fun install(request: InstallRequest, operation: Operation): InstallTask? {
        operation.begin(t("Asking the console to install the package"))
        val message = "{\"url\":${JsonText.quote(request.url)}}".toByteArray()
        if (message.size > 1000) throw UserException(t("The address is too long for version 1 of the installer. Use version 2."))
        val answer = exchange(host, port, message, operation, { "}" in it }) {
            UserException(t("No connection to {0}:{1}. Turn on the Direct Package Installer in the etaHEN toolbox under Services.", host.trim(), port), it)
        }
        operation.log("etaHEN: $answer")
        val code = JsonText.objectOf(answer)?.get("res").asLong()?.toInt()
        if (code == 0) return null
        if (code != null) throw InstallErrors.failure(code)
        throw UserException(if (answer.isEmpty()) t("etaHEN closed the connection without an answer. Look at the messages on the console.") else t("etaHEN sent an unknown answer: {0}", answer.take(300)))
    }
}

/** The package installer of ezRemote: the address as text, the answer is a number. */
class EzRemoteInstaller(private val host: String, private val port: Int) : PackageInstaller {
    override fun install(request: InstallRequest, operation: Operation): InstallTask? {
        operation.begin(t("Asking the console to install the package"))
        val answer = exchange(host, port, request.url.toByteArray(), operation, { false }) {
            UserException(t("No connection to {0}:{1}. Start the package installer of ezRemote on the PS5.", host.trim(), port), it)
        }
        operation.log("ezRemote: $answer")
        val code = Regex("-?\\d+").find(answer)?.value?.toLongOrNull()?.toInt()
        if (code == 0) return null
        if (code != null) throw InstallErrors.failure(code)
        throw UserException(if (answer.isEmpty()) t("The console closed the connection without an answer. Look at its messages.") else t("The console sent an unknown answer: {0}", answer.take(300)))
    }
}

/** The receiver of the project pkg-sender, a payload for the PS5. */
class ReceiverInstaller(private val host: String, private val port: Int) : PackageInstaller {
    override fun install(request: InstallRequest, operation: Operation): InstallTask? {
        operation.begin(t("Asking the console to install the package"))
        val icon = request.iconUrl?.let { ",\"icon_url\":${JsonText.quote(it)}" }.orEmpty()
        val answer = try {
            ConsoleHttp.postJson(host, port, "/api/install", "{\"type\":\"direct\",\"packages\":[${JsonText.quote(request.url.replace("%", "%25"))}],\"name\":${JsonText.quote(request.name.take(100))}$icon}", operation, ANSWER_TIME).text
        } catch (error: SocketTimeoutException) {
            throw UserException(t("The receiver on the PS5 did not answer in time. Look at the messages on the console."), error)
        } catch (error: IOException) {
            throw UserException(t("No connection to {0}:{1}. Start pkg-receiver.elf on the PS5.", host.trim(), port), error)
        }
        operation.log("pkg-sender: ${answer.trim()}")
        val values = JsonText.objectOf(answer) ?: throw UserException(t("The console sent an unknown answer: {0}", answer.trim().take(200)))
        if (values.text("status") != "success") {
            values.long("error_code")?.let { throw InstallErrors.failure(it.toInt()) }
            val reason = values.text("error")
            throw UserException(if (reason.isEmpty()) t("The console did not install the package and gave no reason.") else t("The console did not install the package. Its reason: {0}", reason))
        }
        checkResult(operation)
        return null
    }

    /** The receiver accepts the job first and starts the installation afterwards. Its result follows within a few seconds. */
    private fun checkResult(operation: Operation) {
        repeat(20) {
            operation.sleep(500)
            val state = try {
                JsonText.objectOf(ConsoleHttp.get(host, port, "/api/version", operation, answerTime = 5000).text)
            } catch (_: IOException) {
                null
            }
            // Older versions do not report a result.
            val code = state?.long("last_install_rc")?.toInt() ?: return
            if (code == 0) return
            if (code != RUNNING && code != NOTHING_YET) throw InstallErrors.failure(code)
        }
    }

    private companion object {
        const val RUNNING = -998
        const val NOTHING_YET = -999
    }
}

/** Sends a message over a plain connection and reads until the service closes it or [isComplete] is satisfied. */
private fun exchange(host: String, port: Int, message: ByteArray, operation: Operation, isComplete: (String) -> Boolean, noService: (IOException) -> UserException): String {
    val socket = try {
        operation.connect(host, port)
    } catch (error: IOException) {
        operation.throwIfCancelled()
        throw noService(error)
    }
    return operation.guard(socket) {
        val answer = ByteArrayOutputStream()
        try {
            socket.getOutputStream().write(message)
            operation.log(t("Sent: {0}", Counts.bytes(message.size.toLong())))
            socket.soTimeout = ANSWER_TIME
            val buffer = ByteArray(1024)
            while (answer.size() < 4096 && !isComplete(answer.toString("UTF-8"))) {
                val read = socket.getInputStream().read(buffer)
                if (read < 0) break
                answer.write(buffer, 0, read)
            }
        } catch (error: IOException) {
            operation.throwIfCancelled()
            if (answer.size() == 0) throw UserException(t("The console did not answer. Look at its messages."), error)
        }
        answer.toString("UTF-8").trim('\u0000', ' ', '\r', '\n')
    }
}
