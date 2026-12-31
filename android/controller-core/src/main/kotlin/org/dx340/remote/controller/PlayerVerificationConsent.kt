package org.dx340.remote.controller

/** Tapping the disclosed Add phone Connect action authorizes one Android
 * installation check on the next foreground comparison only. Background
 * reconnects and older players still need their own explicit confirmation. */
internal class PlayerVerificationConsent(private val now: () -> Long) {
    private var until: Long? = null
    fun begin() { until = now() + 60_000L }
    fun cancel() { until = null }
    fun consume(comparison: Boolean, hardwareRequested: Boolean, visible: Boolean): Boolean {
        val end = until ?: return false
        cancel()
        return visible && comparison && hardwareRequested && now() < end
    }
}
