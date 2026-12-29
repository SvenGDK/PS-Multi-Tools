package com.psmultitools.core.packages

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.t
import java.io.Closeable

/** Closes the source when the block fails, so nobody has to know how far the opening of a file came. */
internal inline fun <C : Closeable, R> C.closeOnError(block: (C) -> R): R {
    try {
        return block(this)
    } catch (error: Throwable) {
        quietly { close() }
        throw error
    }
}

/** Writes a file whose path comes from a package. A damaged path without any name is refused like one that leaves the folder. */
internal fun FolderWriter.writeInside(path: String, block: (TargetStream) -> Unit) {
    if (FileNames.partsInside(path).isEmpty()) throw UserException(t("The entry \"{0}\" points outside of the target folder.", path))
    write(path, block)
}
