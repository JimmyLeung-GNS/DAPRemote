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

    private fun accountHello() = request("HELLO", null, JSONObject().put("appAuth", "DAS1")
        .put("appCert", "DIC1").put("appKey", remote.encodedKey).put("accountApproval", "DAC1"))

    @Test fun accountProofStillNeedsLocalCodeExactTicketAndAppKey() {
        val keys = OwnerFixture()
        val window = PairingWindow<String> { 42L }
        val permit = OwnerPin.Permit(OwnerPin.Use.ACCOUNT, 1_000L) { 42L }
        window.openAccount(permit, keys.authority)
        assertThrows(IllegalStateException::class.java) { window.openAccount(permit, keys.authority) }
        val ticket = window.directTicket!!
        val greeting = link.read(accountHello(), epoch, none, true, ticket) as AuthenticatedLink.Greeting
        assertEquals("DAC1", greeting.data.getString("accountApproval"))
        assertTrue(greeting.data.getBoolean("compareCode"))
        assertNull(link.comparison(ticket, none))
        assertFalse(greeting.data.has("directApproval"))
        assertFalse(greeting.data.getBoolean("needsCertificate"))
        val challenge = greeting.data.getString("challenge")
        remote.begin("DAS1", challenge)
        val binding = challenge + "|" + remote.encodedKey
        val args = JSONObject().put("accountProof", keys.proof(binding))
        val input = link.read(remote.sign(request("AUTHORIZE", args = args)), epoch, none, true, ticket)
            as AuthenticatedLink.Account
        val code = checkNotNull(remote.verificationCode)
        assertEquals(binding, input.binding)
        assertNull(link.directPin(code, ticket, none))
        val verified = keys.authority.verifySession(args.getString("accountProof"), input.binding, keys.now)
        assertThrows(IllegalStateException::class.java) { link.acceptAccount(input, AccountWindow(keys.authority), verified) }
        link.acceptAccount(input, ticket, verified)
        assertThrows(IllegalStateException::class.java) { link.acceptAccount(input, ticket, verified) }
        assertTrue(window.request("phone", link))
        assertFalse(link.trusted(none))
        assertTrue(link.read(remote.sign(request("GET_STATE")), epoch, none, true, ticket) is AuthenticatedLink.Refused)
        assertNull(link.directPin(code.dropLast(1), ticket, none))
        assertNull(link.directPin(code, ticket, certified))
        assertNull(link.directPin(code, Any(), none))
        val shown = checkNotNull(link.comparison(ticket, none))
        assertEquals(code, shown.digits)
        assertNull(link.directPin(code, ticket, none))
        val grant = certified.copy(certificate = "sealed", approved = true, direct = true, accountOwner = verified.fingerprint)
        assertThrows(IllegalStateException::class.java) { link.bindDirect(grant.copy(accountOwner = null)) }
        assertEquals(PairingWindow.Result.APPROVED, window.approve(window.pending!!, link, true, true,
            link.confirmedKey(shown, ticket, none) == grant.pin) { link.bindDirect(grant) })
        assertTrue(link.trusted(grant))
        assertFalse(link.trusted(grant.copy(approved = false)))
        assertTrue(link.read(remote.sign(request("AUTHORIZE")), epoch, grant, false) is AuthenticatedLink.Verified)
        val fresh = AuthenticatedLink()
        val next = client()
        start(fresh, next, grant, false)
        assertTrue(fresh.read(next.sign(request("AUTHORIZE")), epoch, grant, false) is AuthenticatedLink.Verified)
    }

    @Test fun accountAndDirectAndCertificateSetupCannotBeInterchanged() {
        val window = AccountWindow(OwnerFixture().authority)
        for (other in listOf(null, Any())) {
            assertTrue(AuthenticatedLink().read(accountHello(), epoch, none, true, other) is AuthenticatedLink.Refused)
        }
        for (bad in listOf(hello(remote), directHello())) {
            assertTrue(AuthenticatedLink().read(bad, epoch, none, true, window) is AuthenticatedLink.Refused)
        }
        assertTrue(AuthenticatedLink().read(accountHello(), epoch, none, false, window) is AuthenticatedLink.Refused)
        assertTrue(AuthenticatedLink(testOnly = true).read(accountHello(), epoch, none, true, window) is AuthenticatedLink.Refused)
        val greeting = link.read(accountHello(), epoch, none, true, window) as AuthenticatedLink.Greeting
        remote.begin("DAS1", greeting.data.getString("challenge"))
        for (bad in listOf(JSONObject().put("directProof", "x"), JSONObject().put("certificateProof", "x"), JSONObject())) {
            val input = remote.sign(request("AUTHORIZE", args = bad))
            assertTrue(link.read(input, epoch, none, true, window) is AuthenticatedLink.Refused)
        }
        assertNull(link.directPin(checkNotNull(remote.verificationCode), window, none))
    }

    private fun playerTicket() = PlayerWindow(OwnerPin.Permit(OwnerPin.Use.PLAYER, 12_000) { 0 })

    @Test fun signedIphone42WithOwnerPinAndCodeReconnectsWithoutComputer() {
        verifyPlayerApproval("iphone", JSONObject().put("musicLyricsZlib", true).put("mangoTime", false))
    }

    @Test fun signedWatch16ReusesApprovalForAStateReadWithoutThePhone() {
        val watch = JSONObject().put("musicLyricsZlib", true).put("mangoTime", true)
            .put("watchUpdates", true).put("watchLyrics", true).put("watchArtwork", true)
        verifyPlayerApproval("watch", watch)
    }

    private fun verifyPlayerApproval(name: String, flags: JSONObject) {
        val pairing = PairingWindow<String> { 0L }
        val permit = OwnerPin.Permit(OwnerPin.Use.PLAYER, 30_000L) { 0L }
        pairing.openPlayer(permit)
        val ticket = pairing.directTicket as PlayerWindow
        assertThrows(IllegalStateException::class.java) { pairing.openPlayer(permit) }
        val greeting = link.read(hello(remote), epoch, none, true, ticket) as AuthenticatedLink.Greeting
        assertEquals("DIC1", greeting.data.getString("appCert"))
        assertFalse(greeting.data.getBoolean("needsCertificate"))
        assertFalse(greeting.data.has("directApproval"))
        assertFalse(greeting.data.has("accountApproval"))
        assertFalse(greeting.data.has("verificationCode"))
        assertTrue(greeting.data.getBoolean("compareCode"))
        assertNull(link.comparison(ticket, none))
        assertTrue(AuthenticatedLink().read(hello(remote),epoch,none,true,ticket) is AuthenticatedLink.Refused)
        remote.begin("DAS1", greeting.data.getString("challenge"))
        val code = checkNotNull(remote.verificationCode)
        assertNull(link.directPin(code, ticket, none))
        fun send(op: String, opts: JSONObject = JSONObject()) =
            link.read(remote.sign(request(op, args = opts)), epoch, none, true, ticket)
        assertTrue(send("AUTHORIZE", flags) is AuthenticatedLink.Enrollment)
        assertTrue(pairing.request(name, link))
        assertTrue(send("GET_STATE") is AuthenticatedLink.Refused)
        assertNull(link.directPin(code, playerTicket(), none))
        assertNull(link.directPin(code, ticket, certified))
        assertNull(link.approvalPin(code, none))
        val waiting = checkNotNull(pairing.pending)
        assertEquals(PairingWindow.Result.WRONG_CODE, pairing.approve(waiting, link, true, true,
            link.directPin(code.dropLast(1), ticket, none) != null) { fail() })
        assertEquals(PairingWindow.Result.DENIED, pairing.approve(waiting, link, false, true, true) { fail() })
        assertEquals(PairingWindow.Result.DENIED, pairing.approve(waiting, Any(), true, true, true) { fail() })
        val storage = mutableMapOf<String, Any>("AA:10:20:30:40:50" to true)
        fun store() = ControllerApprovalStore({ storage.toMap() }, { changes ->
            changes.forEach { (key,value) -> if (value == null) storage.remove(key) else storage[key] = value }
            true
        }, { 1_800_000_000_000L }, { java.security.MessageDigest.getInstance("SHA-256").digest(it) })
        val address = storage.keys.single()
        assertNull(store().pin(address))
        assertNull(link.directPin(code, ticket, none))
        val shown = checkNotNull(link.comparison(ticket, none))
        assertSame(shown, link.comparison(ticket, none))
        assertEquals(code, shown.digits)
        assertNull(link.confirmedKey(AuthenticatedLink.Comparison(code), ticket, none))
        assertNull(link.confirmedKey(shown, playerTicket(), none))
        assertNull(link.confirmedKey(shown, ticket, certified))
        val pin = link.confirmedKey(shown, ticket, none)
        assertEquals(certified.knownKey, pin)
        assertEquals(PairingWindow.Result.APPROVED, pairing.approve(waiting, link, true, true, pin != null) {
            link.bindDirect(store().approveDirect(address, checkNotNull(pin), player = ticket))
        })
        assertNull(pairing.directTicket)
        val saved = store().trust(address)
        assertTrue(saved.onPlayer)
        assertNull(link.comparison(ticket, none))
        assertNull(link.confirmedKey(shown, ticket, none))
        assertFalse(saved.computerApproved)
        assertTrue(link.trusted(saved))
        assertTrue(link.read(remote.sign(request("AUTHORIZE", args = flags)), epoch, saved, false) is AuthenticatedLink.Verified)
        val next = client()
        val fresh = AuthenticatedLink()
        start(fresh, next, saved, setup = false)
        assertFalse(fresh.trusted(saved))
        assertTrue(fresh.read(next.sign(request("AUTHORIZE", args = flags)), epoch, saved, false) is AuthenticatedLink.Verified)
        assertTrue(fresh.trusted(saved))
        if (flags.optBoolean("watchUpdates")) {
            val read = JSONObject().put("mangoTime", true)
            assertTrue(fresh.read(next.sign(request("GET_STATE", args = read)), epoch, saved, false)
                is AuthenticatedLink.Verified)
        }
        assertTrue(AuthenticatedLink().read(hello(client(identity())), epoch, saved, false) is AuthenticatedLink.Refused)
        assertFalse(fresh.trusted(none))
    }

    @Test fun playerVerificationIsNeverASilentFallbackAndDoesNotAcceptMixedModes() {
        val ticket = playerTicket()
        val normal = AuthenticatedLink().read(hello(remote), epoch, none, true) as AuthenticatedLink.Greeting
        assertTrue(normal.data.getBoolean("needsCertificate"))
        assertTrue(link.read(hello(remote), epoch, none, false, ticket) is AuthenticatedLink.Refused)
        assertTrue(link.read(hello(remote), epoch, certified, true, ticket) is AuthenticatedLink.Refused)
        assertTrue(AuthenticatedLink(true).read(hello(remote), epoch, none, true, ticket) is AuthenticatedLink.Refused)
        val unknown = request("HELLO", null, JSONObject().put("appAuth", "DAS1").put("appCert", "DIC1")
            .put("appKey", remote.encodedKey).put("directApproval", "unknown"))
        assertTrue(link.read(unknown, epoch, none, true, ticket) is AuthenticatedLink.Refused)
        val signedIn = request("HELLO", null, JSONObject().put("appAuth","DAS1").put("appCert","DIC1")
            .put("appKey",remote.encodedKey).put("accountApproval","DAC1"))
        assertTrue(link.read(signedIn,epoch,none,true,ticket) is AuthenticatedLink.Refused)
        val greeting = link.read(hello(remote), epoch, none, true, ticket) as AuthenticatedLink.Greeting
        remote.begin("DAS1", greeting.data.getString("challenge"))
        val code = checkNotNull(remote.verificationCode)
        for (name in listOf("certificateProof","directProof","accountProof","directChain","mangoTime")) {
            val bad = JSONObject().put(name, "not a flag")
            assertTrue(link.read(remote.sign(request("AUTHORIZE", args=bad)),epoch,none,true,ticket) is AuthenticatedLink.Refused)
            assertNull(link.directPin(code,ticket,none))
            assertNull(link.comparison(ticket, none))
        }
        val flags = JSONObject().put("musicLyricsZlib",true).put("mangoTime",true)
            .put("watchLyrics",true).put("watchArtwork",true).put("watchUpdates",true)
        assertTrue(link.read(remote.sign(request("AUTHORIZE",args=flags)),epoch,none,true,playerTicket()) is AuthenticatedLink.Refused)
        assertTrue(link.read(remote.sign(request("AUTHORIZE",args=flags)),epoch,none,false,ticket) is AuthenticatedLink.Refused)
        assertNull(link.directPin(code,ticket,none))
        assertTrue(link.read(remote.sign(request("AUTHORIZE",args=flags)),epoch,none,true,ticket) is AuthenticatedLink.Enrollment)
        assertNull(link.directPin(code,ticket,none))
        assertEquals(code, link.comparison(ticket, none)?.digits)
        assertThrows(IllegalStateException::class.java) {
            link.bindDirect(certified.copy(direct = true, approved = true))
        }
    }

    @Test fun playerWindowNeedsFreshOwnerConsentExpiresAndRejectsUnsignedApproval() {
        var time = 1000L
        val setup = PairingWindow<String> { time }
        for (use in OwnerPin.Use.entries.filter { it != OwnerPin.Use.PLAYER }) {
            assertThrows(IllegalStateException::class.java) {
                setup.openPlayer(OwnerPin.Permit(use, time + 1000) { time })
            }
            assertNull(setup.directTicket)
        }
        setup.openPlayer(OwnerPin.Permit(OwnerPin.Use.PLAYER, time + 1000) { time })
        val ticket = checkNotNull(setup.directTicket)
        link.read(hello(remote),epoch,none,true,ticket)
        assertThrows(SecurityException::class.java) {
            link.read(request("AUTHORIZE",args=JSONObject()),epoch,none,true,ticket)
        }
        assertTrue(setup.request("phone",link))
        time += 60_000
        assertEquals(PairingWindow.Result.DENIED,setup.approve(setup.pending!!,link,true,true,true) { fail() })
        setup.disconnected("phone")
        assertNull(setup.directTicket)
        assertNull(setup.pending)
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
