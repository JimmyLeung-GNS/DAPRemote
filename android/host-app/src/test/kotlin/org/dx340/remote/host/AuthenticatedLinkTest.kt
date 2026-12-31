package org.dx340.remote.host

import org.dx340.remote.protocol.AppAuthentication
import org.dx340.remote.protocol.CommandLedger
import org.dx340.remote.protocol.InstallationRequest
import org.dx340.remote.protocol.Wire
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec

class AuthenticatedLinkTest {
    private val epoch = Wire.hostEpoch()
    private fun identity() = KeyPairGenerator.getInstance("EC").apply {
        initialize(ECGenParameterSpec("secp256r1"))
    }.generateKeyPair()
    private val key = identity()
    private fun client(pair: KeyPair = key) = AppAuthentication.Controller(pair.public, pair.private)
    private val remote = client()
    private val link = AuthenticatedLink()
    private val none = ControllerTrust()
    private fun waiting(pair: KeyPair) = ControllerTrust(InstallationRequest.fingerprint(pair.public.encoded), "leaf")
    private val certified = waiting(key)
    private fun request(op: String, host: String? = epoch, args: JSONObject? = null) =
        JSONObject().put("v", 1).put("id", "a-1").put("type", op)
            .put("hostEpoch", host).put("args", args).toString().toByteArray()
    private fun hello(controller: AppAuthentication.Controller) = request("HELLO", null,
        JSONObject().put("appAuth", "DAS1").put("appCert", "DIC1").put("appKey", controller.encodedKey))
    private fun start(connection: AuthenticatedLink = link, controller: AppAuthentication.Controller = remote,
                      trust: ControllerTrust = certified, setup: Boolean = true) {
        val response = connection.read(hello(controller), epoch, trust, setup) as AuthenticatedLink.Greeting
        assertEquals("DIC1", response.data.getString("appCert"))
        assertEquals(trust.certificate == null, response.data.getBoolean("needsCertificate"))
        assertFalse(response.data.has("verificationCode"))
        assertFalse(response.data.has("state"))
        controller.begin(response.data.getString("appAuth"), response.data.getString("challenge"))
    }
    private fun enroll(): ControllerTrust {
        start()
        val code = remote.verificationCode!!
        assertNull(link.approvalPin(code, certified))
        assertTrue(link.read(remote.sign(request("AUTHORIZE")), epoch, certified, true) is AuthenticatedLink.Enrollment)
        assertNull(link.approvalPin(code.dropLast(1), certified))
        assertFalse(link.trusted(none))
        assertEquals(certified.knownKey, link.approvalPin(code, certified))
        assertNull(link.approvalPin(code, none))
        assertNull(link.approvalPin(code, certified.copy(certificate = "reissued")))
        return certified.copy(approved = true)
    }

    private fun directHello() = request("HELLO", null, JSONObject().put("appAuth", "DAS1")
        .put("appCert", "DIC1").put("appKey", remote.encodedKey).put("directApproval", "DPA1"))

    @Test fun directApprovalNeedsTheOwnerWindowOneHardwareCheckAndTheExactCode() {
        var time = 42L
        val pairing = PairingWindow<String> { time }
        val unlock = OwnerPin.Permit(OwnerPin.Use.DIRECT, time + 30_000) { time }
        pairing.openDirect(unlock)
        assertThrows(IllegalStateException::class.java) { pairing.openDirect(unlock) }
        val ticket = pairing.directTicket!!
        val response = link.read(directHello(), epoch, none, true, ticket) as AuthenticatedLink.Greeting
        assertEquals("DPA1", response.data.getString("directApproval"))
        assertFalse(response.data.getBoolean("needsCertificate"))
        assertFalse(response.data.has("canConfirmOwner"))
        remote.begin("DAS1", response.data.getString("challenge"))
        val code = checkNotNull(remote.verificationCode)
        fun send(op: String) = link.read(remote.sign(request(op)), epoch, none, true, ticket)
        assertNull(link.directPin(code, ticket, none))
        val attempt = send("AUTHORIZE") as AuthenticatedLink.Attest
        assertArrayEquals(remote.directBinding(), attempt.binding)
        assertFalse(attempt.binding.contentEquals(remote.directBinding(checkOnly = true)))
        assertNull(link.directPin(code, ticket, none))
        assertTrue(send("AUTHORIZE") is AuthenticatedLink.Refused)
        assertTrue(send("GET_STATE") is AuthenticatedLink.Refused)
        assertThrows(IllegalStateException::class.java) { link.acceptAttestation(attempt, Any()) }
        link.acceptAttestation(attempt, ticket)
        assertThrows(IllegalStateException::class.java) { link.acceptAttestation(attempt, ticket) }
        assertTrue(pairing.request("phone", link))
        assertFalse(link.trusted(none))
        assertTrue(send("NEXT") is AuthenticatedLink.Refused)
        assertNull(link.approvalPin(code, none))
        assertNull(link.directPin(code.dropLast(1), ticket, none))
        assertNull(link.directPin(code, ticket, certified))
        assertNull(link.directPin(code, Any(), none))
        assertEquals(certified.knownKey, link.directPin(code, ticket, none))
        val grant = certified.copy(certificate = "sealed", approved = true, direct = true)
        assertEquals(PairingWindow.Result.APPROVED, pairing.approve(pairing.pending!!, link, true, true,
            link.directPin(code, ticket, none) != null) { link.bindDirect(grant) })
        assertNull(pairing.directTicket)
        assertNull(link.directPin(code, ticket, none))
        assertTrue(link.trusted(grant))
        assertTrue(link.read(remote.sign(request("GET_STATE")), epoch, grant, false) is AuthenticatedLink.Verified)
        assertFalse(link.trusted(grant.copy(certificate = "reissued")))
        assertTrue(send("GET_STATE") is AuthenticatedLink.Refused)
    }

