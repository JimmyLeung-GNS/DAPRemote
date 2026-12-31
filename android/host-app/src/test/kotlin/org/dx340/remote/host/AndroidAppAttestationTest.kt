package org.dx340.remote.host

import org.bouncycastle.asn1.*
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.asn1.x509.BasicConstraints
import org.bouncycastle.asn1.x509.Extension
import org.bouncycastle.asn1.x509.KeyUsage
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder
import org.dx340.remote.protocol.DirectApproval
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.dx340.remote.protocol.AuthorizationSession
import org.dx340.remote.controller.ApprovalTestClient
import org.dx340.remote.protocol.AppAuthentication
import org.dx340.remote.protocol.InstallationRequest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.math.BigInteger
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.time.LocalDate
import java.util.Base64
import java.util.Date

/** All CAs, app signatures and challenges in this test are generated in memory.
 * Production verification always uses the compiled roots and the player's APK signer. */
class AndroidAppAttestationTest {
    private val now = 1_800_000_000_000L
    private fun identity() = KeyPairGenerator.getInstance("EC").apply {
        initialize(ECGenParameterSpec("secp256r1"))
    }.generateKeyPair()
    private val root = identity()
    private val issuer = identity()
    private val device = identity()
    private val binding = ByteArray(32) { (it + 2).toByte() }
    private val signingIdentity = ByteArray(32) { (it + 5).toByte() }
    private val anchors = setOf(InstallationRequest.fingerprint(root.public.encoded))
    private fun validator(denied: Set<String> = emptySet()) =
        AndroidAppAttestation(anchors, denied, signingIdentity)
    private fun octet(data: ByteArray) = DEROctetString(data)
    private fun sequence(vararg fields: ASN1Encodable) = DERSequence(arrayOf(*fields))
    private fun field(no: Int, value: ASN1Encodable) = DERTaggedObject(true, no, value)
    private fun description(
        packageName: String = "org.dx340.remote.controller", version: Long = 39,
        digest: ByteArray = signingIdentity, challenge: ByteArray = binding, level: Int = 1,
        locked: Boolean = true, state: Int = 0, origin: Long = 0, duplicate: Boolean = false,
        hardwareBoot: Boolean = true, anotherApp: Boolean = false
    ): ByteArray {
        val pkg = sequence(octet(packageName.toByteArray()), ASN1Integer(version))
        val apps = if (anotherApp) DERSet(arrayOf<ASN1Encodable>(pkg, pkg)) else DERSet(pkg)
        val app = sequence(apps, DERSet(octet(digest)))
        val sw = mutableListOf<ASN1Encodable>(field(709, octet(app.encoded)))
        val hw = mutableListOf<ASN1Encodable>(field(1, DERSet(ASN1Integer(2L))), field(2, ASN1Integer(3L)),
            field(702, ASN1Integer(origin)))
        if (duplicate) hw.add(field(702, ASN1Integer(0L)))
        val boot = sequence(octet(ByteArray(32) { 34 }), ASN1Boolean.getInstance(locked),
            ASN1Enumerated(state), octet(ByteArray(32) { 64 }))
        (if (hardwareBoot) hw else sw).add(field(704, boot))
        return sequence(ASN1Integer(300L), ASN1Enumerated(level), ASN1Integer(300L), ASN1Enumerated(level),
            octet(challenge), octet(byteArrayOf()), sequence(*sw.toTypedArray()), sequence(*hw.toTypedArray())).encoded
    }

    private fun cert(subject: String, pair: KeyPair, parent: String, authority: KeyPair,
                     serial: Long, ca: Boolean, description: ByteArray? = null): String {
        val builder = JcaX509v3CertificateBuilder(X500Name("CN=$parent"), BigInteger.valueOf(serial),
            Date(now - 60_000), Date(now + 60_000), X500Name("CN=$subject"), pair.public)
            .addExtension(Extension.basicConstraints, true, BasicConstraints(ca))
            .addExtension(Extension.keyUsage, true, KeyUsage(if (ca) KeyUsage.keyCertSign else KeyUsage.digitalSignature))
        if (description != null) builder.addExtension(ASN1ObjectIdentifier("1.3.6.1.4.1.11129.2.1.17"), false, description)
        val signer = JcaContentSignerBuilder("SHA256withECDSA").build(authority.private)
        return Base64.getEncoder().encodeToString(builder.build(signer).encoded)
    }

