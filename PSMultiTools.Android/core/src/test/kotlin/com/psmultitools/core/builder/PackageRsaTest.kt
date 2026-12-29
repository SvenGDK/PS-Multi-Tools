package com.psmultitools.core.builder

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import java.math.BigInteger
import java.security.KeyPairGenerator
import java.security.interfaces.RSAPublicKey
import javax.crypto.Cipher

class PackageRsaTest {
    @Test
    fun `only the private key can read encrypted data`() {
        val pair = KeyPairGenerator.getInstance("RSA").apply { initialize(PackageRsa.SIZE * 8) }.generateKeyPair()
        val modulus = (pair.public as RSAPublicKey).modulus.toByteArray().takeLast(PackageRsa.SIZE).toByteArray()
        val data = Samples.random(32)
        val encrypted = PackageRsa.encrypt(modulus, data)
        assertEquals(PackageRsa.SIZE, encrypted.size)
        assertArrayEquals(data, Cipher.getInstance("RSA/ECB/PKCS1Padding").run { init(Cipher.DECRYPT_MODE, pair.private); doFinal(encrypted) })
        assertFalse("The padding is random.", encrypted.contentEquals(PackageRsa.encrypt(modulus, data)))
    }

    @Test
    fun `all public keys are complete`() {
        val keys = List(PackageRsa.PACKAGE_KEYS) { PackageRsa.key(it) } + PackageRsa.image
        for (key in keys) assertEquals(PackageRsa.SIZE * 8, BigInteger(1, key).bitLength())
        assertEquals(keys.size, keys.map { BigInteger(1, it) }.toSet().size)
    }
}
