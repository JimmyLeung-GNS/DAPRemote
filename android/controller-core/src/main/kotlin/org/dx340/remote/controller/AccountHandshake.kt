package org.dx340.remote.controller

import org.dx340.remote.protocol.DirectApproval

/** Only for the next explicit setup. Not part of saved reconnect state. */
internal class AccountHandshake(private val now: () -> Long) {
    private var deadline: Long? = null
    private var offered = false
    var binding: String? = null
        private set
    val pending get() = deadline != null

    fun start() {
        cancel()
        deadline = now() + 120_000
    }

    fun cancel() {
        deadline = null
        binding = null
        offered = false
    }

    fun offer(): String? {
        val end = deadline ?: return null
        check(now() < end && !offered)
        offered = true
        return "DAC1"
    }

    fun receive(answer: Any?, certificate: Boolean, direct: Boolean, nonce: String, key: String) {
        val end = deadline
        if (end == null) {
            require(answer == null)
            return
        }
        check(now() < end && offered && binding == null)
        require(answer == "DAC1" && !certificate && !direct)
        DirectApproval.decode(nonce, 32..32)
        DirectApproval.decode(key, 91..91)
        binding = "$nonce|$key"
    }

    fun consume(expected: String, proof: String): Boolean {
        val end = deadline ?: return false
        if (now() >= end || binding != expected || proof.length > 340 ||
            !proof.startsWith("DAC1|") || proof.count { it == '|' } != 5) return false
        cancel()
        return true
    }
}
