package com.psmultitools.core.ps5

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.net.FtpFailure
import com.psmultitools.core.net.FtpFolderResult
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** What a copy from the console has saved. */
data class DumpResult(val files: Int = 0, val bytes: Long = 0, val skipped: Int = 0, val failures: List<FtpFailure> = emptyList(), val notes: List<String> = emptyList()) {
    operator fun plus(more: FtpFolderResult): DumpResult = copy(files = files + more.files, bytes = bytes + more.bytes, skipped = skipped + more.skipped, failures = failures + more.failures)

    fun withNote(note: String): DumpResult = copy(notes = notes + note)

    /** The result in words for the page. */
    fun toOutcome(): Outcome {
        val texts = mutableListOf(t(files, "{0} file was copied ({1}).", "{0} files were copied ({1}).", files, ByteSize.format(bytes)))
        if (skipped > 0) texts += t(skipped, "{0} file was already complete.", "{0} files were already complete.", skipped)
        if (failures.isNotEmpty()) {
            val names = Texts.firstOf(failures.map { RemotePath.nameOf(it.path) })
            texts += t(failures.size, "{0} file could not be copied: {1}. The log shows the reason.", "{0} files could not be copied: {1}. The log shows the reasons.", failures.size, names)
        }
        val state = if (failures.isEmpty() && notes.isEmpty()) OutcomeState.Good else OutcomeState.Warning
        return Outcome(Texts.sentences(*(texts + notes).toTypedArray()), state)
    }
}
