package org.dx340.remote.protocol

/** Approved controllers may share the player. Enrollment still needs an empty, locally opened window. */
object PeerAdmission {
    const val MAX_CONTROLLERS = 8

    fun allowed(existing: Int, approved: Boolean, bonded: Boolean, pairingOpen: Boolean,
                draining: Boolean = false): Boolean =
        !draining && existing in 0 until MAX_CONTROLLERS &&
            (if (approved) bonded else existing == 0 && pairingOpen)
}
