package org.dx340.remote.protocol

import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.util.Base64
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class AppAuthenticationTest {
    private val pair = KeyPairGenerator.getInstance("EC").apply {
        initialize(ECGenParameterSpec("secp256r1"))
    }.generateKeyPair()
    private val remote = AppAuthentication.Controller(pair.public, pair.private)
    private val host = AppAuthentication.Player(remote.encodedKey)
    private val body = """{"v":1,"type":"GET_STATE","id":"r1","hostEpoch":"sample"}""".toByteArray()

    @Test fun portableFixtureHasTheSameComparisonCodeAndValidSignatureOnJca() {
        val fixture = JSONObject(javaClass.getResource("/app-authentication.json")!!.readText())
        val key = AppAuthentication.publicKey(fixture.getString("appKey"))
        val nonce = Base64.getDecoder().decode(fixture.getString("challenge"))
        assertEquals(fixture.getString("verificationCode"), AppAuthentication.code(key, nonce))
        val packet = Base64.getDecoder().decode(fixture.getString("packet"))
        val verifier = AppAuthentication.Verifier(key, nonce)
        assertArrayEquals(fixture.getString("body").toByteArray(), verifier.verify(packet))
        assertThrows(IllegalArgumentException::class.java) { verifier.verify(packet) }
    }

    @Test fun challengeAndPossessionAreMandatoryEvenWithTheRightSavedPin() {
        assertNull(remote.verificationCode)
        assertThrows(IllegalStateException::class.java) { remote.sign(body) }
        for (invalid in listOf("", "DAS0", "DAS2")) {
            assertThrows(IllegalArgumentException::class.java) { remote.begin(invalid, host.challenge) }
        }
        for (invalid in listOf("", "x".repeat(44), host.challenge.dropLast(1), host.challenge + "\n")) {
            assertThrows(IllegalArgumentException::class.java) { remote.begin("DAS1", invalid) }
        }
        remote.begin("DAS1", host.challenge)
        assertThrows(IllegalArgumentException::class.java) { remote.begin("DAS1", host.challenge) }
        val code = remote.verificationCode!!
        assertTrue(code.matches(Regex("[0-9]{8}")))
        assertFalse(host.matchesCode(code))
        assertFalse(host.trusted(host.pin))
        assertArrayEquals(body, host.verify(remote.sign(body)))
        assertTrue(host.matchesCode(code))
        assertFalse(host.matchesCode(code.drop(1)))
        assertFalse(host.trusted(null))
        assertFalse(host.trusted(remote.encodedKey))
        assertTrue(host.trusted(host.pin))
    }

    @Test fun onlyCanonicalP256KeysAreAccepted() {
        val wrongCurve = KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp384r1")) }
            .generateKeyPair().public.encoded
        for (invalid in listOf("", remote.encodedKey.dropLast(1), "x".repeat(124),
            Base64.getEncoder().encodeToString(wrongCurve), remote.encodedKey + "\n")) {
            assertThrows(IllegalArgumentException::class.java) { AppAuthentication.Player(invalid) }
        }
    }

    @Test fun sequenceAndExactMessageAreCheckedBeforeAdvancing() {
        remote.begin("DAS1", host.challenge)
        val first = remote.sign(body)
        val skipped = remote.sign(body)
        val last = remote.sign(body)
        val changed = first.clone().apply { this[lastIndex] = 0 }
        val wrongSequence = first.clone().apply { this[11] = 27 }
        for (bad in listOf(body, byteArrayOf(), first.copyOf(13), changed, wrongSequence,
            first.clone().apply { this[12] = 73 }, first.clone().apply { this[0] = 0 })) {
            assertThrows(Exception::class.java) { host.verify(bad) }
            assertFalse(host.trusted(host.pin))
        }
        assertArrayEquals(body, host.verify(first))
        assertThrows(IllegalArgumentException::class.java) { host.verify(first) }
        assertArrayEquals(body, host.verify(last))
        assertThrows(IllegalArgumentException::class.java) { host.verify(skipped) }
    }

    @Test fun reconnectRequiresFreshProofAndNeverTransfersToAnotherSigningKey() {
        remote.begin("DAS1", host.challenge)
        val old = remote.sign(body)
        val next = AppAuthentication.Player(remote.encodedKey)
        assertNotEquals(host.challenge, next.challenge)
        assertEquals(host.pin, next.pin)
        assertThrows(Exception::class.java) { next.verify(old) }
        val other = KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }.generateKeyPair()
        val wrong = AppAuthentication.Controller(pair.public, other.private)
        wrong.begin("DAS1", next.challenge)
        assertThrows(Exception::class.java) { next.verify(wrong.sign(body)) }
        assertFalse(next.trusted(host.pin))
        val resumed = AppAuthentication.Controller(pair.public, pair.private)
        resumed.begin("DAS1", next.challenge)
        assertArrayEquals(body, next.verify(resumed.sign(body)))
        assertTrue(next.trusted(host.pin))
    }

    @Test fun signedPacketsPreserveAllBytesAcrossBluetoothPayloadSizes() {
        remote.begin("DAS1", host.challenge)
        for (capacity in listOf(20, 182, 244, 512)) {
            val payload = ByteArray(if (capacity == 512) Wire.MAX_MESSAGE - 85 else 513) { it.toByte() }
            val assembler = Reassembler()
            val frames = Wire.frames(remote.sign(payload), capacity, 123)
            for (part in frames.dropLast(1)) assertNull(assembler.accept(part))
            assertArrayEquals(payload, host.verify(assembler.accept(frames.last())!!))
        }
        assertThrows(IllegalArgumentException::class.java) { remote.sign(ByteArray(Wire.MAX_MESSAGE - 84)) }
    }
}
