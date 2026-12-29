package com.psmultitools.app.shell

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.vector.ImageVector
import com.psmultitools.app.AppHost
import com.psmultitools.core.io.Operation
import com.psmultitools.core.text.t
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.Closeable

/** An entry of a list to choose from. */
class DialogChoice<T>(val value: T, val title: String, val text: String = "", val icon: (() -> ImageVector)? = null)

/** A question to the user that is open. */
sealed class DialogRequest(val title: String) {
    internal val answer = CompletableDeferred<Any?>()

    fun close(value: Any?) {
        answer.complete(value)
    }

    class Confirm(title: String, val text: String, val action: String, val isDangerous: Boolean, val cancel: String?) : DialogRequest(title)

    class Prompt(title: String, val text: String, val label: String, val value: String, val action: String, val check: (String) -> String?) : DialogRequest(title)

    class Choose(title: String, val text: String, val choices: List<DialogChoice<*>>) : DialogRequest(title)
}

/** Asks questions and waits for the answer. The app shows one dialog at a time. */
class Dialogs {
    private val queue = Mutex()

    var current by mutableStateOf<DialogRequest?>(null)
        private set

    suspend fun message(title: String, text: String) {
        ask(DialogRequest.Confirm(title, text, t("OK"), isDangerous = false, cancel = null))
    }

    /** @param action Text of the button that says what happens, for example "Delete". */
    suspend fun confirm(title: String, text: String, action: String, isDangerous: Boolean = false): Boolean =
        ask(DialogRequest.Confirm(title, text, action, isDangerous, t("Cancel"))) == true

    /** Asks for a text. Null when the user cancels. [check] returns the error of a wrong text. */
    suspend fun prompt(title: String, label: String, value: String = "", action: String, text: String = "", check: (String) -> String? = { null }): String? =
        ask(DialogRequest.Prompt(title, text, label, value, action, check)) as String?

    /** Lets the user choose from a list. Null when the user cancels. */
    suspend fun <T : Any> choose(title: String, choices: List<DialogChoice<T>>, text: String = ""): T? {
        val chosen = ask(DialogRequest.Choose(title, text, choices)) as DialogChoice<*>?
        return choices.firstOrNull { it === chosen }?.value
    }

    /** Asks from a worker thread and waits for the answer. The question disappears when the user cancels the job. */
    fun <T> ask(operation: Operation, question: suspend Dialogs.() -> T): T {
        val answer = AppHost.scope.async { question() }
        return operation.watch(Closeable { answer.cancel() }) { runBlocking { answer.await() } }
    }

    private suspend fun ask(request: DialogRequest): Any? = queue.withLock {
        current = request
        try {
            request.answer.await()
        } finally {
            current = null
        }
    }
}
