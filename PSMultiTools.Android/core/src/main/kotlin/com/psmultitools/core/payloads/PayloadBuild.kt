package com.psmultitools.core.payloads

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asLong
import com.psmultitools.core.io.asText
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.write
import com.psmultitools.core.net.Web
import com.psmultitools.core.net.WebAnswer
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URI
import java.net.URLEncoder
import java.util.Base64

/**
 * A repository on GitHub that builds payloads with GitHub Actions.
 * @property name Owner and name, for example "someone/ps5-payloads".
 * @property token Access token of the user with the rights for contents and actions. It is only sent to GitHub, never written or shown.
 */
class PayloadRepository(val name: String, val branch: String, internal val token: String) {
    /** Hides the token when the repository is written somewhere by mistake. */
    override fun toString(): String = "$name ($branch)"

    companion object {
        private val pattern = Regex("""(?:https?://(?:www\.)?github\.com/)?([A-Za-z0-9][A-Za-z0-9-]{0,38})/([A-Za-z0-9._-]{1,100}?)(?:\.git)?/?""")

        /** Accepts "owner/name" and the address of the repository. Null when the text is neither. */
        fun parseName(text: String): String? = pattern.matchEntire(text.trim())?.let { "${it.groupValues[1]}/${it.groupValues[2]}" }
    }
}

/** The build failed. The log is on GitHub. */
class PayloadBuildException(message: String, val logAddress: String) : UserException(message)

/**
 * Builds a payload in a repository: writes the settings into the source, starts the workflow, waits for the end and downloads the result.
 * The file slot.txt in the repository tells other users that a build is running. Repositories without this file work as well.
 * @param pause Milliseconds between two questions for the state.
 * @param limit A build that takes longer is given up. In milliseconds.
 */
class PayloadBuild(private val repository: PayloadRepository, server: String = "https://api.github.com/", private val pause: Long = 8_000, private val limit: Long = 30 * 60_000) {
    private class Run(val id: Long, val address: String)

    private class SourceFile(val text: String, val sha: String)

    private val root = "${server}repos/${repository.name}/"
    private val authority = URI(server).authority

    /** Failed questions in a row while the build runs. */
    private var failures = 0

    /** Returns the downloaded ZIP file. An existing file with this name is replaced. */
    fun run(payload: PayloadSource, folder: StorageFolder, name: String, operation: Operation): StorageFile = try {
        build(payload, folder, name, operation)
    } catch (error: SocketTimeoutException) {
        throw UserException(t("GitHub does not answer. Check the internet connection."), error)
    }

    private fun build(payload: PayloadSource, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        operation.begin(t("Checking the repository"))
        val branch = encode(repository.branch)
        val workflow = "actions/workflows/${payload.workflow}"
        val running = get("$workflow/runs?branch=$branch&status=in_progress&per_page=1", operation, ".github/workflows/${payload.workflow}")
        val slot = readFile(SLOT_FILE, operation)
        if (runs(running).isNotEmpty() || (slot?.text?.trim() == "reserved" && runs(get("actions/runs?branch=$branch&status=in_progress&per_page=1", operation)).isNotEmpty())) {
            throw UserException(t("A payload is being built in this repository. Try again in a few minutes."))
        }

        if (slot != null) writeFile(SLOT_FILE, "reserved", slot.sha, operation)
        try {
            operation.begin(t("Writing the settings"))
            val source = readFile(payload.sourcePath, operation) ?: throw UserException(t("The file {0} does not exist in {1}, branch {2}.", payload.sourcePath, repository.name, repository.branch))
            val changed = payload.apply(source.text)
            if (changed == source.text) {
                operation.log(t("The source already has these settings."))
            } else {
                writeFile(payload.sourcePath, changed, source.sha, operation)
                operation.log(t("{0} was changed.", payload.sourcePath))
            }
            val run = start(workflow, branch, operation)
            await(run, operation)
            return download(run, folder, name, operation)
        } finally {
            if (slot != null) freeSlot()
        }
    }

    /** Starts the workflow and finds the run that belongs to this start. */
    private fun start(workflow: String, branch: String, operation: Operation): Run {
        operation.begin(t("Starting the build"))
        val list = "$workflow/runs?branch=$branch&event=workflow_dispatch&per_page=30"
        val before = runs(get(list, operation)).mapTo(HashSet()) { it.id }
        send("POST", "$workflow/dispatches", operation, JsonObject(mapOf("ref" to JsonPrimitive(repository.branch)))) { check(it, t("The build could not be started.")) }
        repeat(15) { round ->
            operation.sleep(if (round == 0) pause / 4 else pause)
            // The newest run comes first. The oldest new one belongs to this start.
            val run = ask(list, operation)?.let(::runs)?.lastOrNull { it.id !in before } ?: return@repeat
            operation.log(t("Build {0} has started. {1}", run.id.toString(), run.address))
            return run
        }
        throw UserException(t("GitHub did not start the build. Check that GitHub Actions is enabled in the repository."))
    }

    private fun await(run: Run, operation: Operation) {
        operation.begin(t("Building the payload"))
        val end = System.nanoTime() + limit * 1_000_000
        while (System.nanoTime() < end) {
            val state = ask("actions/runs/${run.id}", operation)
            if (state?.get("status").asText() == "completed") {
                val conclusion = state?.get("conclusion").asText().orEmpty()
                if (conclusion != "success") throw PayloadBuildException(t("The build on GitHub ended with \"{0}\". Its log shows the reason.", conclusion), run.address)
                return
            }
            operation.sleep(pause)
        }
        throw PayloadBuildException(t("The build is still not finished after {0} minutes.", limit / 60_000), run.address)
    }