    private val anchor = cert("root", root, "root", root, 0x7a, true)
    private val intermediate = cert("issuer", issuer, "root", root, 0x7b, true)
    private fun message(description: ByteArray? = description(), middle: String = intermediate,
                        signature: String = DirectApproval.sign(device.private, binding),
                        signedBy: KeyPair = issuer): JSONObject {
        val leaf = cert("phone", device, "issuer", signedBy, 0x7c, false, description)
        return JSONObject().put("directChain", JSONArray().put(leaf).put(middle).put(anchor))
            .put("directProof", signature)
    }

    private inner class Rehearsal {
        val timeStart = 500L
        var clock = timeStart
        val address = "AA:BB:CC:DD:00:01"
        val owner = ControllerTrust("b".repeat(64), "a".repeat(64), true)
        val leases = AuthorizationSession()
        val initial = leases.authorize(address)
        var lease = initial
        val phone = ApprovalTestClient(address)
        val permit = OwnerPin.Permit(OwnerPin.Use.APPROVAL_TEST, clock + 30_000) { clock }
        val player = ApprovalRehearsal(initial, owner, permit, { clock }, { now }) {
            java.security.MessageDigest.getInstance("SHA-256").digest(it)
        }
        fun exchange(request: JSONObject): JSONObject =
            (player.receive(lease, owner, request) as ApprovalRehearsal.Reply).data
        fun generate(): ApprovalRehearsal.Check {
            val greeting = exchange(phone.begin())
            val proof = phone.received(greeting) as ApprovalTestClient.Generate
            assertNull(phone.code)
            val args = message(description(version = ApprovalTestProtocol.MIN_VERSION, challenge = proof.binding),
                signature = DirectApproval.sign(device.private, proof.binding))
            val req = phone.prove(args)
            assertNull(phone.code)
            val request = player.receive(lease, owner, req) as ApprovalRehearsal.Check
            assertArrayEquals(proof.binding, request.attempt.binding)
            validator().verify(request.attempt.request.getJSONObject("args"), request.attempt.binding, now, true)
            return request
        }
        fun code(): String {
            val verified = player.checked(lease, owner, generate(), true)
            assertSame(ApprovalTestClient.Display, phone.received(verified.data))
            assertFalse(player.hasTemporaryGrant)
            assertSame(ApprovalTestClient.Display, phone.received(exchange(phone.poll())))
            return checkNotNull(phone.code).also { assertTrue(it.matches(Regex("[0-9]{8}"))) }
        }
        fun wrong(code: String) = (if (code.first() == '0') "1" else "0") + code.drop(1)
        fun reconnect(code: String) {
            assertEquals(PairingWindow.Result.APPROVED, player.approve(lease, owner, code))
            assertTrue(player.hasTemporaryGrant)
            assertSame(ApprovalTestClient.Reconnect, phone.received(exchange(phone.poll())))
            assertNull(phone.code)
            assertTrue(phone.returning)
        }
        fun replaceLink() {
            player.lost(initial)
            leases.revoke(address)
            lease = leases.authorize(address)
            assertNotSame(initial, lease)
        }
    }

    @Test fun realPhoneAndPlayerRehearseWithoutAlteringControllerOrPin() {
        val test = Rehearsal()
        with(test) {
            val code = code()
            assertEquals(PairingWindow.Result.WRONG_CODE, player.approve(lease, owner, wrong(code)))
            assertFalse(player.hasTemporaryGrant)
            assertEquals(1, player.incorrect)
            reconnect(code)
            replaceLink()
            assertFalse(player.matches(initial, owner))
            assertTrue(player.matches(lease, owner))
            assertFalse(player.matches(lease, owner.copy(certificate = "c".repeat(64))))
            val challenge = exchange(phone.resume(address))
            val finish = phone.received(challenge) as ApprovalTestClient.Send
            val done = phone.received(exchange(finish.args)) as ApprovalTestClient.Passed
            assertTrue(done.wrongRejected)
            assertEquals(ApprovalRehearsal.Stage.PASSED, player.stage)
            assertFalse(player.hasTemporaryGrant)
            assertNull(phone.code)
            assertEquals(0L, player.remainingMs)
            assertEquals(listOf(lease), leases.snapshot())
            assertThrows(Exception::class.java) { exchange(finish.args) }
        }
    }

