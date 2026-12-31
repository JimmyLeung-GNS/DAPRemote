package org.dx340.remote.protocol

/** Approved controllers may share the player. Only one newcomer may join through a locally opened window. */
object PeerAdmission {
    const val MAX_CONTROLLERS = 8

    fun allowed(existing: Int, approved: Boolean, bonded: Boolean, pairingOpen: Boolean,
                draining: Boolean = false, controlling: Int = 0): Boolean =
        !draining && existing in 0 until MAX_CONTROLLERS &&
            (if (approved) bonded else pairingOpen && canInvite(existing, controlling))

    /** No outstanding bootstrap, revoked or unverified link can count as a controller. */
    fun canInvite(existing: Int, controlling: Int) =
        existing in 0 until MAX_CONTROLLERS && existing == controlling
}
