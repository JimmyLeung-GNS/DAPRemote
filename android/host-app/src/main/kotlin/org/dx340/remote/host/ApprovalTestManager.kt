package org.dx340.remote.host

import android.os.Handler
import android.os.SystemClock
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.dx340.remote.protocol.AuthorizationSession.Lease
import org.json.JSONObject

/** Main-thread coordinator. Only a foreground player can start a test. */
internal class ApprovalTestManager(
    private val main: Handler,
    private val eligible: () -> Lease?,
    private val readTrust: (String) -> ControllerTrust,
    private val verify: (JSONObject, ByteArray, (Boolean) -> Unit) -> Unit,
    private val changed: () -> Unit
) {
    var active: ApprovalRehearsal? = null
        private set
    var feedback: String? = null
        private set
    private val expiry = Runnable { active?.let(::refresh) }

    fun start(lease: Lease, permit: OwnerPin.Permit): Boolean {
        if (active != null || eligible() !== lease) return false
        val test = runCatching {
            ApprovalRehearsal(lease, readTrust(lease.controller), permit, SystemClock::elapsedRealtime)
        }.getOrNull() ?: return false
        feedback = null
        active = test
        refresh(test)
        return true
    }

    private fun refresh(test: ApprovalRehearsal) {
        if (active !== test) return
        main.removeCallbacks(expiry)
        if (test.remainingMs <= 0L) {
            val passed = test.stage == ApprovalRehearsal.Stage.PASSED
            val rejected = test.incorrect > 0
            clear()
            feedback = if (passed) {
                "Test passed. The temporary phone reconnected. Its approval was removed." +
                    if (rejected) " A wrong code was also rejected." else ""
            } else "Test ended. No temporary approval remains."
        } else main.postDelayed(expiry, test.remainingMs)
        changed()
    }

    fun clear() {
        main.removeCallbacks(expiry)
        active?.close()
        active = null
        feedback = null
    }

    fun cancel(test: ApprovalRehearsal) {
        if (active !== test) return
        test.close()
        refresh(test)
    }

    fun disconnected(lease: Lease) {
        val test = active ?: return
        test.lost(lease)
        refresh(test)
    }

    fun approve(test: ApprovalRehearsal, code: String): PairingWindow.Result {
        if (test !== active) return PairingWindow.Result.DENIED
        val result = runCatching {
            val lease = checkNotNull(eligible())
            test.approve(lease, readTrust(lease.controller), code)
        }.getOrElse { test.close(); PairingWindow.Result.DENIED }
        refresh(test)
        return result
    }

    fun receive(lease: Lease, args: JSONObject, reply: (JSONObject) -> Unit) {
        val test = active
        fun stopped() = JSONObject().put("approvalTest", ApprovalTestProtocol.VERSION).put("status", "ended")
        if (test == null || lease !== eligible()) {
            reply(stopped())
            return
        }
        // Never let another controller or an old callback take over a local window.
        val answer = runCatching { test.receive(lease, readTrust(lease.controller), args) }
            .getOrElse { cancel(test); reply(stopped()); return }
        when (answer) {
            is ApprovalRehearsal.Reply -> {
                refresh(test)
                reply(answer.data)
            }
            is ApprovalRehearsal.Check -> {
                refresh(test)
                try {
                    verify(answer.attempt.request.getJSONObject("args"), answer.attempt.binding) { valid ->
                        val value = runCatching {
                            check(active === test && eligible() === lease)
                            test.checked(lease, readTrust(lease.controller), answer, valid).data
                        }.getOrElse { test.close(); stopped() }
                        refresh(test)
                        reply(value)
                    }
                } catch (_: Exception) {
                    cancel(test)
                    reply(stopped())
                }
            }
        }
    }
}
