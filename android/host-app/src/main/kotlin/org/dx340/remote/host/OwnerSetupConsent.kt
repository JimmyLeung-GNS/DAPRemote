package org.dx340.remote.host

import java.util.UUID

/** One foreground request to enable the first local owner PIN on an already
 * provisioned player. A remote can corroborate it, never open it or set a PIN. */
internal class OwnerSetupConsent<T : Any>(private val now: () -> Long) {
    class Ticket<T : Any>(val lease: T, val deadline: Long) {
        internal val nonce = UUID.randomUUID().toString()
        internal var confirmed = false
    }
    private var active: Ticket<T>? = null

    fun begin(lease: T) = Ticket(lease, now() + 60_000L).also { active = it }
    fun clear() { active = null }
    fun cancel(ticket: Ticket<T>) { if (active === ticket) clear() }
    fun disconnected(lease: T) { if (lease === active?.lease) clear() }
    fun current(ticket: Ticket<T>, lease: T?) = active === ticket && ticket.lease === lease &&
        ticket.deadline - now() in 1L..60_000L
    fun challenge(lease: T): String = active?.takeIf { current(it, lease) && !it.confirmed }?.nonce
        ?: error("OPEN_OWNER_SETUP")
    fun confirm(lease: T, nonce: String) {
        check(challenge(lease) == nonce) { "OPEN_OWNER_SETUP" }
        checkNotNull(active).confirmed = true
    }
    fun consume(ticket: Ticket<T>, lease: T?): Boolean {
        if (!current(ticket, lease) || !ticket.confirmed) return false
        clear()
        return true
    }
}
