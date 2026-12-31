package org.dx340.remote.protocol

import java.nio.ByteBuffer
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import java.util.Base64

/** DAS1 is mandatory on RX after HELLO. Bind the exact bytes, not a reserialized JSON object.
 * One instance per link, used serially on the transport's main thread. */
object AppAuthentication {
    const val VERSION = "DAS1"
    private val magic = VERSION.toByteArray(Charsets.US_ASCII)
    private val random = SecureRandom()
    private val spkiPrefix = Base64.getDecoder().decode("MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE")
    private const val HEADER = 13

    private fun decode(value: String, size: Int): ByteArray {
        require(value.length == 4 * ((size + 2) / 3))
        val bytes = Base64.getDecoder().decode(value)
        require(bytes.size == size && Base64.getEncoder().encodeToString(bytes) == value)
        return bytes
    }

    internal fun publicKey(encoded: String): PublicKey {
        val bytes = decode(encoded, 91)
        require(bytes.copyOf(spkiPrefix.size).contentEquals(spkiPrefix))
        return KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(bytes)).also {
            require(it.encoded.contentEquals(bytes))
        }
    }

    private fun transcript(key: PublicKey, nonce: ByteArray, counter: Long, body: ByteArray) =
        magic + nonce + key.encoded + ByteBuffer.allocate(8).putLong(counter).array() + body

    // Local comparison only. Never accept the displayed number as a network credential.
    internal fun code(key: PublicKey, nonce: ByteArray): String {
        val hash = MessageDigest.getInstance("SHA-256").digest("DAP-PAIR-1".toByteArray() + nonce + key.encoded)
        val value = ByteBuffer.wrap(hash).int.toLong() and 0xffffffffL
        return (value % 100_000_000).toString().padStart(8, '0')
    }

    class Controller(private val key: PublicKey, private val signer: PrivateKey) {
        val encodedKey: String = Base64.getEncoder().encodeToString(key.encoded)
        val installationID get() = InstallationRequest.displayID(key.encoded)
        fun certificateProof() = InstallationRequest.sign(key, signer, checkNotNull(nonce))
        private var nonce: ByteArray? = null
        private var counter = 0L
        val verificationCode get() = nonce?.let { code(key, it) }
        fun testBinding() = ApprovalTestProtocol.binding(checkNotNull(nonce), key.encoded)
        fun directBinding(checkOnly: Boolean = false) = DirectApproval.binding(
            Base64.getEncoder().encodeToString(checkNotNull(nonce)), encodedKey, checkOnly)

        fun begin(version: String, challenge: String) {
            require(version == VERSION && nonce == null)
            nonce = decode(challenge, 32)
        }

        fun sign(body: ByteArray): ByteArray {
            val current = checkNotNull(nonce)
            require(body.isNotEmpty() && body.size <= Wire.MAX_MESSAGE - HEADER - 72 && counter < Long.MAX_VALUE)
            val sequence = ++counter
            val signature = Signature.getInstance("SHA256withECDSA").run {
                initSign(signer)
                update(transcript(key, current, sequence, body))
                sign()
            }
            require(signature.size in 8..72)
            return ByteBuffer.allocate(HEADER + signature.size + body.size)
                .put(magic).putLong(sequence).put(signature.size.toByte()).put(signature).put(body).array()
        }
    }

    class Player(encodedKey: String) {
        private val key = publicKey(encodedKey)
        private val nonce = ByteArray(32).also(random::nextBytes)
        val challenge: String = Base64.getEncoder().encodeToString(nonce)
        val pin = InstallationRequest.fingerprint(key.encoded)
        val accountBinding get() = challenge + "|" + Base64.getEncoder().encodeToString(key.encoded)
        fun testBinding() = ApprovalTestProtocol.binding(nonce, key.encoded)
        fun directBinding(checkOnly: Boolean = false) = DirectApproval.binding(challenge,
            Base64.getEncoder().encodeToString(key.encoded), checkOnly)
        fun installationRequest(proof: String): InstallationRequest {
            check(verifier.proven)
            return InstallationRequest.verify(Base64.getEncoder().encodeToString(key.encoded), challenge, proof)
        }
        private val verifier = Verifier(key, nonce)
        fun trusted(savedPin: String?) = verifier.proven && pin == savedPin
        /** Local display only. Do not put these digits in a reply or diagnostics. */
        fun comparisonDigits(): String {
            check(verifier.proven)
            return code(key, nonce)
        }
        fun matchesCode(input: String): Boolean = verifier.proven && input == code(key, nonce)
        fun verify(packet: ByteArray): ByteArray = verifier.verify(packet)
    }

    internal class Verifier(private val key: PublicKey, private val nonce: ByteArray) {
        private var highest = 0L
        val proven get() = highest > 0

        /** A bad packet must never advance the replay window. Gaps allow locally retired writes. */
        fun verify(packet: ByteArray): ByteArray {
            require(packet.size in (HEADER + 9)..Wire.MAX_MESSAGE)
            val buffer = ByteBuffer.wrap(packet)
            require(ByteArray(4).also { buffer.get(it) }.contentEquals(magic))
            val sequence = buffer.long
            require(sequence > highest)
            val size = buffer.get().toInt() and 255
            require(size in 8..72 && size < buffer.remaining())
            val signature = ByteArray(size).also { buffer.get(it) }
            val body = ByteArray(buffer.remaining()).also { buffer.get(it) }
            val valid = Signature.getInstance("SHA256withECDSA").run {
                initVerify(key)
                update(transcript(key, nonce, sequence, body))
                verify(signature)
            }
            require(valid)
            highest = sequence
            return body
        }
    }
}
