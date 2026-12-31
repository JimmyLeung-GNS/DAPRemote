package org.dx340.remote.host

import java.util.Base64
import org.dx340.remote.protocol.InstallationRequest
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ControllerApprovalStoreTest {
    private val data = JSONObject(javaClass.getResource("/installation.json")!!.readText())
    private fun field(name: String) = data.getString(name)
    private fun binary(name: String) = Base64.getDecoder().decode(field(name))
    private val id = "AA:00:00:00:00:01"
    private val other = "AA:00:00:00:00:02"
    private val proof = InstallationRequest.verify(field("appKey"), field("challenge"), field("proof"))
    private var time = field("checkedAt").toLong()
    private val preferences = mutableMapOf<String, Any>("unrelated" to true)
    private var fail = false
    private fun open() = ControllerApprovalStore({ preferences.toMap() }, { changes ->
        changes.forEach { (key, value) -> if (value == null) preferences.remove(key) else preferences[key] = value }
        !fail
    }, { time }, { bytes ->
        javax.crypto.Mac.getInstance("HmacSHA256").run {
            init(javax.crypto.spec.SecretKeySpec(ByteArray(32) { it.toByte() }, "HmacSHA256"))
            doFinal(bytes)
        }
    })
    private val store = open()
    private fun trust() = store.trustComputer(binary("root"), field("computerID").lowercase().chunked(4).joinToString(" "))
    private fun request() { trust(); store.request(id, proof) }
    private fun install() = store.install(binary("leaf"), proof.subject)
    private fun approve() = store.approve(id, proof.pin)

    @Test fun accountPhoneKeepsOriginalApprovalsAndDoesNotChangeTheOwner() {
        request()
        install()
        approve()
        val original = preferences.toMap()
        val owner = AccountAuthority.Verified("f".repeat(64), time, time + 6000)
        val stranger = AccountAuthority.Verified("e".repeat(64), time, time + 6000)
        val grant = store.approveDirect(other, "a".repeat(64), owner)
        assertEquals(owner.fingerprint, open().trust(other).accountOwner)
        assertTrue(open().trust(other).direct)
        assertFalse(open().trust(other).computerApproved)
        assertEquals(grant.pin, open().pin(other))
        assertThrows(IllegalStateException::class.java) { store.approveDirect(id, "b".repeat(64), owner) }
        val fresh = "AA:00:00:00:00:03"
        assertThrows(IllegalStateException::class.java) { store.approveDirect(fresh, "c".repeat(64), stranger) }
        assertTrue(store.accountMatches(owner))
        val record = preferences.getValue(other) as String
        preferences[other] = record.replace(owner.fingerprint, stranger.fingerprint)
        assertNull(open().pin(other))
        assertFalse(store.accountMatches(stranger))
        preferences[other] = record
        time += 6000
        assertFalse(store.accountMatches(owner))
        assertEquals(grant.pin, open().pin(other))
        store.revoke(other)
        assertEquals(original, preferences)
    }

    @Test fun onPlayerGrantIsScopedSealedAndKeepsTheTrustedComputerAndOtherPhones() {
        request()
        fun ticket() = PlayerWindow(OwnerPin.Permit(OwnerPin.Use.PLAYER, time + 20_000) { time })
        val key = "a".repeat(64)
        fun save(address: String) = store.approveDirect(address, key, player = ticket())
        assertThrows(IllegalStateException::class.java) { save(other) }
        install()
        assertThrows(IllegalStateException::class.java) { save(id) }
        approve()
        val original = preferences.toMap()
        assertThrows(IllegalStateException::class.java) { save(id) }
        preferences[other] = true // earlier paired address, not a grant
        fail = true
        assertThrows(IllegalStateException::class.java) { save(other) }
        assertEquals(true, preferences[other])
        assertNull(open().pin(other))
        fail = false
        val local = save(other)
        val raw = preferences.getValue(other) as String
        assertTrue(raw.startsWith("DPL1|"))
        assertEquals(local, open().trust(other))
        assertTrue(local.onPlayer)
        assertTrue(local.direct)
        assertFalse(local.computerApproved)
        assertEquals(key, local.pin)
        assertThrows(IllegalStateException::class.java) { save(other) }
        val moved = "AA:00:00:00:00:03"
        preferences[moved] = raw
        assertNull(open().pin(moved))
        preferences.remove(moved)
        for (wrong in listOf(raw.replace("DPL1","DPA1"), raw.replace(key,"b".repeat(64)), raw.dropLast(1))) {
            preferences[other] = wrong
            assertNull(open().pin(other))
        }
        preferences[other] = raw
        time = checkNotNull(local.expiresAt)
        assertNull(open().pin(other))
        time = field("checkedAt").toLong()
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.revoke(other))
        assertEquals(original, preferences)
        assertTrue(open().trust(id).computerApproved)
    }

    @Test fun directAndComputerGrantsCoexistAndRevokeIndependentlyAcrossReloads() {
        request()
        assertThrows(IllegalStateException::class.java) { store.approveDirect(other, proof.pin) }
        install()
        assertThrows(IllegalStateException::class.java) { store.approveDirect(id, proof.pin) }
        approve()
        val signed = preferences.toMap()
        val grant = store.approveDirect(other, "a".repeat(64))
        assertTrue(grant.approved && grant.direct)
        assertEquals(grant, open().trust(other))
        assertEquals(proof.pin, open().pin(id))
        assertFalse(open().trust(id).direct)
        assertThrows(IllegalStateException::class.java) { store.approveDirect(id, proof.pin) }
        assertThrows(IllegalStateException::class.java) { store.approveDirect(other, "b".repeat(64)) }
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.revoke(other))
        assertEquals(signed, preferences)
        assertNotEquals(grant.certificate, store.approveDirect(other, "a".repeat(64)).certificate)
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.revoke(id))
        assertTrue(open().trust(other).approved)
        assertTrue(open().ready())
        assertFalse(open().hasComputerRecords)
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.removeComputer())
        assertTrue(open().trust(other).approved)
        trust()
        assertTrue(open().trust(other).approved)
    }

    @Test fun movingOrEditingSealedApprovalsOrRollingBackTheClockCannotAuthorize() {
        val grant = store.approveDirect(id, proof.pin)
        val raw = preferences.getValue(id) as String
        preferences[other] = raw
        assertNull(store.pin(other))
        assertEquals(grant.pin, store.pin(id))
        for (tamper in listOf(raw.dropLast(1), raw.replace(proof.pin, "f".repeat(64)),
            raw.replace(time.toString(), (time - 1L).toString()), raw + "=", "DPA1|broken")) {
            preferences[id] = tamper
            assertNull(store.pin(id))
            assertNull(open().pin(id))
        }
        preferences[id] = raw
        time--
        assertNull(store.pin(id))
        time = grant.expiresAt!! - 1L
        assertEquals(grant.pin, store.pin(id))
        time++
        assertNull(store.pin(id))
        assertNull(open().pin(id))
    }

    @Test fun writeFailureCannotActivateARecordOrLoseLegacyData() {
        preferences[other] = true
        val original = preferences.toMap()
        fail = true
        for (address in listOf(other, id)) {
            assertThrows(IllegalStateException::class.java) { store.approveDirect(address, proof.pin) }
            assertEquals(original, preferences)
            assertNull(open().pin(address))
        }
    }

    @Test fun rootRequiresIndependentIdentificationAndExplicitRemovalToRotate() {
        assertThrows(Exception::class.java) { store.request(id, proof) }
        for (wrong in listOf("", "A".repeat(32), field("computerID").dropLast(1))) {
            assertThrows(Exception::class.java) { store.trustComputer(binary("root"), wrong) }
            assertFalse(store.hasAuthority)
        }
        trust()
        assertTrue(open().ready())
        assertThrows(Exception::class.java) { trust() }
        assertThrows(Exception::class.java) {
            store.trustComputer(binary("otherRoot"), InstallationRequest.displayID(binary("otherRoot")))
        }
        store.request(id, proof)
        assertThrows(Exception::class.java) { store.removeComputer() }
        install()
        assertThrows(Exception::class.java) { store.removeComputer() }
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.revokeAll())
        assertTrue(store.ready())
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.removeComputer())
        assertEquals(mapOf("unrelated" to true), preferences)
    }

    @Test fun publicRequestHasExactlyTheFiveIssuerFieldsAndCannotBeSilentlyReplaced() {
        request()
        val pending = open().pending()!!
        val export = open().exportRequest(pending.request.subject)
        val json = JSONObject(String(export))
        val keys = setOf("format", "authority", "appKey", "challenge", "proof")
        assertEquals(keys, json.keySet())
        for (key in keys) assertEquals(field(key), json.getString(key))
        assertThrows(Exception::class.java) { store.request(other, proof) }
        assertThrows(Exception::class.java) { store.exportRequest("old") }
        assertThrows(Exception::class.java) { store.discardRequest("old") }
        assertThrows(Exception::class.java) { store.install(binary("leaf"), "old") }
        assertThrows(Exception::class.java) { store.install(binary("root"), proof.subject) }
        store.request(id, proof)
        assertEquals(proof.subject, store.pending()!!.request.subject)
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.discardRequest(proof.subject))
        assertThrows(Exception::class.java) { install() }
        assertFalse(store.hasApproved())
    }

    @Test fun legacyApprovalAndCertificateAloneAreInertAcrossRestart() {
        preferences[id] = true
        preferences[other] = "d".repeat(64)
        assertFalse(store.hasApproved())
        assertEquals(setOf(id, other), store.identities())
        request()
        assertThrows(Exception::class.java) { approve() }
        install()
        assertTrue(open().trust(id).certificate != null)
        assertFalse(store.hasRequest)
        assertFalse(open().hasApproved())
        assertThrows(Exception::class.java) { store.approve(id, "c".repeat(64)) }
        approve()
        assertEquals(proof.pin, open().pin(id))
        assertThrows(Exception::class.java) { store.request(other, proof) }
        assertThrows(Exception::class.java) { install() }
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.revoke(id))
        assertNull(open().pin(id))
        assertNull(store.trust(id).certificate)
        assertThrows(Exception::class.java) { install() }
        assertThrows(Exception::class.java) { approve() }
        assertEquals(setOf(other), store.identities())
    }

    @Test fun cachedVerificationCannotOutliveExpiryStorageChangesOrBondRemoval() {
        request(); install(); approve()
        assertTrue(store.hasApproved())
        val saved = preferences.getValue(id)
        time = field("expiresAt").toLong() + 1
        assertFalse(store.hasApproved())
        assertNull(open().trust(id).certificate)
        assertEquals(proof.pin, store.trust(id).knownKey)
        assertTrue(store.ready())
        store.request(id, proof)
        assertTrue(store.hasRequest)
        assertEquals(ControllerApprovalStore.Removal.UNCHANGED, store.retainBonded(null))
        assertEquals(ControllerApprovalStore.Removal.REMOVED, store.retainBonded(setOf(other)))
        assertFalse(store.hasRequest)
        assertTrue(store.identities().isEmpty())
        time = field("checkedAt").toLong()
        preferences[id] = saved
        assertTrue(store.hasApproved())
        preferences[id] = saved.toString().dropLast(2)
        assertNull(store.pin(id))
        preferences[id] = saved
        preferences["installation-authority"] = field("otherRoot")
        assertFalse(store.hasApproved())
        preferences["installation-authority"] = "corrupt"
        assertFalse(store.ready())
        assertFalse(store.hasApproved())
        assertThrows(Exception::class.java) { trust() }
    }

    @Test fun failedDiskWritesNeverLeaveNewTrustInMemory() {
        fail = true
        assertThrows(Exception::class.java) { trust() }
        assertFalse(store.hasAuthority)
        fail = false
        request()
        fail = true
        assertThrows(Exception::class.java) { install() }
        assertTrue(store.hasRequest)
        assertNull(store.trust(id).certificate)
        fail = false
        install()
        fail = true
        assertThrows(Exception::class.java) { approve() }
        assertFalse(store.hasApproved())
        assertFalse(open().hasApproved())
        assertEquals(ControllerApprovalStore.Removal.FAILED, store.revoke(id))
    }
}
