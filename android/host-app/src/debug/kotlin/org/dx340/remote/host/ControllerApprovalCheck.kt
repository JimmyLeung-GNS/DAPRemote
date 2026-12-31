package org.dx340.remote.host

import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import org.dx340.remote.host.ControllerApprovalStore.Removal
import android.os.Looper
import android.util.Xml
import org.dx340.remote.protocol.InstallationRequest
import java.util.Base64
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.util.UUID

/** Real Android preference operations with synthetic IDs in an isolated file, never live approvals. */
class ControllerApprovalCheck(private val context: Context) {
    fun run(): JSONObject {
        check(Looper.myLooper() != Looper.getMainLooper()) { "CHECK_REQUIRES_WORKER_THREAD" }
        val original = context.getSharedPreferences("controllers", Context.MODE_PRIVATE).all.toMap()
        val name = "controller-approval-probe-${UUID.randomUUID()}"
        val preferences = context.getSharedPreferences(name, Context.MODE_PRIVATE)
        val fixtureData = JSONObject(context.assets.open("installation.json").bufferedReader().use { it.readText() })
        val store = ControllerApprovalStore(context, name) { fixtureData.getString("checkedAt").toLong() }
        val proof = InstallationRequest.verify(fixtureData.getString("appKey"),
            fixtureData.getString("challenge"), fixtureData.getString("proof"))
        val leaf = Base64.getDecoder().decode(fixtureData.getString("leaf"))
        fun certify(address: String) {
            store.request(address, proof)
            check(store.pin(address) == null && store.hasRequest)
            store.install(leaf, proof.subject)
            check(store.pin(address) == null && !store.hasRequest)
            store.approve(address, proof.pin)
        }
        val ids = (0..8).map { "AA:00:00:00:00:%02X".format(it) }
        fun diskIdentities(): Set<String> {
            // Read immediately. No extra editor or flush can hide a deferred removal.
            val result = mutableSetOf<String>()
            File(context.dataDir, "shared_prefs/$name.xml").inputStream().use { input ->
                val parser = Xml.newPullParser().apply { setInput(input, "UTF-8") }
                while (parser.next() != XmlPullParser.END_DOCUMENT) {
                    if (parser.eventType == XmlPullParser.START_TAG && parser.name == "string" && parser.getAttributeValue(null, "name") in ids) {
                        result += parser.getAttributeValue(null, "name")
                    }
                }
            }
            return result
        }
        val report = JSONObject().put("kind", "isolated-Android-approval-preferences-with-synthetic-identities-no-bonds-no-BLE")
        try {
            check(preferences.edit().putString("fixture-note", "preserve unrelated values").commit())
            val key = proof.pin
            check(preferences.edit().putBoolean(ids.first(), true).commit())
            check(ids.first() in store.identities() && store.pin(ids.first()) == null && !store.hasApproved())
            check(runCatching { store.approve(ids.first(), key) }.isFailure)
            store.trustComputer(Base64.getDecoder().decode(fixtureData.getString("root")),
                fixtureData.getString("computerID"))
            // Reuse public test bytes across synthetic addresses only. Real BLE links have fresh nonces.
            ids.take(8).forEach(::certify)
            store.approve(ids.first(), key)
            check(ControllerApprovalStore(context, name) { fixtureData.getString("checkedAt").toLong() }
                .pin(ids.first()) == key)
            check(store.pin(ids.first()) == key && store.hasApproved())
            check(runCatching { store.approve(ids.first(), "b".repeat(64)) }.exceptionOrNull()?.message == "APP_KEY_CHANGED")
            check(store.pin(ids.first()) == key)
            check(store.identities() == ids.take(8).toSet() && diskIdentities() == ids.take(8).toSet())
            check(runCatching { store.request(ids.last(), proof) }.exceptionOrNull()?.message == "CONTROLLER_LIMIT")
            check(runCatching { store.approve("invalid-identity", key) }.exceptionOrNull()?.message == "INVALID_CONTROLLER")
            val removed = ids[3]
            // Simulate failed persistence only in a wrapper of this disposable file.
            // Never invoke service shutdown or modify real host settings in a probe.
            val failedWrites = object : SharedPreferences by preferences {
                @android.annotation.SuppressLint("CommitPrefEdits") // Deliberately discard this test editor.
                override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor by preferences.edit() {
                    override fun commit() = false
                }
            }
            val fixture = object : ContextWrapper(context) {
                override fun getSharedPreferences(file: String, mode: Int): SharedPreferences {
                    check(file == name)
                    return failedWrites
                }
            }
            val failing = ControllerApprovalStore(fixture, name)
            check(failing.revoke(removed) == Removal.FAILED && failing.revokeAll() == Removal.FAILED)
            check(failing.retainBonded(emptySet()) == Removal.FAILED)
            check(store.identities() == diskIdentities() && removed in store.identities())
            check(store.revoke(removed) == Removal.REMOVED)
            val remaining = ids.take(8).toSet() - removed
            check(store.identities() == remaining && diskIdentities() == remaining) { "UNRELATED_APPROVAL_CHANGED" }
            check(store.revoke("AA:00:00:00:00:FF") == Removal.UNCHANGED && store.identities() == remaining)
            certify(ids.last())
            val beforeUnknown = store.identities()
            check(store.retainBonded(null) == Removal.UNCHANGED)
            check(store.identities() == beforeUnknown && diskIdentities() == beforeUnknown) { "UNKNOWN_BOND_STATE_REMOVED_APPROVALS" }
            val retained = setOf(ids[0], ids[1], ids.last())
            check(store.retainBonded(retained) == Removal.REMOVED)
            check(store.identities() == retained && diskIdentities() == retained)
            check(store.revokeAll() == Removal.REMOVED)
            check(store.identities().isEmpty() && diskIdentities().isEmpty())
            check(store.ready() && store.removeComputer() == Removal.REMOVED && !store.hasAuthority)
            check(preferences.getString("fixture-note", "") == "preserve unrelated values")
            check(context.getSharedPreferences("controllers", Context.MODE_PRIVATE).all == original) { "LIVE_APPROVAL_PREFERENCES_CHANGED" }
            report.put("passed", true).put("otherApprovalsPreserved", 7).put("diskAfterTargetRevoke", remaining.size)
                .put("failedRemovalDetected", true).put("legacyApprovalRequiresVerification", true)
                .put("offlineCertificateValidated", true).put("separateApprovalRequired", true)
                .put("capacityAndInvalidIdentityRejected", true).put("unknownIdentityNoOp", true)
                .put("unknownBondSnapshotPreservedApprovals", true)
                .put("fixtureRetainAndRevokeAllPreservedUnrelatedValue", true).put("productionPreferencesUnchanged", true)
        } finally {
            check(context.deleteSharedPreferences(name)) { "FIXTURE_CLEANUP_FAILED" }
        }
        return report.put("temporaryPreferencesDeleted", true)
    }
}
