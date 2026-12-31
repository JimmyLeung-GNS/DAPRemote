package org.dx340.remote.host

import android.bluetooth.BluetoothDevice.BOND_BONDED
import android.bluetooth.BluetoothDevice.BOND_BONDING
import android.bluetooth.BluetoothDevice.BOND_NONE

/** A bond notification can end a session or remove trust, never grant access. */
internal enum class ControllerBondChange {
    NONE, DISCONNECT, REVOKE;

    companion object {
        fun resolve(previous: Int, current: Int, saved: Boolean, subscribed: Boolean): ControllerBondChange {
            if (current == BOND_NONE) return REVOKE
            if (current == BOND_BONDED && previous == BOND_NONE && saved) return REVOKE
            if (current != BOND_BONDING) return NONE

            // The DX340 emits BONDED -> BONDING -> BONDED when an already paired
            // phone connects. Its stored certificate must survive this refresh,
            // but an existing subscription and its proof must never span one.
            if (previous == BOND_BONDED) return if (subscribed) DISCONNECT else NONE
            // Unknown previous state is not evidence of continuity. Allow a
            // first-time phone to complete OS pairing in the local setup window.
            return if (saved || subscribed) REVOKE else NONE
        }
    }
}
