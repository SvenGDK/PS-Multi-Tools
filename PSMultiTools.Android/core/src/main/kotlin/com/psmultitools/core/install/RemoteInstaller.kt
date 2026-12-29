package com.psmultitools.core.install

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.long
import com.psmultitools.core.io.text
import com.psmultitools.core.net.ConsoleHttp
import com.psmultitools.core.net.HttpAnswer
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonObject
import java.io.IOException
import java.net.SocketTimeoutException

/** Remote Package Installer, an app of the PS4. It takes addresses, registers downloads and reports their progress. */
class RemoteInstaller(private val host: String, private val port: Int) : PackageInstaller {
    override fun install(request: InstallRequest, operation: Operation): InstallTask? = install(listOf(request.url), operation)

    /** Installs a package that is one file or several parts in the right order. */
    fun install(addresses: List<String>, operation: Operation): InstallTask? {
        operation.begin(t("Asking the console to install the package"))
        // The app decodes the address once.
        val list = addresses.joinToString(",") { JsonText.quote(it.replace("%", "%25")) }
        val answer = call("/api/install", "{\"type\":\"direct\",\"packages\":[$list]}", operation, ANSWER_TIME)
        val task = answer.long("task_id") ?: return null
        // This number is the only sign that the console has the same package already.
        if (task < 0) throw UserException(t("The console has this package already."))
        return Task(task)
    }

    /** True when the console has an app with this title ID. */
    fun isInstalled(titleId: String, operation: Operation): Boolean = call("/api/is_exists", "{\"title_id\":${JsonText.quote(titleId)}}", operation).text("exists") == "true"

    /** Deletes a game with its data on the console. */
    fun uninstall(titleId: String, operation: Operation) {
        call("/api/uninstall_game", "{\"title_id\":${JsonText.quote(titleId)}}", operation, ANSWER_TIME)
    }

    private inner class Task(private val id: Long) : InstallTask {
        override fun read(operation: Operation): TaskState {
            val state = call("/api/get_task_progress", body(), operation)
            val total = state.long("length_total") ?: 0
            val done = state.long("transferred_total") ?: 0
            return TaskState(done, total, state.long("rest_sec_total") ?: 0, total in 1..done, (state.long("error") ?: 0).toInt())
        }

        override fun pause(operation: Operation) {
            call("/api/pause_task", body(), operation)
        }

        override fun resume(operation: Operation) {
            call("/api/resume_task", body(), operation)
        }

        override fun remove(operation: Operation) {
            call("/api/stop_task", body(), operation)
            call("/api/unregister_task", body(), operation)
        }

        private fun body() = "{\"task_id\":$id}"
    }

    private fun call(path: String, json: String, operation: Operation, answerTime: Int = 30_000): JsonObject {
        val answer = try {
            ConsoleHttp.postJson(host, port, path, json, operation, answerTime)
        } catch (error: SocketTimeoutException) {
            throw UserException(t("The app on the PS4 did not answer in time. Look at the messages on the console."), error)
        } catch (error: IOException) {
            throw UserException(t("No connection to {0}:{1}. Open the app Remote Package Installer on the PS4 and keep it open.", host.trim(), port), error)
        }
        if (path != "/api/get_task_progress") operation.log("${InstallerKind.RemoteInstaller.label}: ${answer.text.trim()}")
        return check(answer)
    }

    private fun check(answer: HttpAnswer): JsonObject {
        val values = JsonText.objectOf(answer.text) ?: throw UserException(t("The console sent an unknown answer: {0}", answer.text.trim().take(200)))
        if (values.text("status") == "success") return values
        values.long("error_code")?.let { throw InstallErrors.failure(it.toInt()) }
        val reason = values.text("error")
        throw UserException(if (reason.isEmpty()) t("The console did not install the package and gave no reason.") else t("The console did not install the package. Its reason: {0}", reason))
    }

    companion object {
        /** The app opens the package before it answers, which can take a while. */
        private const val ANSWER_TIME = 120_000

        /** Port of newer versions that can run next to another installer. */
        const val SECOND_PORT = 12801
    }
}