    @Test fun rehearsalRejectsAnUnapprovedCarrierMissingOrWrongPurposeAndReuse() {
        with(Rehearsal()) {
            fun openWith(trust: ControllerTrust, ticket: OwnerPin.Permit) =
                ApprovalRehearsal(initial, trust, ticket, { clock })
            val normal = OwnerPin.Permit(OwnerPin.Use.DIRECT, clock + 5_000) { clock }
            assertThrows(Exception::class.java) { openWith(owner, normal) }
            assertThrows(Exception::class.java) { openWith(owner, permit) }
            assertThrows(Exception::class.java) {
                openWith(owner.copy(approved = false),
                    OwnerPin.Permit(OwnerPin.Use.APPROVAL_TEST, clock + 5_000) { clock })
            }
            assertFalse(player.matches(leases.authorize("11:22:33:44:55:66"), owner))
            assertFalse(player.matches(lease, owner.copy(knownKey = "c".repeat(64))))
            clock += 60_000
            assertThrows(Exception::class.java) { exchange(phone.begin()) }
        }
    }

    @Test fun rehearsalDoesNotExposeCodeAfterBadHardwareProofOrOldBuild() {
        validator().verify(message(), binding, now)
        assertThrows(Exception::class.java) { validator().verify(message(), binding, now, true) }
        assertThrows(Exception::class.java) {
            validator().verify(message(description(version = 40)), binding, now, true)
        }
        with(Rehearsal()) {
            val denied = player.checked(lease, owner, generate(), false)
            assertTrue((phone.received(denied.data) as ApprovalTestClient.Stopped).unavailable)
            assertNull(phone.code)
            assertFalse(player.hasTemporaryGrant)
            assertTrue(player.terminal)
        }
    }

    @Test fun threeWrongCodesEndOnlyTheRehearsal() {
        with(Rehearsal()) {
            val bad = wrong(code())
            repeat(2) { assertEquals(PairingWindow.Result.WRONG_CODE, player.approve(lease, owner, bad)) }
            assertEquals(PairingWindow.Result.CLOSED, player.approve(lease, owner, bad))
            assertTrue(player.terminal)
            assertFalse(player.hasTemporaryGrant)
            assertTrue(leases.isCurrent(initial))
        }
    }

    @Test fun rehearsalMustLoseTheFirstSubscriptionAndReturnWithSameKey() {
        with(Rehearsal()) {
            reconnect(code())
            val resume = phone.resume(address)
            assertThrows(Exception::class.java) { exchange(resume) }
            replaceLink()
            val other = ApprovalTestClient(address).begin()
            assertThrows(Exception::class.java) { exchange(resume.put("key", other.getString("key"))) }
            player.close()
            assertFalse(player.hasTemporaryGrant)
        }
    }

    @Test fun rehearsalRejectsStaleCallbacksAndLosesGrantAtDeadlineOrCancellation() {
        with(Rehearsal()) {
            val verifying = generate()
            player.lost(initial)
            assertThrows(Exception::class.java) { player.checked(lease, owner, verifying, true) }
            assertFalse(player.hasTemporaryGrant)
        }
        with(Rehearsal()) {
            reconnect(code())
            clock += ApprovalTestProtocol.RECONNECT_MS
            player.lost(initial)
            assertTrue(player.terminal)
            assertFalse(player.hasTemporaryGrant)
        }
        with(Rehearsal()) {
            val value = code()
            player.approve(lease, owner, value)
            assertTrue(player.hasTemporaryGrant)
            assertEquals("ended", exchange(checkNotNull(phone.cancel())).getString("status"))
            assertFalse(player.hasTemporaryGrant)
            assertNull(phone.code)
        }
    }

    @Test fun innerKeyCannotDispatchPlaybackAndUsesSeparateHardwareBinding() {
        val key = identity()
        val client = AppAuthentication.Controller(key.public, key.private)
        val link = AuthenticatedLink(testOnly = true)
        val trust = ControllerTrust(InstallationRequest.fingerprint(key.public.encoded), "temporary", true)
        val hello = JSONObject().put("v", 1).put("id", "hello").put("type", "HELLO")
            .put("args", JSONObject().put("appAuth", AppAuthentication.VERSION)
                .put("appCert", InstallationRequest.VERSION).put("appKey", client.encodedKey))
        val response = link.read(hello.toString().toByteArray(), "test", trust, false) as AuthenticatedLink.Greeting
        client.begin(AppAuthentication.VERSION, response.data.getString("challenge"))
        assertFalse(client.testBinding().contentEquals(client.directBinding()))
        assertFalse(client.testBinding().contentEquals(client.directBinding(true)))
        for (op in listOf("SET_PLAYING", "GET_STATE", "REQUEST_CONTROL", "OWNER_CONFIRM", "APPROVAL_TEST")) {
            val args = JSONObject().put("v", 1).put("id", "one").put("type", op).put("hostEpoch", "test")
            val reply = link.read(client.sign(args.toString().toByteArray()), "test", trust, false)
            assertEquals("TEST_ONLY", (reply as AuthenticatedLink.Refused).reason)
        }
    }

