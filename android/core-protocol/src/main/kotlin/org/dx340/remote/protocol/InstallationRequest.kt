package org.dx340.remote.protocol

import java.security.MessageDigest
import java.security.PrivateKey
import java.security.PublicKey
import java.security.Signature
import java.util.Base64

/**
 * Public, proof-of-possession request for an installation certificate. This
 * signature has its own domain. A DAS1 command is never a certificate request.
 */
class InstallationRequest private constructor(
    val appKey: String,
    val challenge: String,
    val signature: String,
    val pin: String,
    val subject: String
) {
    companion object {
        const val VERSION = "DIC1"
        private val encoder = Base64.getEncoder()
        private val prefix = "DAP-REMOTE-CERT-1".toByteArray(Charsets.US_ASCII)
        private const val HEX = "0123456789ABCDEF"

        private fun hex(bytes: ByteArray) = buildString(bytes.size * 2) {
            for (b in bytes) {
                append(HEX[(b.toInt() and 255) ushr 4])
                append(HEX[b.toInt() and 15])
            }
        }

        fun fingerprint(der: ByteArray): String =
            hex(MessageDigest.getInstance("SHA-256").digest(der)).lowercase()

        // A public identifier for human verification, never an access credential.
        fun displayID(der: ByteArray): String = fingerprint(der).take(32).uppercase()

        private fun decode(value: String, length: IntRange): ByteArray {
            require(value.length <= 4 * ((length.last + 2) / 3))
            val bytes = Base64.getDecoder().decode(value)
            require(bytes.size in length && encoder.encodeToString(bytes) == value)
            return bytes
        }

        internal fun sign(key: PublicKey, privateKey: PrivateKey, nonce: ByteArray): String {
            require(nonce.size == 32)
            val signature = Signature.getInstance("SHA256withECDSA").run {
                initSign(privateKey)
                update(prefix + nonce + key.encoded)
                sign()
            }
            require(signature.size in 8..72)
            return encoder.encodeToString(signature)
        }

        fun verify(appKey: String, challenge: String, signature: String): InstallationRequest {
            val key = AppAuthentication.publicKey(appKey)
            val nonce = decode(challenge, 32..32)
            val proof = decode(signature, 8..72)
            require(Signature.getInstance("SHA256withECDSA").run {
                initVerify(key)
                update(prefix + nonce + key.encoded)
                verify(proof)
            })
            return InstallationRequest(appKey, challenge, signature, fingerprint(key.encoded), hex(nonce))
        }
    }
}
