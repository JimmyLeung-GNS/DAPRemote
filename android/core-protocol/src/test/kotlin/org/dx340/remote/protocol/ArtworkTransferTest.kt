package org.dx340.remote.protocol

import org.junit.Assert.*
import org.junit.Test

class ArtworkTransferTest {
    @Test fun onlyAnActivePageRequestsPriorityAndStopReleasesOnce() {
        val calls = mutableListOf<Boolean>()
        val transfer = ArtworkTransfer { calls.add(it) }
        transfer.beginPage()
        transfer.visible(true)
        assertTrue(transfer.active)
        assertTrue(calls.isEmpty())
        repeat(4) { transfer.beginPage() }
        transfer.visible(true)
        transfer.beginPage()
        assertEquals(listOf(true), calls)
        repeat(3) { transfer.visible(false) }
        transfer.beginPage()
        assertFalse(transfer.active)
        assertEquals(listOf(true, false), calls)
        transfer.visible(true)
        transfer.visible(false)
        transfer.visible(true)
        transfer.beginPage()
        transfer.visible(false)
        assertEquals(listOf(true, false, true, false), calls)
    }

    @Test fun priorityIsBestEffortAndARejectedHintNeverLoops() {
        var requests = 0
        val transfer = ArtworkTransfer {
            requests++
            when (requests) {
                1 -> false
                3 -> true
                else -> throw SecurityException()
            }
        }
        repeat(3) {
            transfer.visible(true)
            repeat(50) { transfer.beginPage() }
            assertTrue(transfer.active)
            transfer.visible(false)
            assertFalse(transfer.active)
        }
        assertEquals(4, requests)
    }
}
