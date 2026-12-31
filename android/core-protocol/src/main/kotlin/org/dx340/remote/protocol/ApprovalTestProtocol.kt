package org.dx340.remote.protocol

import java.security.MessageDigest
import java.util.Base64

/** An authenticated controller can carry this test, never use it as a grant.
 * The inner proof is purpose-bound separately from DPA1 and compatibility checks. */
object ApprovalTestProtocol {
    const val VERSION = "DPT1"
    const val OPERATION = "APPROVAL_TEST"
    const val MIN_VERSION = 41L
    const val RECONNECT_MS = 60_000L
    private const val MAX_PACKET = 47_000

    internal fun binding(nonce: ByteArray, publicKey: ByteArray): ByteArray {
        require(nonce.size == 32 && publicKey.size == 91)
        return MessageDigest.getInstance("SHA-256").digest(
            "DAP-REMOTE-TEST-1".toByteArray(Charsets.US_ASCII) + nonce + publicKey)
    }

    fun encode(bytes: ByteArray): String {
        require(bytes.size in 1..MAX_PACKET)
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }

    fun decode(encoded: String): ByteArray {
        require(encoded.length in 1..((MAX_PACKET * 4 + 2) / 3))
        val packet = Base64.getUrlDecoder().decode(encoded)
        require(encode(packet) == encoded)
        return packet
    }
}
