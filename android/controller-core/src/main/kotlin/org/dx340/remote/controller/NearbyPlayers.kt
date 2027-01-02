package org.dx340.remote.controller

import java.util.UUID

/** A foreground-only scan beside an approved connection or a saved player wait.
 * A scan match is a choice, never an authorization or an automatic fallback. */
internal class NearbyPlayers(private val nowMs: () -> Long = { System.nanoTime() / 1_000_000 }) {
    companion object { const val RESULT_LIFETIME_MS = 60_000L }
    var ticket: String? = null; private set
    var phase: String? = null; private set
    private var completedAt: Long? = null
    private var current: String? = null
    private var waitTicket: String? = null
    // Keep the full active address in the native connection, never in the UI.
    val activeSuffix: String? get() = current?.replace(":", "")?.takeLast(6)
    private val choices = mutableSetOf<String>()

    fun begin(active: String, wait: String? = null): String {
        require(active.isNotBlank() && (wait == null || wait.isNotBlank()))
        clear()
        current = active
        waitTicket = wait
        phase = "searching"
        return UUID.randomUUID().toString().also { ticket = it }
    }

    fun offer(search: String, id: String) = search == ticket && phase == "searching" &&
        id.isNotBlank() && id != current && choices.add(id)

    fun finish(search: String, success: Boolean): Boolean {
        if (ticket != search || phase != "searching") return false
        if (!success) choices.clear()
        phase = when {
            !success -> "failed"
            choices.isEmpty() -> "empty"
            else -> "ready"
        }
        if (phase == "ready") completedAt = nowMs()
        return true
    }

    // Expire just the alternatives. Never cancel the saved link or start
    // another scan. A delayed timer must not leave stale taps actionable.
    private fun stale() = completedAt?.let { nowMs() - it >= RESULT_LIFETIME_MS } == true

    fun expire(search: String): Boolean {
        if (ticket != search || phase != "ready" || !stale()) return false
        phase = "expired"
        choices.clear()
        return true
    }

    fun permits(search: String, active: String?, id: String, wait: String? = null) =
        ticket == search && current == active && waitTicket == wait && id in choices && !stale()

    fun clear() {
        choices.clear()
        ticket = null
        completedAt = null
        current = null
        waitTicket = null
        phase = null
    }
}

/** Local recognition only. Use the existing cover partition, never a device
 * name, to recognize a previously approved player. No extra addresses stored. */
internal object RecentPlayers {
    private const val LIMIT = 8
    private val valid = Regex("[a-f0-9]{32}")

    fun scope(id: String): String = java.security.MessageDigest.getInstance("SHA-256")
        .digest("cover:$id".toByteArray()).take(16).joinToString("") { b -> "%02x".format(b.toInt() and 255) }

    fun afterGrant(history: String?, previous: String?, current: String): List<String> =
        (listOfNotNull(current, previous) + history.orEmpty().take(LIMIT * 33).split(','))
            .filter { valid.matches(it) }.distinct().take(LIMIT)
}
