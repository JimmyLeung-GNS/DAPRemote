package org.dx340.remote.protocol

import java.security.MessageDigest
import java.security.PrivateKey
import java.security.PublicKey
import java.security.Signature
import java.util.Base64

/** DPA1 supplements the existing DAS1 proof. It never replaces the installation key.
 * Only the genuine app constructs this binding, from its own per-player key and
 * the current session challenge. There is no caller-supplied key to endorse. */
object DirectApproval {
    const val VERSION = "DPA1"
    const val MIN_ANDROID_VERSION = 39L
    const val MAX_CERTIFICATES = 8
    const val MAX_CERT_BYTES = 12_288
    const val MAX_CHAIN_BYTES = 32_768
    private val encoder = Base64.getEncoder()

    fun binding(challenge: String, appKey: String, checkOnly: Boolean = false): ByteArray {
        val nonce = decode(challenge, 32..32)
        val key = AppAuthentication.publicKey(appKey)
        val label = if (checkOnly) "DAP-REMOTE-CHECK-1" else "DAP-REMOTE-DIRECT-1"
        return MessageDigest.getInstance("SHA-256").digest(label.toByteArray(Charsets.US_ASCII) + nonce + key.encoded)
    }

    fun sign(key: PrivateKey, binding: ByteArray): String {
        require(binding.size == 32)
        val signed = Signature.getInstance("SHA256withECDSA").run {
            initSign(key)
            update(binding)
            sign()
        }
        require(signed.size in 8..72)
        return encoder.encodeToString(signed)
    }

    fun verify(key: PublicKey, binding: ByteArray, signature: String) {
        require(binding.size == 32)
        AppAuthentication.publicKey(encoder.encodeToString(key.encoded))
        require(Signature.getInstance("SHA256withECDSA").run {
            initVerify(key)
            update(binding)
            verify(decode(signature, 8..72))
        })
    }

    fun decode(text: String, range: IntRange): ByteArray {
        require(text.length <= 4 * ((range.last + 2) / 3))
        val bytes = Base64.getDecoder().decode(text)
        require(bytes.size in range && encoder.encodeToString(bytes) == text)
        return bytes
    }
}
