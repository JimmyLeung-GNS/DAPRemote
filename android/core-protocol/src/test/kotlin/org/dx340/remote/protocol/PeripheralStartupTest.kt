package org.dx340.remote.protocol

import org.junit.Assert.*
import org.junit.Test

class PeripheralStartupTest {
    private lateinit var timeout: () -> Unit
    private var cancellations = 0
    private val failures = mutableListOf<Pair<String, Boolean>>()
    private fun startup() = PeripheralStartup({ delay, block ->
        assertEquals(10_000L, delay)
        timeout = block
        val cancel: () -> Unit = { cancellations++ }
        cancel
    }, { reason, retry -> failures += reason to retry }).also { it.start() }

    @Test fun missingRegistrationOrAdvertisingFailsOnceAndRejectsLateCallbacks() {
        for (registered in listOf(false, true)) {
            val state = startup()
            if (registered) assertTrue(state.registered())
            assertFalse(state.ready)
            timeout(); timeout()
            assertFalse(state.registered())
            assertFalse(state.advertised())
            assertFalse(state.ready)
        }
        assertEquals(listOf("BLE_START_TIMEOUT:REGISTERING" to true, "BLE_START_TIMEOUT:ADVERTISING" to true), failures)
        assertEquals(2, cancellations)
    }

    @Test fun onlyOrderedCallbacksEnableAndStopIsFinal() {
        val state = startup()
        assertFalse(state.advertised())
        assertTrue(state.registered())
        assertFalse(state.registered())
        assertTrue(state.advertised())
        timeout(); state.fail("STALE")
        assertTrue(state.ready)
        state.close()
        assertFalse(state.ready)
        assertEquals(1, cancellations)
        assertTrue(failures.isEmpty())
    }

    @Test fun onlyAnActiveAdvertiserCanProveAnUnsupportedRadio() {
        val a = startup()
        a.unsupportedAdvertiser("EARLY")
        assertFalse(a.advertisingUnsupported)
        assertTrue(a.registered())
        a.unsupportedAdvertiser("UNSUPPORTED")
        timeout()
        assertTrue(a.advertisingUnsupported)
        assertFalse(a.advertised())
        assertEquals(listOf("UNSUPPORTED" to false), failures)

        val b = startup()
        assertTrue(b.registered())
        assertTrue(b.advertised())
        b.unsupportedAdvertiser("LATE")
        assertTrue(b.ready)
        assertFalse(b.advertisingUnsupported)
        b.close()
        val c = startup()
        c.fail("ADVERTISER_UNAVAILABLE")
        c.unsupportedAdvertiser("OLD")
        assertFalse(c.advertisingUnsupported)
        assertEquals("ADVERTISER_UNAVAILABLE" to true, failures.last())
    }

    @Test fun unsupportedHardwareDoesNotRetryAndStopCancelsPendingStart() {
        val a = startup()
        a.registered()
        a.fail("UNSUPPORTED", false)
        a.fail("DUPLICATE")
        val b = startup()
        b.close(); timeout()
        assertFalse(b.registered())
        assertEquals(listOf("UNSUPPORTED" to false), failures)
        assertEquals(2, cancellations)
    }
}
