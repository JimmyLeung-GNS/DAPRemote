package org.dx340.remote.controller

import android.app.Activity
import android.app.Instrumentation
import android.content.Context
import android.os.Bundle
import org.dx340.remote.protocol.AppAuthentication
import java.security.KeyStore

/** An isolated library test APK. Run twice to verify AndroidKeyStore across process death.
 * Never uses a physical player, real Bluetooth address, network or production app preferences. */
class ControllerIdentityCheck : Instrumentation() {
    private var resume = false
    private var waitCheck: SavedWaitCheck.Scenario? = null
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        resume = arguments?.getString("mode") == "resume"
        waitCheck = SavedWaitCheck.Scenario.entries.firstOrNull { it.mode == arguments?.getString("mode") }
        start()
    }

    override fun onStart() {
        waitCheck?.let { return SavedWaitCheck(this).run(it) }
        val result = Bundle()
        val success = runCatching {
            val prefs = targetContext.getSharedPreferences("identity-test", Context.MODE_PRIVATE)
            val id = "isolated-player-1"
            val remote = ControllerIdentity.open(id)
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            check(store.getKey(ControllerIdentity.alias(id), null).encoded == null)
            val host = AppAuthentication.Player(remote.encodedKey)
            val saved = if (resume) checkNotNull(prefs.getString("pin", null)) else host.pin
            check(!host.trusted(saved))
            remote.begin(AppAuthentication.VERSION, host.challenge)
            val request = """{"v":1,"id":"check","type":"AUTHORIZE","hostEpoch":"test"}""".toByteArray()
            val packet = remote.sign(request)
            check(host.verify(packet).contentEquals(request))
            check(host.matchesCode(checkNotNull(remote.verificationCode)))
            check(host.trusted(saved))
            check(runCatching { host.verify(packet) }.isFailure)
            check(ControllerIdentity.open(id).encodedKey == remote.encodedKey)
            check(ControllerIdentity.open("isolated-player-2").encodedKey != remote.encodedKey)
            if (!resume) check(prefs.edit().putString("pin", host.pin).commit())
            result.putString("result", if (resume) "restored-and-verified" else "created-and-verified")
        }.onFailure { result.putString("failure", it.javaClass.simpleName) }.isSuccess
        finish(if (success) Activity.RESULT_OK else Activity.RESULT_CANCELED, result)
    }
}
