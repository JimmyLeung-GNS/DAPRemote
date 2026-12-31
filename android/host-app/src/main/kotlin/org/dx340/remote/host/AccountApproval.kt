package org.dx340.remote.host

import org.bouncycastle.crypto.params.Ed25519PublicKeyParameters
import org.bouncycastle.crypto.signers.Ed25519Signer
import org.bouncycastle.math.ec.rfc8032.Ed25519
import org.dx340.remote.protocol.DirectApproval
import org.dx340.remote.protocol.InstallationRequest

/**
 * This app is a local verifier. It never has network access or a backup password.
 * The issuer identifies an account key, not an app publisher. Local owner PIN,
 * a fresh DAS1 proof and the owner-entered code are all independently required.
 */
internal class AccountAuthority(encoded: String) {
    private val issuer = publicKey(encoded)

    companion object {
        const val VERSION = "DAC1"
        private const val MAX_SECONDS = 1825L * 86_400
        val configured by lazy { runCatching { AccountAuthority(BuildConfig.ACCOUNT_ISSUER) }.getOrNull() }

        private fun publicKey(text: String): Ed25519PublicKeyParameters {
            val bytes = DirectApproval.decode(text, 32..32)
            require(Ed25519.validatePublicKeyFull(bytes, 0))
            return Ed25519PublicKeyParameters(bytes, 0)
        }

        private fun verify(key: Ed25519PublicKeyParameters, message: String, signature: String) {
            val bytes = message.toByteArray(Charsets.US_ASCII)
            val verifier = Ed25519Signer()
            verifier.init(false, key)
            verifier.update(bytes, 0, bytes.size)
            require(verifier.verifySignature(DirectApproval.decode(signature, 64..64)))
        }
    }

    class Verified internal constructor(val fingerprint: String, val start: Long, val end: Long) {
        fun current(now: Long) = now in start until end
    }

    fun verifySession(proof: String, binding: String, now: Long): Verified {
        require(proof.length in 1..340 && binding.length == 169)
        val parts = proof.split('|', limit = 7)
        require(parts.size == 6 && parts[0] == VERSION)
        require(parts[1].matches(Regex("[1-9][0-9]{9}")) && parts[2].matches(Regex("[1-9][0-9]{9}")))
        val start = parts[1].toLong()
        val end = parts[2].toLong()
        require(end - start in 1..MAX_SECONDS)
        val record = parts.take(4).joinToString("|")
        verify(issuer, record, parts[4])
        val owner = publicKey(parts[3])
        verify(owner, "DAP-ACCOUNT-PAIR-1|$record|${parts[4]}|$binding", parts[5])
        return Verified(InstallationRequest.fingerprint(owner.encoded), start * 1000, end * 1000)
            .also { require(it.current(now)) }
    }
}

/** Each local setup uses a different identity even when the issuer is unchanged. */
internal class AccountWindow(val authority: AccountAuthority)
