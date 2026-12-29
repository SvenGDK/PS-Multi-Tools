package com.psmultitools.core.usb

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * A USB stick, or a card in a card reader.
 * @property unit Number of the slot in a card reader, otherwise 0.
 * @property name Maker and model, for example "SanDisk Ultra".
 * @property isRemovable False for hard disks and SSDs at a USB port.
 * @property volumes IDs of the file systems on it. The addresses of files that Android gives to apps start with them.
 */
data class UsbDrive(
    val unit: Int,
    val name: String,
    val serial: String,
    val size: Long,
    val blockSize: Int,
    val isRemovable: Boolean = true,
    val isWriteProtected: Boolean = false,
    val volumes: List<String> = emptyList(),
) {
    /** For the question and the log: "SanDisk Ultra, 28.7 GB". */
    val description: String get() = Texts.listOf(listOf(name, ByteSize.format(size)))

    /** True when the file system with this ID is on the drive. */
    fun holds(volume: String?): Boolean = volume != null && volumes.any { it.equals(volume, ignoreCase = true) }

    companion object {
        /** Joins the names that a device gives for its maker and itself. Empty when it gives none. */
        fun nameOf(maker: String?, model: String?): String {
            val first = clean(maker)
            val second = clean(model)
            // Many devices repeat the maker in the name of the model.
            return if (second.startsWith(first, ignoreCase = true)) second else "$first $second".trim()
        }

        /** Cheap devices fill their names with spaces and other signs. */
        fun clean(text: String?): String = text.orEmpty().map { if (it.isISOControl() || it.isWhitespace() || it == '\uFFFD') ' ' else it }.joinToString("").trim().replace(Regex(" {2,}"), " ")
    }
}

/** The drive gives back other data than it got, or it ends before the size that it names. */
internal class WrongContentException(position: Long) : UserException(
    t("The drive does not hold what was written. The first wrong byte is at {0}. The drive is damaged or its real size is smaller than it says.", Texts.number(position)),
)
