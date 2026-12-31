package org.dx340.remote.protocol

import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.util.Base64
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class InstallationCertificatesTest {
    private val fixture = JSONObject(javaClass.getResource("/certificates/installation.json")!!.readText())
    private fun field(name: String): String = fixture.getString(name)
    private fun bytes(name: String) = Base64.getDecoder().decode(field(name))
    private val now = field("checkedAt").toLong()
    private val root = InstallationCertificates.Authority.parse(bytes("root"))
    private val request = InstallationRequest.verify(field("appKey"), field("challenge"), field("proof"))

    @Test fun pythonIssuerAndJavaPkixAgreeOnRootRequestKeyAndLifetime() {
        assertEquals(field("authority"), root.fingerprint)
        assertEquals(field("computerID"), root.displayID)
        assertEquals(field("installationID"), InstallationRequest.displayID(bytes("appKey")))
        assertEquals(field("subject"), request.subject)
        assertEquals(field("pin"), request.pin)
        val leaf = root.verify(bytes("leaf"), request.subject, request.pin, now)
        assertEquals(field("expiresAt").toLong(), leaf.expiresAt)
        assertTrue(leaf.validAt(now))
        assertFalse(leaf.validAt(now - 301_000))
        assertFalse(leaf.validAt(leaf.expiresAt + 1))
        assertFalse(root.validAt(root.expiresAt + 1))
    }

    @Test fun untrustedIssuerChangedKeyAnotherRequestAndWrongDatesAreRejected() {
        val other = InstallationCertificates.Authority.parse(bytes("otherRoot"))
        assertThrows(Exception::class.java) { other.verify(bytes("leaf"), request.subject, request.pin, now) }
        assertThrows(Exception::class.java) { root.verify(bytes("leaf"), "B".repeat(64), request.pin, now) }
        assertThrows(Exception::class.java) { root.verify(bytes("leaf"), request.subject, "c".repeat(64), now) }
        for (time in listOf(now - 301_000, field("expiresAt").toLong() + 1, root.expiresAt + 1)) {
            assertThrows(Exception::class.java) { root.verify(bytes("leaf"), request.subject, request.pin, time) }
        }
    }

    private fun malformed(der: ByteArray) = listOf(
        byteArrayOf(), der.copyOf(der.size - 1), der + 0.toByte(), der + der,
        der.clone().apply { this[lastIndex] = (last().toInt() xor 1).toByte() },
        ByteArray(InstallationCertificates.MAX_BYTES + 1)
    )

    @Test fun aSingleCanonicalSignedCertificateWithTheCorrectRoleIsRequired() {
        for (bad in malformed(bytes("root")) + listOf(bytes("leaf")))
            assertThrows(Exception::class.java) { InstallationCertificates.Authority.parse(bad) }
        for (bad in malformed(bytes("leaf")) + listOf(bytes("root")))
            assertThrows(Exception::class.java) { root.verify(bad, request.subject, request.pin, now) }
    }

    @Test fun liveProofBindsThePerLinkNonceToTheKeyInItsAuthenticatedGreeting() {
        val pair = KeyPairGenerator.getInstance("EC").apply {
            initialize(ECGenParameterSpec("secp256r1"))
        }.generateKeyPair()
        val remote = AppAuthentication.Controller(pair.public, pair.private)
        val host = AppAuthentication.Player(remote.encodedKey)
        assertThrows(IllegalStateException::class.java) { remote.certificateProof() }
        remote.begin("DAS1", host.challenge)
        val signature = remote.certificateProof()
        assertThrows(IllegalStateException::class.java) { host.installationRequest(signature) }
        host.verify(remote.sign("authorize".toByteArray()))
        val proof = host.installationRequest(signature)
        assertEquals(remote.installationID, proof.pin.take(32).uppercase())
        assertEquals(host.challenge, proof.challenge)
        for (bad in listOf("", field("proof"), signature + "\n", signature.take(5), "a".repeat(200))) {
            assertThrows(Exception::class.java) { host.installationRequest(bad) }
        }
        assertThrows(Exception::class.java) {
            InstallationRequest.verify(remote.encodedKey, request.challenge, signature)
        }
        assertThrows(Exception::class.java) {
            InstallationRequest.verify(request.appKey, host.challenge, signature)
        }
    }
}
