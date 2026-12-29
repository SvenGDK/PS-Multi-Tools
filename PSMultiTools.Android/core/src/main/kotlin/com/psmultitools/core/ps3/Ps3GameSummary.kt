package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.formats.SfoKeys
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.walk
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * What a page shows about a chosen game before it works with it.
 * @property title Title of the game, or the name of the file.
 * @property titleId Title ID such as BLES01234, or "".
 * @property firmware Lowest firmware as "4.40", or "".
 * @property size Size of the image or folder.
 * @property isEncrypted State of a disc image, null when it is not known.
 * @property cover ICON0.PNG, or null.
 */
class Ps3GameSummary(val title: String, val titleId: String, val firmware: String, val size: Long, val isEncrypted: Boolean?, val cover: ByteArray?) {
    /** Second line on the page: "BLES01234, 7.98 GB, needs firmware 4.40, encrypted". */
    val description: String
        get() = Texts.listOf(
            listOf(
                titleId, ByteSize.format(size), if (firmware.isNotEmpty()) t("needs firmware {0}", firmware) else "",
                when (isEncrypted) {
                    true -> t("encrypted")
                    false -> t("decrypted")
                    null -> ""
                },
            ),
        )

    companion object {
        private const val MAX_COVER = 8 shl 20

        /**
         * Reads a disc image, the first part of a split image or a game folder. Null when it is no PS3 disc.
         * @param near The files next to an image. Only a split image needs them.
         * @param operation Stops the reading of a large folder when it is cancelled.
         */
        fun read(entry: StorageEntry, near: Neighbours = Neighbours.None, operation: Operation? = null): Ps3GameSummary? = when (entry) {
            is StorageFolder -> if (Ps3GameFolder.isGame(entry)) readFolder(entry, operation) else null
            is StorageFile -> Ps3Iso.open(entry, near).use { iso ->
                if (iso.isPs3) create(iso.readTitle(), iso.readSfo(), iso.data.size, iso.isEncrypted, iso.readIcon(), entry.name) else null
            }
        }

        private fun readFolder(folder: StorageFolder, operation: Operation?): Ps3GameSummary {
            val size = folder.walk(operation).sumOf { (_, entry) -> (entry as? StorageFile)?.size ?: 0 }
            val icon = folder.fileAt("PS3_GAME/ICON0.PNG")?.takeIf { it.size <= MAX_COVER }
            return create(Ps3GameFolder.readTitle(folder), Ps3GameFolder.readSfo(folder), size, null, icon?.open()?.use { it.readAll() }, folder.name)
        }

        private fun create(title: String, sfo: SfoFile?, size: Long, isEncrypted: Boolean?, cover: ByteArray?, name: String) =
            Ps3GameSummary(title.ifEmpty { name }, sfo?.text("TITLE_ID").orEmpty(), sfo?.let { SfoKeys.firmware(it) }.orEmpty(), size, isEncrypted, cover)
    }
}
