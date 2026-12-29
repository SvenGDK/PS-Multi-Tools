package com.psmultitools.core.io

import com.psmultitools.core.text.t
import java.io.EOFException
import java.io.FileNotFoundException
import java.io.IOException
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLException

/** An error whose message is written for the user and can be shown as it is. */
open class UserException(message: String, cause: Throwable? = null) : Exception(message, cause)

/** The data of a file does not fit its format. The message is written for the user. */
class FormatException(message: String, cause: Throwable? = null) : UserException(message, cause)

/** The server answered with an error code. */
class HttpStatusException(val status: Int) : IOException("HTTP $status")

/** Text for the user: the own message of a [UserException], a readable text for common system errors. */
fun describe(error: Throwable): String = when (error) {
    is UserException -> error.message.orEmpty()
    is HttpStatusException -> t("The server answered with error {0}.", error.status)
    is FileNotFoundException -> t("A file does not exist.")
    is EOFException -> t("The file ends too early. It is damaged or incomplete.")
    is SecurityException -> t("Access denied. Check the write protection and your permissions for this file or folder.")
    is UnknownHostException, is SSLException -> t("The server cannot be reached. Check the internet connection.")
    is SocketTimeoutException -> t("No answer in time.")
    is ConnectException, is NoRouteToHostException, is SocketException -> t("No connection. Check the IP address, the port and that the service is running.")
    is IOException -> if (isDiskFull(error)) t("The drive is full.") else error.message ?: error.javaClass.simpleName
    is OutOfMemoryError -> t("This device does not have enough free memory for this file.")
    else -> error.message ?: error.javaClass.simpleName
}

private fun isDiskFull(error: Throwable): Boolean = generateSequence(error) { it.cause }.take(5).any { it.message?.contains("ENOSPC") == true || it.message?.contains("No space left") == true }

/** Runs a block whose failure does not matter, such as closing something that is broken already. */
inline fun quietly(block: () -> Unit) {
    try {
        block()
    } catch (_: Exception) {
        // Nothing to save here.
    }
}