    @Test fun directIsOptInAndCannotBecomeAnImplicitCertificateFallback() {
        val ticket = Any()
        assertTrue(link.read(directHello(), epoch, none, false, ticket) is AuthenticatedLink.Refused)
        assertTrue(link.read(hello(remote), epoch, none, true, ticket) is AuthenticatedLink.Refused)
        assertTrue(link.read(directHello(), epoch, certified, true, ticket) is AuthenticatedLink.Refused)
        val greeting = link.read(directHello(), epoch, none, true, ticket) as AuthenticatedLink.Greeting
        remote.begin("DAS1", greeting.data.getString("challenge"))
        for (current in listOf(null, Any())) {
            val packet = remote.sign(request("AUTHORIZE", args = JSONObject().put("certificateProof", remote.certificateProof())))
            assertTrue(link.read(packet, epoch, none, true, current) is AuthenticatedLink.Refused)
        }
        val explicit = AuthenticatedLink().read(directHello(), epoch, none, true) as AuthenticatedLink.Greeting
        assertTrue(explicit.data.getBoolean("needsCertificate"))
        assertFalse(explicit.data.has("directApproval"))
    }

    @Test fun sealedApprovalStillUsesFreshSignedTrafficAndCannotConfirmFirstPin() {
        for (direct in listOf(false, true)) {
            val current = AuthenticatedLink()
            val phone = client()
            val grant = certified.copy(approved = true, direct = direct)
            val result = current.read(hello(phone), epoch, grant, false) as AuthenticatedLink.Greeting
            assertFalse(result.data.has("canConfirmOwner"))
            assertEquals(!direct, grant.computerApproved)
            assertFalse(grant.copy(approved = false).computerApproved)
            assertFalse(grant.copy(certificate = null).computerApproved)
            assertFalse(result.data.has("directApproval"))
            phone.begin("DAS1", result.data.getString("challenge"))
            assertArrayEquals(phone.directBinding(true), current.checkBinding())
            assertThrows(SecurityException::class.java) { current.read(request("GET_STATE"), epoch, grant, false) }
            assertTrue(current.read(phone.sign(request("AUTHORIZE")), epoch, grant, false) is AuthenticatedLink.Verified)
            assertTrue(current.read(phone.sign(request("GET_STATE")), epoch, none, false) is AuthenticatedLink.Refused)
        }
    }

    @Test fun certificateIsMandatoryEvenWithValidCodeAndLegacyPin() {
        val legacy = certified.copy(certificate = null, approved = true)
        assertNull(legacy.pin)
        val old = request("HELLO", null, JSONObject().put("appAuth", "DAS1").put("appKey", remote.encodedKey))
        assertEquals("APP_AUTH_REQUIRED", (link.read(old, epoch, legacy, true) as AuthenticatedLink.Refused).reason)
        start(trust = legacy)
        val code = checkNotNull(remote.verificationCode)
        val supplemental = remote.certificateProof()
        fun authorize(sig: String?) = remote.sign(request("AUTHORIZE", args = JSONObject().put("certificateProof", sig)))
        for (sig in listOf(null, "", "bad", client(identity()).encodedKey)) {
            val refusal = link.read(authorize(sig), epoch, legacy, true) as AuthenticatedLink.Refused
            assertEquals("CERTIFICATE_PROOF_INVALID", refusal.reason)
        }
        val signed = link.read(authorize(supplemental), epoch, legacy, true) as AuthenticatedLink.Certification
        assertEquals(certified.knownKey, signed.proof.pin)
        assertNull(link.approvalPin(code, legacy))
        assertNull(link.approvalPin(code, certified))
        assertFalse(link.trusted(legacy))
        assertFalse(link.trusted(certified.copy(approved = true)))
        assertTrue(link.read(authorize(supplemental), epoch, certified, true) is AuthenticatedLink.Refused)
        assertTrue(link.read(remote.sign(request("GET_STATE")), epoch, legacy, true) is AuthenticatedLink.Refused)
        val newLink = AuthenticatedLink()
        val same = client()
        start(newLink, same, none)
        val replay = same.sign(request("AUTHORIZE", args = JSONObject().put("certificateProof", supplemental)))
        assertEquals("CERTIFICATE_PROOF_INVALID", (newLink.read(replay, epoch, none, true) as AuthenticatedLink.Refused).reason)
    }

