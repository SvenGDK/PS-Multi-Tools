package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.packages.Ps5ImageContent

/** Shows the package check the files in the image of a fake-signed package. */
class Ps5ProgramReader private constructor(private val image: Ps5Image) : Ps5ImageContent {
    override val paths: List<String> = image.files.map { it.path }

    override fun readStart(path: String, count: Int): ByteArray = image.readStart(path, count)

    override fun close() = image.close()

    companion object {
        /** The image of a fake-signed package has no encryption, so any passcode opens it. */
        private val NO_PASSCODE = "0".repeat(PackageKeys.PASSCODE_LENGTH)

        fun open(file: StorageFile, operation: Operation, neighbours: StorageFolder? = null): Ps5ProgramReader = Ps5ProgramReader(Ps5Image.open(file, NO_PASSCODE, operation, neighbours))
    }
}
