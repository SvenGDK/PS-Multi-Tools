package com.psmultitools.core.net

import java.io.ByteArrayOutputStream
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.security.spec.ECGenParameterSpec
import java.time.ZoneOffset
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext

/** A certificate that a test server signs itself. Each one gets a new key, so no secret is part of the source code. */
internal class TestCertificate(name: String, days: LongRange = -1L..1L, private val keys: KeyPair = newKeys()) {
    val certificate: X509Certificate

    init {
        val algorithm = der(0x30, der(0x06, ECDSA_WITH_SHA256))
        val owner = der(0x30, der(0x31, der(0x30, der(0x06, COMMON_NAME), der(0x0C, name.toByteArray()))))
        val names = der(0x30, der(0x30, der(0x06, OTHER_NAMES), der(0x04, der(0x30, der(0x82, name.toByteArray())))))
        val content = der(0x30, der(0xA0, der(0x02, byteArrayOf(2))), der(0x02, byteArrayOf(1)), algorithm, owner, der(0x30, timeIn(days.first), timeIn(days.last)), owner, keys.public.encoded, der(0xA3, names))
        val signature = Signature.getInstance("SHA256withECDSA").run {
            initSign(keys.private)
            update(content)
            sign()
        }
        certificate = CertificateFactory.getInstance("X.509").generateCertificate(der(0x30, content, algorithm, der(0x03, byteArrayOf(0), signature)).inputStream()) as X509Certificate
    }

    /** Settings for a server that uses this certificate. */
    fun context(): SSLContext {
        val store = KeyStore.getInstance("PKCS12").apply { load(null, null) }
        store.setKeyEntry("server", keys.private, charArrayOf(), arrayOf(certificate))
        val managers = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply { init(store, charArrayOf()) }.keyManagers
        return SSLContext.getInstance("TLS").apply { init(managers, null, null) }
    }

    companion object {
        private val ECDSA_WITH_SHA256 = byteArrayOf(0x2A, 0x86.toByte(), 0x48, 0xCE.toByte(), 0x3D, 0x04, 0x03, 0x02)
        private val COMMON_NAME = byteArrayOf(0x55, 0x04, 0x03)
        private val OTHER_NAMES = byteArrayOf(0x55, 0x1D, 0x11)

        fun newKeys(): KeyPair = KeyPairGenerator.getInstance("EC").run {
            initialize(ECGenParameterSpec("secp256r1"))
            generateKeyPair()
        }

        private fun timeIn(days: Long): ByteArray = der(0x18, ZonedDateTime.now(ZoneOffset.UTC).plusDays(days).format(DateTimeFormatter.ofPattern("yyyyMMddHHmmss'Z'")).toByteArray())

        /** One element of the binary form of certificates: kind, length and content. */
        private fun der(kind: Int, vararg parts: ByteArray): ByteArray {
            val length = parts.sumOf { it.size }
            val result = ByteArrayOutputStream()
            result.write(kind)
            if (length >= 256) result.write(byteArrayOf(0x82.toByte(), (length shr 8).toByte(), length.toByte())) else if (length >= 128) result.write(byteArrayOf(0x81.toByte(), length.toByte())) else result.write(length)
            parts.forEach { result.write(it) }
            return result.toByteArray()
        }
    }
}
