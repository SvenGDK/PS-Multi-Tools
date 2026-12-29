// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.aesCbc
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.sha256

/**
 * Makes the license of a fake-signed package: license.dat and license.info in sce_sys. Without them the console shows a lock on the application and does not
 * start it. The publishing tools make the same files.
 *
 *     license.dat   1,024 bytes (big-endian)
 *       0x000  "RIF", version 1 at 0x04, 0xFFFF at 0x06, "QPaC" at 0x14, end of the license at 0x18, content ID at 0x20
 *       0x050  type 0x200 (test license), 0x10, content type, kind (3 = full, 2 = upgradable, 1 = demo, 0 = add-on)
 *       0x060  1
 *       0x260  first half of the SHA-256 of the content ID with 48 bytes
 *       0x270  144 bytes, encrypted with AES-128-CBC. The value at 0x260 is the start vector:
 *                the second half of the hash, 80 bytes 0, 16 bytes 0, the entitlement key, 16 bytes 0
 *       0x300  signature over everything in front of it (RSA-2048, SHA-256)
 *     license.info  512 bytes: content ID, entitlement key at 0x30, content type at 0x44, 1 at 0x4C
 *
 * kstuff accepts a license when its type is 0x200 and both halves of the hash are right.
 */
internal object LicenseFiles {
    private const val LICENSE_SIZE = 0x400
    private const val INFO_SIZE = 0x200
    private const val ID_SIZE = 0x30
    private const val HALF_HASH = 16
    private const val HASH_PLACE = 0x260
    private const val SECRET_PLACE = 0x270
    private const val SECRET_SIZE = 0x90
    private const val KEY_IN_SECRET = 0x70
    private const val SIGNATURE_PLACE = 0x300

    /** The key of all test licenses. */
    private val secretKey = parseHex("96C2268D69261C8B1E3B6BFF2FE04E12")!!

    /**
     * Makes license.dat.
     * @param drmType applicationDrmType in param.json. Only applications have it.
     * @param entitlementKey The key of an add-on with 16 bytes, or null.
     */
    fun createLicense(contentId: String, isAddOn: Boolean, drmType: String, entitlementKey: ByteArray?): ByteArray {
        val id = contentId.toByteArray(Charsets.US_ASCII).copyOf(ID_SIZE)
        val hash = sha256(id)
        val secret = ByteArray(SECRET_SIZE)
        hash.copyInto(secret, 0, HALF_HASH)
        entitlementKey?.copyInto(secret, KEY_IN_SECRET)

        val license = ByteArray(LICENSE_SIZE)
        "RIF".toByteArray(Charsets.US_ASCII).copyInto(license)
        license.putU16be(0x04, 1)
        license.putU16be(0x06, 0xFFFF)
        "QPaC".toByteArray(Charsets.US_ASCII).copyInto(license, 0x14)
        license.putI64be(0x18, Long.MAX_VALUE) // no end
        id.copyInto(license, 0x20)
        license.putU16be(0x50, 0x200)
        license.putU16be(0x52, 0x10)
        license.putU16be(0x54, contentTypeOf(isAddOn))
        license.putU16be(0x56, if (isAddOn) 0 else kindOf(drmType))
        license.putI64be(0x60, 1)
        hash.copyInto(license, HASH_PLACE, 0, HALF_HASH)
        aesCbc(secretKey, hash.copyOf(HALF_HASH), secret, decrypt = false).copyInto(license, SECRET_PLACE)
        PackageRsa.signLicense(license, SIGNATURE_PLACE).copyInto(license, SIGNATURE_PLACE)
        return license
    }

    /** Makes license.info. */
    fun createInfo(contentId: String, isAddOn: Boolean, entitlementKey: ByteArray?): ByteArray {
        val info = ByteArray(INFO_SIZE)
        contentId.toByteArray(Charsets.US_ASCII).copyInto(info)
        entitlementKey?.copyInto(info, ID_SIZE)
        info.putI32be(0x44, contentTypeOf(isAddOn))
        info.putI32be(0x4C, 1)
        return info
    }

    /** The number of the kind of a package. */
    fun contentTypeOf(isAddOn: Boolean) = if (isAddOn) 0x21 else 0x20

    private fun kindOf(drmType: String) = when (drmType.lowercase()) {
        "demo" -> 1
        "upgradable" -> 2
        else -> 3
    }
}
