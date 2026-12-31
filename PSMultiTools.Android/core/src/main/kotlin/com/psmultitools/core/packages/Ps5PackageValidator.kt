// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.aesCbc
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.u16be
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Checks the headers of a package, its param.json and its license. Signatures are not checked, because kstuff does not look at them. */
internal object Ps5PackageValidator {
    /** The passcode of all fake-signed packages. */
    private const val PASSCODE = "00000000000000000000000000000000"

    /** The key of all test licenses. */
    private val LICENSE_KEY = parseHex("96C2268D69261C8B1E3B6BFF2FE04E12")!!
    private const val LICENSE_SIZE = 0x400
    private const val CONTENT_ID_LENGTH = 36

    /** @param expectedContentId The content ID that the package must have, or "" for any. */
    fun validate(source: RandomSource, container: Ps5Container, expectedContentId: String): List<CheckLine> {
        val lines = checkHeaders(container, expectedContentId)
        return if (container.isComplete) lines + checkFiles(source, container) else lines
    }

    private fun checkHeaders(container: Ps5Container, expectedContentId: String): List<CheckLine> {
        val lines = mutableListOf<CheckLine>()
        val first = container.first
        if (first == null) {
            lines += wrong(t(mark("LibProsperoPkg", "Complete package")), t(mark("LibProsperoPkg", "This is only the container of a package. A console cannot install it.")))
        } else {
            val signature = hex(first.signedByte.toLong(), 2)
            lines += when {
                container.isComplete && first.isOfficial ->
                    right(t(mark("LibProsperoPkg", "Complete package")), t(mark("LibProsperoPkg", "The package is complete and signed for the store (0x{0})."), signature))
                container.isComplete -> right(t(mark("LibProsperoPkg", "Complete package")), t(mark("LibProsperoPkg", "The package is complete and signed for debugging (0x{0})."), signature))
                container.length <= container.offset -> wrong(
                    t(mark("LibProsperoPkg", "Complete package")),
                    t(mark("LibProsperoPkg", "The file ends in front of its container. It is not complete, or it is the first part of a split package.")),
                )
                else -> wrong(
                    t(mark("LibProsperoPkg", "Complete package")),
                    t(mark("LibProsperoPkg", "The file is not complete. It has {0} of at least {1} bytes."), Texts.number(container.length), Texts.number(container.end)),
                )
            }
            lines += check(
                t(mark("LibProsperoPkg", "Format version")), first.formatVersion == Ps5FirstBlock.REQUIRED_VERSION, CheckState.Wrong,
                t(mark("LibProsperoPkg", "Version {0}. The console needs version {1}."), first.formatVersion, Ps5FirstBlock.REQUIRED_VERSION),
            )
            lines += check(
                t(mark("LibProsperoPkg", "Place of the image")), first.imageOffset == Ps5FirstBlock.SIZE.toLong(), CheckState.Warning,
                t(mark("LibProsperoPkg", "0x{0}. Other packages have it at 0x{1}."), hex(first.imageOffset), hex(Ps5FirstBlock.SIZE.toLong())),
            )
            lines += check(t(mark("LibProsperoPkg", "Image")), first.imageSize > 0, CheckState.Wrong, t(mark("LibProsperoPkg", "{0} bytes."), Texts.number(first.imageSize)))
            // Packages of the store have keys that the console gets with the license.
            if (!first.isOfficial) {
                lines += check(
                    t(mark("LibProsperoPkg", "Fake-signed image")), container.hasPlainImage, CheckState.Warning,
                    if (container.hasPlainImage) t(mark("LibProsperoPkg", "The image is not encrypted, so kstuff can read it."))
                    else t(mark("LibProsperoPkg", "The image is encrypted. kstuff refuses the package. Only a console for developers can install it.")),
                )
            }
        }

        val header = container.header
        if (header == null) {
            lines += wrong(t(mark("LibProsperoPkg", "Container")), t(mark("LibProsperoPkg", "The container of the package cannot be read.")))
            return lines
        }
        lines += right(t(mark("LibProsperoPkg", "Container")), t(mark("LibProsperoPkg", "{0} entries."), container.entries.size))
        val hasKey = container.find(EntryNames.IMAGE_KEY) != null
        lines += check(
            t(mark("LibProsperoPkg", "Image key")), hasKey, CheckState.Wrong,
            if (hasKey) t(mark("LibProsperoPkg", "The container has the key of the image.")) else t(mark("LibProsperoPkg", "The key of the image is missing.")),
        )
        val contentId = header.contentId
        lines += when {
            contentId.isEmpty() -> wrong(t(mark("LibProsperoPkg", "Content ID")), t(mark("LibProsperoPkg", "The package has no content ID.")))
            // It ends at the first NUL character, so a damaged one is too short.
            contentId.length != CONTENT_ID_LENGTH -> wrong(t(mark("LibProsperoPkg", "Content ID")), t("The content ID {0} has {1} instead of 36 characters.", contentId, contentId.length))
            expectedContentId.isEmpty() || contentId == expectedContentId -> right(t(mark("LibProsperoPkg", "Content ID")), contentId)
            else -> wrong(t(mark("LibProsperoPkg", "Content ID")), t(mark("LibProsperoPkg", "The package has {0} instead of {1}."), contentId, expectedContentId))
        }
        lines += right(
            t(mark("LibProsperoPkg", "Content")),
            t(
                mark("LibProsperoPkg", "Title ID {0}, license type 0x{1}, content type 0x{2}, flags 0x{3}, update: {4}."),
                titleIdOf(contentId), hex(header.drmType), hex(header.contentType), hex(header.contentFlags, 8), container.patchKind.name,
            ),
        )
        return lines
    }