    /** Asks for something while the build runs. Null after a failure, because the build goes on while this device changes its network or GitHub has a short disturbance. */
    private fun ask(path: String, operation: Operation): JsonObject? = try {
        get(path, operation).also { failures = 0 }
    } catch (error: Exception) {
        val isShort = error is IOException || error is UserException && error.cause is HttpStatusException
        if (!isShort || ++failures >= MOST_FAILURES) throw error
        null
    }

    private fun download(run: Run, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        operation.begin(t("Downloading the payload"))
        val artifact = (get("actions/runs/${run.id}/artifacts", operation)["artifacts"] as? JsonArray)?.firstOrNull() as? JsonObject
            ?: throw UserException(t("The build is finished, but it has no payload to download."))
        return send("GET", "actions/artifacts/${artifact["id"].asLong()}/zip", operation) { answer ->
            check(answer, t("The payload could not be downloaded."))
            folder.write(name) { output ->
                val stream = answer.stream()
                val buffer = ByteArray(1 shl 16)
                var done = 0L
                while (true) {
                    val read = stream.read(buffer)
                    if (read < 0) break
                    output.write(buffer, 0, read)
                    done += read
                    operation.report(done, answer.length, ByteSize.format(done))
                }
            }
        }
    }

    /** Also after a cancelled build, so it does not belong to the job. */
    private fun freeSlot() = quietly {
        val operation = Operation()
        readFile(SLOT_FILE, operation)?.let { writeFile(SLOT_FILE, "free", it.sha, operation) }
    }

    /** Null when the file does not exist. */
    private fun readFile(path: String, operation: Operation): SourceFile? = send("GET", "contents/$path?ref=${encode(repository.branch)}", operation) { answer ->
        if (answer.status == HttpURLConnection.HTTP_NOT_FOUND) return@send null
        check(answer, t("{0} could not be read.", path))
        val file = parse(answer)
        val content = try {
            Base64.getMimeDecoder().decode(file["content"].asText().orEmpty())
        } catch (error: IllegalArgumentException) {
            throw UserException(t("GitHub sent an answer that cannot be read."), error)
        }
        SourceFile(content.toString(Charsets.UTF_8), file["sha"].asText().orEmpty())
    }

    private fun writeFile(path: String, text: String, sha: String, operation: Operation) {
        val body = mapOf("message" to "Update using PS Multi Tools", "content" to Base64.getEncoder().encodeToString(text.toByteArray()), "sha" to sha, "branch" to repository.branch)
        send("PUT", "contents/$path", operation, JsonObject(body.mapValues { JsonPrimitive(it.value) })) { check(it, t("{0} could not be changed.", path)) }
    }

    /** @param file The file that is missing when GitHub does not find the address. */
    private fun get(path: String, operation: Operation, file: String? = null): JsonObject = send("GET", path, operation) { answer ->
        if (answer.status == HttpURLConnection.HTTP_NOT_FOUND && file != null) {
            throw UserException(t("The repository {0} or its file {1} does not exist, or the token has no access to it.", repository.name, file))
        }
        check(answer, t("The request to GitHub failed."))
        parse(answer)
    }

    /** Sends a request and reads its answer. Cancelling the job also ends a connection that hangs. */
    private fun <T> send(method: String, path: String, operation: Operation, body: JsonObject? = null, read: (WebAnswer) -> T): T {
        val answer = Web.open(root + path, operation, method) { connection ->
            connection.setRequestProperty("Accept", "application/vnd.github+json")
            connection.setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
            // Downloads lead to another server. The access token must not get there.
            if (connection.url.authority == authority) connection.setRequestProperty("Authorization", "Bearer ${repository.token}")
            if (body != null) {
                val data = body.toString().toByteArray()
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json")
                connection.setFixedLengthStreamingMode(data.size)
                connection.outputStream.use { it.write(data) }
            }
        }
        return operation.guard(answer, read)
    }

    /** Turns error codes into messages. The answers of GitHub never contain the token. */
    private fun check(answer: WebAnswer, what: String) {
        if (answer.status in 200..299) return
        // Not every error has a text.
        val reason = runCatching { parse(answer)["message"].asText() }.getOrNull()
        throw UserException(
            when (answer.status) {
                HttpURLConnection.HTTP_UNAUTHORIZED -> t("GitHub refused the access token. It is wrong or has expired.")
                HttpURLConnection.HTTP_FORBIDDEN -> Texts.sentences(what, t("The access token needs the rights to read and write contents and actions of {0}.", repository.name), reason)
                HttpURLConnection.HTTP_CONFLICT -> Texts.sentences(what, t("Another change was made at the same time. Try again."))
                else -> Texts.sentences(what, t("GitHub answered with error {0}.", answer.status), reason)
            },
            // From 500 on the fault is at the server.
            if (answer.status >= 500) HttpStatusException(answer.status) else null,
        )
    }

    private fun parse(answer: WebAnswer): JsonObject {
        val text = answer.stream().use { it.readBytes() }.toString(Charsets.UTF_8)
        if (text.isBlank()) throw UserException(t("GitHub sent an empty answer."))
        return try {
            Json.parseToJsonElement(text) as? JsonObject
        } catch (error: SerializationException) {
            throw UserException(t("GitHub sent an answer that cannot be read."), error)
        } ?: throw UserException(t("GitHub sent an answer that cannot be read."))
    }

    private fun runs(answer: JsonObject): List<Run> =
        (answer["workflow_runs"] as? JsonArray).orEmpty().filterIsInstance<JsonObject>().map { Run(it["id"].asLong() ?: 0, it["html_url"].asText().orEmpty()) }

    private fun encode(value: String): String = URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    private companion object {
        const val SLOT_FILE = "slot.txt"
        const val MOST_FAILURES = 10
    }
}
