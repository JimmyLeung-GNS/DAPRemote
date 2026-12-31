package org.dx340.remote.host

import org.bouncycastle.crypto.params.Ed25519PrivateKeyParameters
import org.bouncycastle.crypto.signers.Ed25519Signer
import org.junit.Assert.*
import org.junit.Test
import java.security.SecureRandom
import java.util.Base64

internal class OwnerFixture {
    private val encoder = Base64.getEncoder()
    private val issuer = Ed25519PrivateKeyParameters(SecureRandom())
    private val owner = Ed25519PrivateKeyParameters(SecureRandom())
    val authority = AccountAuthority(encoder.encodeToString(issuer.generatePublicKey().encoded))
    val now = 1_800_000_000_000L

    private fun sign(key: Ed25519PrivateKeyParameters, text: String): String {
        val data = text.toByteArray(Charsets.US_ASCII)
        return Ed25519Signer().run {
            init(true, key)
            update(data, 0, data.size)
            encoder.encodeToString(generateSignature())
        }
    }

    fun proof(binding: String, lifetime: Long = 500): String {
        val sec = now / 1000
        val head = "DAC1|$sec|${sec + lifetime}|" + encoder.encodeToString(owner.generatePublicKey().encoded)
        val grant = head + "|" + sign(issuer, head)
        return grant + "|" + sign(owner, "DAP-ACCOUNT-PAIR-1|$grant|$binding")
    }
}

class AccountAuthorityTest {
    @Test fun mobileAndServiceProofIsVerifiedByRealPlayerParser() {
        val data = org.json.JSONObject(
            checkNotNull(javaClass.getResource("/account-interoperability.json")).readText()
        )
        val result = AccountAuthority(data.getString("signer")).verifySession(
            data.getString("proof"), data.getString("binding"), data.getLong("checkedAt")
        )
        assertTrue(result.current(data.getLong("checkedAt")))
        assertEquals(64, result.fingerprint.length)
    }

    @Test fun accountProofBindsIssuerTimeAndConnection() {
        val data = OwnerFixture()
        val hello = "a".repeat(44) + "|" + "b".repeat(124)
        val signed = data.proof(hello)
        val verified = data.authority.verifySession(signed, hello, data.now)
        assertTrue(verified.current(data.now))
        assertEquals(64, verified.fingerprint.length)
        assertFalse(verified.current(data.now + 500_000))
        for (bad in listOf(signed + "|", signed.dropLast(1), signed.replace("DAC1", "DPA1"),
            data.proof(hello, 0), data.proof(hello, 1825L * 86400 + 1), signed.replace("1800000000","1800000001"))) {
            assertTrue(runCatching { data.authority.verifySession(bad, hello, data.now) }.isFailure)
        }
        for (wrong in listOf("Z" + hello.drop(1), hello.dropLast(1) + "X")) {
            assertTrue(runCatching { data.authority.verifySession(signed, wrong, data.now) }.isFailure)
        }
        for (time in listOf(data.now - 1, data.now + 500_000)) {
            assertTrue(runCatching { data.authority.verifySession(signed, hello, time) }.isFailure)
        }
        assertTrue(runCatching { OwnerFixture().authority.verifySession(signed, hello, data.now) }.isFailure)
        assertTrue(runCatching { AccountAuthority("") }.isFailure)
    }
}
