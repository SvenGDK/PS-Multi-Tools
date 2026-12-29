package com.psmultitools.core.discs

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t

/** Adds the ESR patch to PS2 DVD images and removes it, with suggested names, checks and the result in words. */
object EsrJobs {
    /** The state of an image for the page. */
    fun label(state: EsrState): String = when {
        state.isPatched -> t("Patched for ESR")
        state.isAreaFree -> t("Not patched")
        else -> t("Not patched. The sectors for the patch contain data.")
    }

    /** Suggested name for a changed copy. */
    fun copyName(source: String, isAdding: Boolean): String = FileNames.stem(source) + if (isAdding) " (ESR).iso" else " (original).iso"

    /**
     * Checks an image right before the work starts. Stops when it has the wanted state already.
     * @return Warning that the user has to confirm, or null. The title for it is "The image has data where the patch goes".
     */
    fun warning(file: StorageFile, isAdding: Boolean): String? {
        val state = EsrPatch.check(file)
        if (state.isPatched == isAdding) throw UserException(if (isAdding) t("This image is already patched.") else t("This image is not patched."))
        if (state.isAreaFree) return null
        return t("The patch replaces data in the sectors 14, 15 and 128 to 139 of this image. It can be removed later, but this data stays lost. Keep a copy of the original.")
    }

    /** Changes the file itself. */
    fun change(file: StorageFile, isAdding: Boolean, operation: Operation): JobOutcome {
        operation.begin(if (isAdding) t("Adding the patch") else t("Removing the patch"))
        if (isAdding) EsrPatch.apply(file) else EsrPatch.remove(file)
        return outcome(file, isAdding)
    }

    /** Writes a changed copy and keeps the original. */
    fun copy(file: StorageFile, isAdding: Boolean, folder: StorageFolder, name: String, operation: Operation): JobOutcome {
        if (folder.wouldReplace(name, listOf(file))) throw UserException(t("The copy needs a different name or folder than the original."))
        return outcome(EsrPatch.copy(file, folder, name, isAdding, operation), isAdding)
    }

    private fun outcome(file: StorageFile, isAdding: Boolean): JobOutcome =
        JobOutcome(if (isAdding) t("{0} was patched. Burn it to a DVD and start it with ESR.", file.name) else t("The patch was removed from {0}.", file.name), listOf(file))
}