    /** The files that a console reads before it installs a package. */
    private fun checkFiles(source: RandomSource, container: Ps5Container): List<CheckLine> {
        val header = container.header ?: return emptyList()
        val lines = mutableListOf(checkParam(source, container, header.contentId))

        // kstuff only reads licenses that were made for it. All other packages need the license of the store.
        if (!container.hasPlainImage) return lines
        val name = t(mark("LibProsperoPkg", "License"))
        val entry = container.find(EntryNames.LICENSE_DAT)
        val license = entry?.let { container.read(source, it, PASSCODE) }
        lines += when {
            entry == null && header.drmType == 0L -> right(name, t(mark("LibProsperoPkg", "The package needs no license.")))
            entry == null -> wrong(name, t(mark("LibProsperoPkg", "The license is missing.")))
            license == null -> CheckLine(CheckState.Unknown, name, t(mark("LibProsperoPkg", "The license is encrypted with a passcode that is not known.")))
            else -> when (val problem = problemOfLicense(license)) {
                null -> right(name, t(mark("LibProsperoPkg", "kstuff accepts the license.")))
                else -> wrong(name, t(mark("LibProsperoPkg", "kstuff refuses the license. {0}"), problem))
            }
        }
        return lines
    }

    private fun checkParam(source: RandomSource, container: Ps5Container, contentId: String): CheckLine {
        val name = "param.json"
        val entry = container.find(EntryNames.PARAM_JSON) ?: return wrong(name, t(mark("LibProsperoPkg", "The package has no param.json.")))
        val text = String(container.read(source, entry) ?: ByteArray(0), Charsets.UTF_8)
        val values = try {
            JsonText.parse(text) as? JsonObject
        } catch (error: SerializationException) {
            return wrong(name, t(mark("LibProsperoPkg", "sce_sys/param.json cannot be read. {0}"), error.message.orEmpty().lineSequence().first()))
        }
        if (values.isNullOrEmpty()) return wrong(name, t(mark("LibProsperoPkg", "sce_sys/param.json has no values.")))
        val id = (values["contentId"] as? JsonPrimitive)?.takeIf { it.isString }?.content.orEmpty()
        return when {
            id == contentId -> right(name, t(mark("LibProsperoPkg", "It has the content ID of the package.")))
            id.isEmpty() -> CheckLine(CheckState.Warning, name, t(mark("LibProsperoPkg", "It has no content ID.")))
            else -> CheckLine(CheckState.Warning, name, t(mark("LibProsperoPkg", "It has another content ID: {0}."), id))
        }
    }

    /**
     * Checks a license the way kstuff does it: its type is 0x200, and the two halves of the SHA-256 of the content ID are right. The second half is
     * encrypted. The license of a store fails, because only the console can read it. Null when nothing is wrong.
     */
    internal fun problemOfLicense(license: ByteArray): String? {
        if (license.size < LICENSE_SIZE || !license.hasAt(0, "RIF\u0000")) return t(mark("LibProsperoPkg", "This is not a license."))
        val hash = sha256(license.copyOfRange(0x20, 0x50))
        val firstHalf = hash.copyOf(16)
        if (license.u16be(0x50) != 0x200 || !license.hasAt(0x260, firstHalf)) return t(mark("LibProsperoPkg", "This is not a test license."))
        val secret = aesCbc(LICENSE_KEY, firstHalf, license.copyOfRange(0x270, 0x300), decrypt = true)
        return if (secret.hasAt(0, hash.copyOfRange(16, 32))) null else t(mark("LibProsperoPkg", "The encrypted part of the license does not belong to its content ID."))
    }

    /** Title ID between the first "-" and the next "_" of a content ID. */
    private fun titleIdOf(contentId: String): String = contentId.substringAfter('-', "").substringBefore('_')

    private fun hex(value: Long, digits: Int = 1): String = value.toULong().toString(16).uppercase().padStart(digits, '0')

    private fun right(name: String, text: String) = CheckLine(CheckState.Right, name, text)

    private fun wrong(name: String, text: String) = CheckLine(CheckState.Wrong, name, text)

    private fun check(name: String, isRight: Boolean, otherwise: CheckState, text: String) = CheckLine(if (isRight) CheckState.Right else otherwise, name, text)
}