    @Test fun completeSignedEnrollmentAndReconnectWithGeneratedHardwareEvidence() = hardwareEnrollment(false)
    @Test fun addPhoneStillRequiresAndroidHardwareBeforeShowingMatchingDigits() = hardwareEnrollment(true)

    private fun hardwareEnrollment(compare: Boolean) {
        val app = identity()
        val address = "AA:BB:CC:DD:00:01"
        val values = mutableMapOf<String, Any>()
        val store = ControllerApprovalStore({ values.toMap() }, { changes ->
            changes.forEach { (k, v) -> if (v == null) values.remove(k) else values[k] = v }
            true
        }, { now }, { data ->
            javax.crypto.Mac.getInstance("HmacSHA256").run {
                init(javax.crypto.spec.SecretKeySpec(signingIdentity, "HmacSHA256"))
                doFinal(data)
            }
        })
        val window = PairingWindow<String> { 1000L }
        if (compare) window.openPlayer(OwnerPin.Permit(OwnerPin.Use.PLAYER, 31_000L) { 1000L })
        else window.openDirect(OwnerPin.Permit(OwnerPin.Use.DIRECT, 31_000L) { 1000L })
        val epoch = "test-epoch"
        var id = 0
        fun body(op: String, args: JSONObject = JSONObject()) = JSONObject().put("v", 1)
            .put("id", "test-" + ++id).put("type", op).put("args", args)
            .put("hostEpoch", if (op == "HELLO") null else epoch).toString().toByteArray()
        val args = JSONObject().put("appAuth", "DAS1").put("appCert", "DIC1").put("directApproval", "DPA1")
        fun connect(link: AuthenticatedLink): AppAuthentication.Controller {
            val client = AppAuthentication.Controller(app.public, app.private)
            val hello = link.read(body("HELLO", args.put("appKey", client.encodedKey)), epoch, store.trust(address),
                window.remainingMs > 0, window.directTicket) as AuthenticatedLink.Greeting
            assertEquals(compare && window.directTicket != null, hello.data.optBoolean("compareCode"))
            if (window.directTicket != null) assertEquals("DPA1", hello.data.getString("directApproval"))
            client.begin("DAS1", hello.data.getString("challenge"))
            return client
        }
        val link = AuthenticatedLink()
        val phone = connect(link)
        val digest = phone.directBinding()
        val evidence = message(description(challenge = digest), signature = DirectApproval.sign(device.private, digest))
        val signed = phone.sign(body("AUTHORIZE", evidence))
        val attempt = link.read(signed, epoch, store.trust(address), true, window.directTicket) as AuthenticatedLink.Attest
        val checker = validator()
        assertThrows(Exception::class.java) { checker.verify(evidence, link.checkBinding(), now) }
        checker.verify(attempt.request.getJSONObject("args"), attempt.binding, now)
        assertNull(link.comparison(window.directTicket, store.trust(address)))
        link.acceptAttestation(attempt, window.directTicket)
        assertTrue(window.request(address, link))
        val request = window.pending!!
        val code = phone.verificationCode!!
        val wrong = if (code == "00000000") "99999999" else "00000000"
        fun enter(value: String): PairingWindow.Result {
            val key = if (compare) {
                val shown = checkNotNull(link.comparison(window.directTicket, store.trust(address)))
                assertEquals(code, shown.digits)
                assertNull(link.directPin(value, window.directTicket, store.trust(address)))
                link.confirmedKey(if (value == code) shown else AuthenticatedLink.Comparison(value),
                    window.directTicket, store.trust(address))
            } else link.directPin(value, window.directTicket, store.trust(address))
            return window.approve(request, link, true, true, key != null) {
                link.bindDirect(store.approveDirect(it, checkNotNull(key)))
            }
        }
        assertEquals(PairingWindow.Result.WRONG_CODE, enter(wrong))
        assertTrue(values.isEmpty())
        assertEquals(PairingWindow.Result.APPROVED, enter(code))
        assertEquals(setOf(address), values.keys)
        assertTrue(store.trust(address).direct)
        assertFalse(store.trust(address).onPlayer)
        assertFalse(store.hasAuthority)
        assertFalse((values.getValue(address) as String).contains(evidence.getString("directProof")))
        assertTrue(link.read(phone.sign(body("AUTHORIZE")), epoch, store.trust(address), false) is AuthenticatedLink.Verified)
        val fresh = AuthenticatedLink()
        val same = connect(fresh)
        assertThrows(Exception::class.java) { checker.verify(evidence, same.directBinding(), now) }
        assertTrue(fresh.read(same.sign(body("AUTHORIZE")), epoch, store.trust(address), false) is AuthenticatedLink.Verified)
        assertTrue(fresh.read(same.sign(body("GET_STATE")), epoch, store.trust(address), false) is AuthenticatedLink.Verified)
        store.revoke(address)
        assertTrue(fresh.read(same.sign(body("GET_STATE")), epoch, store.trust(address), false) is AuthenticatedLink.Refused)
    }

