package org.dx340.remote.protocol

import java.io.ByteArrayInputStream
import java.security.cert.CertPathValidator
import java.security.cert.CertificateFactory
import java.security.cert.PKIXParameters
import java.security.cert.TrustAnchor
import java.security.cert.X509Certificate
import java.util.Base64
import java.util.Date
import javax.security.auth.x500.X500Principal

/** Exactly one locally pinned, self-signed P-256 authority and one direct client leaf.
 * The accepted profile has no network locations, intermediary issuers or alternate roots.
 * Offline revocation is local to Companion. Check the clock again on every use.
 */
object InstallationCertificates {
    const val MAX_BYTES = 4096
    private const val BASIC_CONSTRAINTS = "2.5.29.19"
    private const val KEY_USAGE = "2.5.29.15"
    private const val EXTENDED_KEY_USAGE = "2.5.29.37"
    private const val CLIENT_AUTH = "1.3.6.1.5.5.7.3.2"
    private const val ECDSA_SHA256 = "1.2.840.10045.4.3.2"
    private val issuerName = X500Principal("CN=DAP Remote Offline Authority")

    private fun certificate(der: ByteArray, authority: Boolean): X509Certificate {
        require(der.size in 1..MAX_BYTES)
        val input = ByteArrayInputStream(der)
        val cert = CertificateFactory.getInstance("X.509").generateCertificate(input) as X509Certificate
        require(input.available() == 0 && cert.encoded.contentEquals(der))
        require(cert.version == 3 && cert.serialNumber.signum() > 0 && cert.sigAlgOID == ECDSA_SHA256)
        require(cert.issuerX500Principal == issuerName && cert.notAfter.after(cert.notBefore))
        require(cert.criticalExtensionOIDs.orEmpty() == setOf(BASIC_CONSTRAINTS, KEY_USAGE))
        val other = cert.nonCriticalExtensionOIDs.orEmpty()
        require(other == if (authority) emptySet() else setOf(EXTENDED_KEY_USAGE))
        val usage = requireNotNull(cert.keyUsage)
        require(usage.indices.filter { usage[it] } == if (authority) listOf(5, 6) else listOf(0))
        AppAuthentication.publicKey(Base64.getEncoder().encodeToString(cert.publicKey.encoded))
        return cert
    }

    class Authority private constructor(private val root: X509Certificate) {
        val fingerprint = InstallationRequest.fingerprint(root.encoded)
        val displayID = InstallationRequest.displayID(root.encoded)
        val expiresAt = root.notAfter.time
        fun validAt(now: Long) = now in root.notBefore.time..expiresAt

        companion object {
            fun parse(der: ByteArray): Authority {
                val root = certificate(der, authority = true)
                require(root.subjectX500Principal == issuerName && root.basicConstraints == 0)
                root.verify(root.publicKey)
                return Authority(root)
            }
        }

        /** A valid signature from the authority alone cannot resurrect an old
         * grant. Import also requires this player's exact pending nonce and key. */
        fun verify(der: ByteArray, subject: String, pin: String, now: Long): Installation {
            require(validAt(now) && subject.matches(Regex("[0-9A-F]{64}")))
            val cert = certificate(der, authority = false)
            require(cert.subjectX500Principal == X500Principal("CN=$subject"))
            require(cert.basicConstraints == -1 && cert.extendedKeyUsage == listOf(CLIENT_AUTH))
            require(!cert.notBefore.before(root.notBefore) && !cert.notAfter.after(root.notAfter))
            require(cert.notAfter.time - cert.notBefore.time in 1..(1825L * 86_400_000 + 300_000))
            require(InstallationRequest.fingerprint(cert.publicKey.encoded) == pin)
            cert.checkValidity(Date(now))
            val chain = CertificateFactory.getInstance("X.509").generateCertPath(listOf(cert))
            val parameters = PKIXParameters(setOf(TrustAnchor(root, null))).apply {
                isRevocationEnabled = false // No CRL or OCSP. Local revocation drops the certificate and request.
                date = Date(now)
            }
            CertPathValidator.getInstance("PKIX").validate(chain, parameters)
            return Installation(pin, cert.notBefore.time, cert.notAfter.time)
        }
    }

    class Installation internal constructor(val pin: String, private val startsAt: Long, val expiresAt: Long) {
        fun validAt(now: Long) = now in startsAt..expiresAt
    }
}
