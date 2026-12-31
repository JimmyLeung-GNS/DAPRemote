package org.dx340.remote.host

import android.bluetooth.BluetoothDevice.BOND_BONDED
import android.bluetooth.BluetoothDevice.BOND_BONDING
import android.bluetooth.BluetoothDevice.BOND_NONE
import org.junit.Assert.assertEquals
import org.junit.Test

class ControllerBondChangeTest {
    private fun change(previous: Int, current: Int, saved: Boolean = true, subscribed: Boolean = false) =
        ControllerBondChange.resolve(previous, current, saved, subscribed)

    @Test fun pairedDx340ReconnectKeepsAWaitingOrApprovedInstallation() {
        repeat(3) {
            assertEquals(ControllerBondChange.NONE, change(BOND_BONDED, BOND_BONDING))
            assertEquals(ControllerBondChange.NONE, change(BOND_BONDING, BOND_BONDED))
        }
    }

    @Test fun encryptedSetupOrControllingSubscriptionMustStartAgainAfterRefresh() {
        for (saved in listOf(false, true)) {
            assertEquals(ControllerBondChange.DISCONNECT,
                change(BOND_BONDED, BOND_BONDING, saved, subscribed = true))
        }
    }

    @Test fun realUnpairAndNewPairingOrUnknownHistoryRetireOldTrust() {
        for (subscribed in listOf(false, true)) {
            for (from in listOf(-1, BOND_NONE, BOND_BONDING, BOND_BONDED)) {
                assertEquals(ControllerBondChange.REVOKE, change(from, BOND_NONE, subscribed = subscribed))
                if (from != BOND_BONDED)
                    assertEquals(ControllerBondChange.REVOKE, change(from, BOND_BONDING, subscribed = subscribed))
            }
            assertEquals(ControllerBondChange.REVOKE, change(BOND_NONE, BOND_BONDED, subscribed = subscribed))
        }
    }

    @Test fun firstPairingCanReachTheSignedSetupWithoutAnExistingGrant() {
        assertEquals(ControllerBondChange.NONE, change(BOND_NONE, BOND_BONDING, saved = false))
        assertEquals(ControllerBondChange.NONE, change(BOND_BONDING, BOND_BONDED, saved = false))
    }
}