    @Test fun acceptsValidLockedTrustedHardwareAndChecksThePackagedPublicStatusList() {
        validator().verify(message(), binding, now)
        validator().verify(message(description(level = 2, version = 40)), binding, now)
        assertTrue(AndroidAppAttestation.status.first >= LocalDate.parse("2026-12-30"))
        assertTrue(AndroidAppAttestation.status.second.isNotEmpty())
        assertThrows(Exception::class.java) {
            AndroidAppAttestation(AndroidAppAttestation.googleRoots, AndroidAppAttestation.status.second, signingIdentity)
                .verify(message(), binding, now)
        }
    }

    @Test fun everyCertificateIncludingRootIsCheckedAndNoAppendedAttestationIsAccepted() {
        val input = message()
        for (serial in listOf("7a", "7b", "7c")) {
            assertThrows(Exception::class.java) { validator(setOf(serial)).verify(input, binding, now) }
        }
        for (at in listOf(now - 61_000, now + 61_000)) {
            assertThrows(Exception::class.java) { validator().verify(input, binding, at) }
        }
        val parent = cert("issuer", issuer, "root", root, 0x7b, true, description())
        assertThrows(Exception::class.java) { validator().verify(message(middle = parent), binding, now) }
        assertThrows(Exception::class.java) { validator().verify(message(signedBy = root), binding, now) }
        val nonCA = cert("issuer", issuer, "root", root, 0x7b, false)
        assertThrows(Exception::class.java) { validator().verify(message(middle = nonCA), binding, now) }
    }

    @Test fun wrongAppSignerUserBootChallengeSecurityLevelOrSourceIsDenied() {
        for (value in listOf(null, byteArrayOf(1, 2), description(digest = ByteArray(32)),
            description(packageName = "org.example.other"), description(version = 38),
            description(level = 0), description(challenge = binding.reversedArray()),
            description(locked = false), description(state = 1), description(state = 2),
            description(hardwareBoot = false), description(origin = 2), description(duplicate = true),
            description(anotherApp = true))) {
            assertThrows(Exception::class.java) { validator().verify(message(value), binding, now) }
        }
    }

    @Test fun proofMustMatchSessionAndKeyAndInputIsBounded() {
        val unrelated = DirectApproval.sign(identity().private, binding)
        assertThrows(Exception::class.java) { validator().verify(message(signature = unrelated), binding, now) }
        assertThrows(Exception::class.java) { validator().verify(message(), binding.reversedArray(), now) }
        val packet = message()
        val chain = packet.getJSONArray("directChain")
        chain.put(0, chain.getString(0) + " ")
        assertThrows(Exception::class.java) { validator().verify(packet, binding, now) }
        chain.put(0, "A".repeat(16_388))
        assertThrows(Exception::class.java) { validator().verify(packet, binding, now) }
        repeat(DirectApproval.MAX_CERTIFICATES) { chain.put(anchor) }
        assertThrows(Exception::class.java) { validator().verify(packet, binding, now) }
        assertThrows(Exception::class.java) { validator().verify(JSONObject(), binding, now) }
    }
}