    @Test fun certificateExpiryChangeOrRevocationCutsOffSignedTraffic() {
        val grant = enroll()
        for (invalid in listOf(none, certified, grant.copy(certificate = null), grant.copy(certificate = "new"))) {
            assertFalse(link.trusted(invalid))
            assertTrue(link.read(remote.sign(request("NEXT")), epoch, invalid, false) is AuthenticatedLink.Refused)
        }
    }

    @Test fun onlySignedCurrentEnrollmentCanOpenLocalApproval() {
        for (op in listOf("HELLO", "AUTHORIZE", "REQUEST_CONTROL", "GET_STATE", "GET_LYRICS", "NEXT")) {
            val denied = link.read(request(op), epoch, certified.copy(approved = true), true) as AuthenticatedLink.Refused
            assertEquals("APP_AUTH_REQUIRED", denied.reason)
        }
        val closed = link.read(hello(remote), epoch, none, false) as AuthenticatedLink.Refused
        assertEquals("APP_SETUP_REQUIRED", closed.reason)
        start()
        for (host in listOf(null, "", Wire.hostEpoch())) {
            val denied = link.read(remote.sign(request("AUTHORIZE", host)), epoch, certified, true) as AuthenticatedLink.Refused
            assertEquals("STALE_HOST", denied.reason)
        }
        for (op in listOf("REQUEST_CONTROL", "GET_QUEUE", "GET_ARTWORK", "WATCH_IDLE", "SET_PLAYING")) {
            assertTrue(link.read(remote.sign(request(op)), epoch, certified, true) is AuthenticatedLink.Refused)
        }
        assertTrue(link.read(remote.sign(request("AUTHORIZE")), epoch, none, false) is AuthenticatedLink.Refused)
        assertTrue(link.read(remote.sign(request("AUTHORIZE")), epoch, certified, true) is AuthenticatedLink.Enrollment)
    }

    @Test fun changingOrDroppingAPinNeverGrantsControlAndReinstallNeedsExplicitRemoval() {
        val pin = enroll()
        assertTrue(link.trusted(pin))
        assertTrue(link.read(remote.sign(request("AUTHORIZE")), epoch, pin, false) is AuthenticatedLink.Verified)
        assertTrue(link.read(remote.sign(request("GET_STATE")), epoch, pin, false) is AuthenticatedLink.Verified)
        assertFalse(link.trusted(none))
        assertTrue(link.read(remote.sign(request("NEXT")), epoch, none, false) is AuthenticatedLink.Refused)
        val fresh = identity()
        val replacement = client(fresh)
        val other = AuthenticatedLink()
        val changed = other.read(hello(replacement), epoch, pin, true) as AuthenticatedLink.Refused
        assertEquals("APP_KEY_CHANGED", changed.reason)
        assertFalse(other.trusted(pin))
        assertTrue(other.read(hello(replacement), epoch, none, false) is AuthenticatedLink.Refused)
        start(other, replacement, waiting(fresh))
        assertTrue(other.read(replacement.sign(request("AUTHORIZE")), epoch, waiting(fresh), true) is AuthenticatedLink.Enrollment)
        assertNotEquals(pin.knownKey, other.approvalPin(replacement.verificationCode!!, waiting(fresh)))
    }

    @Test fun freshConnectionNeedsNoCodeForTheSameAppButMustProveItsKey() {
        val pin = enroll()
        val restored = client()
        val newLink = AuthenticatedLink()
        start(newLink, restored, pin, setup = false)
        assertFalse(newLink.trusted(pin))
        assertTrue(newLink.read(restored.sign(request("AUTHORIZE")), epoch, pin, false) is AuthenticatedLink.Verified)
        assertTrue(newLink.trusted(pin))
        for (op in listOf("BROWSE", "PLAY_ITEM", "GET_LYRICS", "SUBSCRIBE_STATE", "ADJUST_VOLUME", "WATCH_IDLE")) {
            val command = restored.sign(request(op))
            val valid = newLink.read(command, epoch, pin, false) as AuthenticatedLink.Verified
            assertEquals(op, valid.request.getString("type"))
        }
    }

    @Test fun unsignedPacketsAndRecordedBytesNeverReachACommandOrCachedReply() {
        val pin = enroll()
        val ledger = CommandLedger()
        val body = request("NEXT")
        val packet = remote.sign(body)
        val first = link.read(packet, epoch, pin, false) as AuthenticatedLink.Verified
        assertNull(ledger.begin(first.request.getString("id"), first.text))
        ledger.finish("a-1", "result")
        // A genuine retry keeps the original request ID with a new proof.
        val retry = link.read(remote.sign(body), epoch, pin, false) as AuthenticatedLink.Verified
        assertEquals("result", ledger.begin(retry.request.getString("id"), retry.text))
        for (invalid in listOf(body, packet, hello(remote), request("REQUEST_CONTROL"))) {
            assertThrows(SecurityException::class.java) { link.read(invalid, epoch, pin, false) }
        }
        val next = AuthenticatedLink()
        start(next, client(), pin, false)
        assertThrows(SecurityException::class.java) { next.read(packet, epoch, pin, false) }
        assertFalse(next.trusted(pin))
    }
}
