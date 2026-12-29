package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import java.io.IOException
import java.net.HttpURLConnection
import java.security.KeyStore
import java.security.cert.CertPathValidatorException
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.atomic.AtomicReference
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLPeerUnverifiedException
import javax.net.ssl.SSLSession
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

/**
 * One server whose certificate the system does not trust, for example because it has expired. The user has to agree for exactly this server first.
 * After that [accept] lets connections to it through, but only while it has the public key from the time of the question, so nobody can take its place.
 * All other servers, also after a redirection, are checked as usual.
 */
class UntrustedHost private constructor(
    /** Name of the server in lower case. */
    val host: String,
    certificate: X509Certificate,
) {
    private val key: ByteArray = certificate.publicKey.encoded

    /** SHA-256 value of the certificate, written like in a browser. */
    val fingerprint: String = sha256(certificate.encoded).toHex().chunked(2).joinToString(":")

    // Connections are kept for the next request together with their factory, so it has to be the same object each time.
    private val factory: SSLSocketFactory by lazy {
        factoryOf { chain, check -> if (!isKnown(chain.firstOrNull())) check() }
    }

    private val names = HostnameVerifier { name, session -> hasRightName(name, session) || isKnown(certificateOf(session)) }

    /** Prepares a connection. It does nothing for other servers, so it can be used for every step of a redirection. */
    fun accept(connection: HttpURLConnection) {
        if (connection !is HttpsURLConnection || !connection.url.host.equals(host, ignoreCase = true)) return
        connection.sslSocketFactory = factory
        connection.hostnameVerifier = names
    }

    private fun isKnown(certificate: X509Certificate?): Boolean = certificate != null && certificate.publicKey.encoded.contentEquals(key)

    companion object {
        private val system: X509TrustManager by lazy {
            val factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
            factory.init(null as KeyStore?)
            factory.trustManagers.filterIsInstance<X509TrustManager>().first()
        }

        /** True when a request failed because of the certificate of the server. */
        fun isCertificateProblem(error: Throwable): Boolean =
            generateSequence(error) { it.cause }.take(10).any { it is CertificateException || it is CertPathValidatorException || it is SSLPeerUnverifiedException || it.message?.startsWith("HTTPS hostname wrong") == true }

        /**
         * Looks which server of an address has a certificate that the system does not trust. The connection ends before anything is sent to this server.
         * @return null when the certificates of all servers are fine. Other errors are passed on.
         */
        fun find(url: String, operation: Operation? = null): UntrustedHost? {
            val found = AtomicReference<UntrustedHost?>()
            val answer = try {
                Web.open(url, operation) { connection ->
                    connection.setRequestProperty("Range", "bytes=0-0")
                    if (connection is HttpsURLConnection) watch(connection, found)
                }
            } catch (error: IOException) {
                operation?.throwIfCancelled()
                return found.get() ?: throw error
            }
            answer.close()
            return null
        }

        /** Remembers the certificate when the usual check refuses it. The connection fails all the same. */
        private fun watch(connection: HttpsURLConnection, found: AtomicReference<UntrustedHost?>) {
            val host = connection.url.host.lowercase()
            connection.sslSocketFactory = factoryOf { chain, check ->
                try {
                    check()
                } catch (error: CertificateException) {
                    chain.firstOrNull()?.let { found.set(UntrustedHost(host, it)) }
                    throw error
                }
            }
            connection.hostnameVerifier = HostnameVerifier { name, session ->
                hasRightName(name, session).also { isRight -> if (!isRight) certificateOf(session)?.let { found.set(UntrustedHost(host, it)) } }
            }
        }

        // Android asks for every connection, Java only when its own check of the name has failed. In that case this one fails, too.
        private fun hasRightName(name: String, session: SSLSession): Boolean = HttpsURLConnection.getDefaultHostnameVerifier().verify(name, session)

        private fun certificateOf(session: SSLSession): X509Certificate? = try {
            session.peerCertificates.firstOrNull() as? X509Certificate
        } catch (_: SSLPeerUnverifiedException) {
            null
        }

        /** @param check Gets the certificates of the server and the check of the system. It throws a [CertificateException] to refuse them. */
        private fun factoryOf(check: (chain: List<X509Certificate>, systemCheck: () -> Unit) -> Unit): SSLSocketFactory {
            val manager = object : X509TrustManager {
                override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) = check(chain.asList()) { system.checkServerTrusted(chain, authType) }

                override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) = system.checkClientTrusted(chain, authType)

                override fun getAcceptedIssuers(): Array<X509Certificate> = system.acceptedIssuers
            }
            return SSLContext.getInstance("TLS").apply { init(null, arrayOf(manager), null) }.socketFactory
        }
    }
}
