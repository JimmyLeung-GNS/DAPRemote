package org.dx340.remote.controller

import android.os.Handler
import android.os.SystemClock
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.json.JSONObject

/** Foreground-only transactions. Retiring the ordinary BLE link is the only
 * transition allowed to carry a test key across a disconnect. */
internal class ApprovalTestSession(
    private val main: Handler,
    private val eligible: () -> String?,
    private val send: (JSONObject) -> Unit,
    private val reconnect: (String) -> Unit,
    private val changed: () -> Unit
) {
    private var client: ApprovalTestClient? = null
    private var deadline = 0L
    private val expiry = Runnable { stop("Test timed out. Start again on your player.") }
    private val poll = Runnable { runCurrent { transmit(it, it.poll()) } }
    val active get() = client != null
    val step get() = client?.step
    val code get() = client?.code?.takeIf { SystemClock.elapsedRealtime() < deadline }
    var feedback: String? = null
        private set

    private fun arm() {
        main.removeCallbacks(expiry)
        deadline = SystemClock.elapsedRealtime() + ApprovalTestProtocol.RECONNECT_MS
        main.postDelayed(expiry, ApprovalTestProtocol.RECONNECT_MS)
    }

    private fun clear() {
        main.removeCallbacks(expiry)
        main.removeCallbacks(poll)
        client = null
        deadline = 0
        feedback = null
    }

    private fun stop(message: String, tellPlayer: Boolean = true) {
        val test = client ?: return
        clear()
        feedback = message
        if (tellPlayer && test.address == eligible()) {
            // A dropped cancellation is also bounded by the player's own deadline.
            runCatching { test.cancel()?.let(send) }
        }
        changed()
    }

    fun cancel() = stop("Test cancelled. Your saved approval is unchanged.")
    fun failed() = stop("Test interrupted. Check the player and start again.", tellPlayer = false)

    fun lost() {
        if (client?.returning != true) clear()
    }

    private fun runCurrent(block: (ApprovalTestClient) -> Unit) {
        val test = client ?: return
        try {
            check(SystemClock.elapsedRealtime() < deadline && test.address == eligible())
            block(test)
        } catch (_: Exception) {
            if (client === test) stop("Test interrupted. Check the player and start again.")
        }
    }

    private fun transmit(test: ApprovalTestClient, args: JSONObject) {
        check(test === client && test.address == eligible())
        send(args)
    }

    fun start() {
        check(!active)
        val test = ApprovalTestClient(checkNotNull(eligible()))
        feedback = null
        client = test
        arm()
        runCurrent { transmit(it, it.begin()) }
    }

    fun granted() {
        if (client?.returning == true) runCurrent { transmit(it, it.resume(checkNotNull(eligible()))) }
    }

    fun received(data: JSONObject) = runCurrent { test ->
        when (val action = test.received(data)) {
            is ApprovalTestClient.Generate -> {
                Thread({
                    val proof = runCatching { AndroidInstallationProof.generate(action.binding) }.getOrNull()
                    main.post {
                        if (test !== client) return@post
                        if (proof == null) stop("This phone couldn’t create a hardware proof. Your approval is unchanged.")
                        else runCurrent { transmit(it, it.prove(proof)) }
                    }
                }, "RemoteApprovalTest").start()
            }
            ApprovalTestClient.Display -> main.postDelayed(poll, 1_500L)
            ApprovalTestClient.Reconnect -> {
                arm()
                // Leave the receive callback before retiring its GATT connection.
                main.post {
                    if (client === test) runCurrent { reconnect(it.address) }
                }
            }
            is ApprovalTestClient.Send -> transmit(test, action.args)
            is ApprovalTestClient.Passed -> stop(
                "Test passed. The player verified the temporary phone after reconnecting and removed its approval." +
                    if (action.wrongRejected) " It also rejected a wrong code." else "",
                tellPlayer = false)
            is ApprovalTestClient.Stopped -> stop(if (action.unavailable)
                "The player couldn’t verify this Android app. Your saved approval is unchanged."
                else "Test closed. Tap Test phone approval on the player first and enter your owner PIN there.",
                tellPlayer = false)
        }
    }
}
