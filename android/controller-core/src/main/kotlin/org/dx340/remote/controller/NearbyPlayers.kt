package org.dx340.remote.controller

import java.util.UUID

/** A separate, foreground-only scan while an approved player is still connected.
 * A scan match is a choice, never an authorization or an automatic fallback. */
internal class NearbyPlayers {
    var ticket: String? = null; private set
    var phase: String? = null; private set
    private var current: String? = null
    // Keep the full active address in the native connection, never in the UI.
    val activeSuffix: String? get() = current?.replace(":", "")?.takeLast(6)
    private val choices = mutableSetOf<String>()

    fun begin(active: String): String {
        require(active.isNotBlank())
        clear()
        current = active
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
        return true
    }

    fun permits(search: String, active: String?, id: String) =
        ticket == search && current == active && id in choices

    fun clear() {
        choices.clear()
        ticket = null
        current = null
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
