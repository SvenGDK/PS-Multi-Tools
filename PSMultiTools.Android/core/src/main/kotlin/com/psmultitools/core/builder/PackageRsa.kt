// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
package com.psmultitools.core.builder

import com.psmultitools.core.io.putU16be
import java.math.BigInteger
import java.security.KeyFactory
import java.security.Signature
import java.security.spec.PKCS8EncodedKeySpec
import java.security.spec.RSAPublicKeySpec
import javax.crypto.Cipher

/** Encrypts data with a public RSA key, which is given by its modulus. */
internal typealias Encrypt = (modulus: ByteArray, data: ByteArray) -> ByteArray

/** The published RSA keys for packages: public ones that encrypt the keys of a package, and the one that signs test licenses. */
internal object PackageRsa {
    /** Size of a key and of everything that is encrypted with it. */
    const val SIZE = 384

    /** Number of keys that a package gets from its content ID and its passcode. */
    const val PACKAGE_KEYS = 7

    /** The public keys one after the other: the ones for the keys of the package, and the one for the key of the image. */
    private val keys by lazy { load("package-keys.bin") }

    val image: ByteArray get() = key(PACKAGE_KEYS)

    /** The digest of the header is encrypted with one of the keys for the package, too. */
    val header: ByteArray get() = key(3)

    /** The public key for one of the keys of a package. */
    fun key(index: Int): ByteArray = keys.copyOfRange(index * SIZE, (index + 1) * SIZE)

    /** Encrypts data (PKCS #1 v1.5). A part of the padding is random, so two results are never the same. */
    fun encrypt(modulus: ByteArray, data: ByteArray): ByteArray = Cipher.getInstance("RSA/ECB/PKCS1Padding").run {
        init(Cipher.ENCRYPT_MODE, KeyFactory.getInstance("RSA").generatePublic(RSAPublicKeySpec(BigInteger(1, modulus), BigInteger.valueOf(65537))))
        doFinal(data)
    }

    /** The signature of a test license (RSA-2048, SHA-256). It is always the same for the same data. */
    fun signLicense(data: ByteArray, count: Int): ByteArray = Signature.getInstance("SHA256withRSA").run {
        initSign(KeyFactory.getInstance("RSA").generatePrivate(PKCS8EncodedKeySpec(wrap(load("license-key.bin")))))
        update(data, 0, count)
        sign()
    }

    /** Java reads a private key only with a frame that names its kind (PKCS #8). */
    private fun wrap(key: ByteArray): ByteArray {
        val frame = byteArrayOf(
            0x30, 0x82.toByte(), 0, 0, 0x02, 0x01, 0x00, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86.toByte(), 0x48, 0x86.toByte(), 0xF7.toByte(), 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00,
            0x04, 0x82.toByte(), 0, 0,
        )
        frame.putU16be(2, frame.size - 4 + key.size)
        frame.putU16be(frame.size - 2, key.size)
        return frame + key
    }

    private fun load(name: String): ByteArray = (PackageRsa::class.java.getResourceAsStream(name) ?: error("$name is missing.")).use { it.readBytes() }
}
