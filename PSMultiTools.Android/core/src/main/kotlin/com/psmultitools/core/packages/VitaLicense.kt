// The form of a zRIF and its dictionary come from pkg2zip (pkg2zip_zrif.c), https://github.com/lusid1/pkg2zip.
// It is in the public domain. The code in this file is new.
package com.psmultitools.core.packages

import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t
import java.util.Base64
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/**
 * License of a PS Vita game. A zRIF is its text form: the file work.bin, packed with zlib and written as Base64.
 * @property data Content of the license file.
 */
internal class VitaLicense private constructor(val data: ByteArray) {
    private val isForMobile: Boolean get() = data.size == MOBILE_SIZE

    /** The content ID of the game that the license belongs to. */
    val contentId: String get() = data.zeroTerminated(if (isForMobile) 0x50 else 0x10, 0x30, Charsets.US_ASCII)

    companion object {
        const val SIZE = 512

        /** Licenses of PlayStation Mobile games are larger. */
        const val MOBILE_SIZE = 1024

        /**
         * The frequent parts of a license. zlib can leave out what is in here. The checksum in the header of a zRIF belongs to this text,
         * and [Inflater.setDictionary] compares it.
         */
        internal val dictionary: ByteArray by lazy {
            val ids = listOf("00009" + "\u0000".repeat(11) + "000060000700008", "0000300004000050_00-ADDCONT00002-PCSG00000000001-PCSE000-PCSF000-PCSC000-PCSD000-PCSA000-PCSB000", "")
            ByteArray(880) + ids.joinToString("\u0000").toByteArray(Charsets.US_ASCII) + parseHex("010001000100" + "02EFCDAB8967452301")!!
        }

        /** Reads a zRIF. Spaces and line breaks come from copying and do not matter. */
        fun parse(text: String): VitaLicense {
            val packed = try {
                Base64.getDecoder().decode(text.filterNot { it.isWhitespace() }.trimEnd('='))
            } catch (error: IllegalArgumentException) {
                throw wrongText(error)
            }
            val inflater = Inflater()
            try {
                inflater.setInput(packed)
                val data = ByteArray(MOBILE_SIZE + 1)
                var size = 0
                while (size < data.size) {
                    val count = inflater.inflate(data, size, data.size - size)
                    if (count > 0) size += count
                    else if (inflater.needsDictionary()) inflater.setDictionary(dictionary)
                    else break
                }
                if (!inflater.finished() || (size != SIZE && size != MOBILE_SIZE)) throw wrongText()
                return VitaLicense(data.copyOf(size))
            } catch (error: DataFormatException) {
                throw wrongText(error)
            } catch (error: IllegalArgumentException) {
                // The license needs another dictionary.
                throw wrongText(error)
            } finally {
                inflater.end()
            }
        }

        private fun wrongText(cause: Throwable? = null) = UserException(t("This is not a complete zRIF key. Copy the whole text and paste it again."), cause)
    }
}
