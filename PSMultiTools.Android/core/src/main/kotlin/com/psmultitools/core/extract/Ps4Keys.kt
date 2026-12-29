// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t

/**
 * The keys of a PS4 package: from its passcode, or from the package itself when it is a fake package.
 * @param wanted The passcode from the user, or nothing for fake packages. A wrong one is an error.
 */
internal class Ps4Keys(private val file: RandomSource, private val container: Ps4Container, wanted: String?) {
    /** The package has a check value for each of its seven keys, and behind them the keys themselves in encrypted form. */
    private val table: ByteArray? = container.find(PackageEntry.KEYS)?.takeIf { it.fitsInto(file) && it.size in TABLE_SIZE..MOST_TABLE_BYTES }?.read(file)

    /** The key for encrypted metadata, as the publishing tools get it from the package. */
    private val stored: ByteArray? by lazy { table?.let { PackageKeys.decryptRsa(it.copyOfRange(METADATA_KEY, METADATA_KEY + RsaKey.SIZE), RsaKey.METADATA) } }

    private val passcode: String?

    /** The key of the image. */
    val image: ByteArray

    init {
        if (!wanted.isNullOrBlank()) {
            passcode = wanted.trim()
            if (passcode.length != PackageKeys.PASSCODE_LENGTH) {
                throw UserException(t("The passcode needs {0} characters, but this one has {1}.", PackageKeys.PASSCODE_LENGTH, passcode.length))
            }
            if (!isPasscode(passcode)) throw UserException(t("The passcode does not belong to this package."))
        } else {
            // Nearly all fake packages use 32 zeros. The others hold their key in a form that the keys of the publishing tools open.
            passcode = "0".repeat(PackageKeys.PASSCODE_LENGTH).takeIf { isPasscode(it) }
        }
        image = if (passcode != null) fromPasscode(passcode, PackageKeys.IMAGE)
        else findImageKey() ?: throw UserException(t("This is not a fake package. It can only be extracted with its passcode."))
    }

    /** The key for an encrypted entry, or null when it is not known. */
    fun of(entry: PackageEntry): ByteArray? = if (passcode != null) fromPasscode(passcode, entry.keyIndex) else stored.takeIf { entry.keyIndex == PackageKeys.METADATA }

    private fun fromPasscode(passcode: String, number: Int): ByteArray = PackageKeys.fromPasscode(container.contentId, passcode, number, PackageKeys.SHA256)

    private fun isPasscode(value: String): Boolean = container.contentId.length == PackageKeys.CONTENT_ID_LENGTH && isKey(fromPasscode(value, 0), 0)

    private fun isKey(key: ByteArray, number: Int): Boolean {
        val at = CHECK_VALUES + number * CHECK_VALUE_SIZE
        return table != null && PackageKeys.checkValue(key, PackageKeys.SHA256).contentEquals(table.copyOfRange(at, at + CHECK_VALUE_SIZE))
    }

    private fun findImageKey(): ByteArray? {
        val entry = container.find(PackageEntry.IMAGE_KEY)?.takeIf { it.size == RsaKey.SIZE.toLong() && it.fitsInto(file) } ?: return null
        val key = PackageKeys.decryptRsa(entry.read(file, stored ?: return null), RsaKey.FAKE)
        return key?.takeIf { it.size == CHECK_VALUE_SIZE && isKey(it, PackageKeys.IMAGE) }
    }

    private companion object {
        const val CHECK_VALUE_SIZE = 32

        /** The first value belongs to the content ID. */
        const val CHECK_VALUES = 32
        const val STORED_KEYS = CHECK_VALUES + 7 * CHECK_VALUE_SIZE
        const val METADATA_KEY = STORED_KEYS + PackageKeys.METADATA * RsaKey.SIZE
        const val TABLE_SIZE = STORED_KEYS + 7L * RsaKey.SIZE
        const val MOST_TABLE_BYTES = 1L shl 20
    }
}
