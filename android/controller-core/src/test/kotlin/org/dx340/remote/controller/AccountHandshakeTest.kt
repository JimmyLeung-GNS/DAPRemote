package org.dx340.remote.controller

import org.junit.Assert.*
import org.junit.Test
import java.util.Base64

class AccountHandshakeTest {
    private var now = 100L
    private val session = AccountHandshake { now }
    private val challenge = Base64.getEncoder().encodeToString(ByteArray(32) { 9 })
    private val key = Base64.getEncoder().encodeToString(ByteArray(91) { 42 })
    private val placeholder = "DAC1|issued|expires|key|grant|proof"

    @Test fun connectConsentIsFreshVisibleAndSingleUse() {
        val consent = PlayerVerificationConsent { now }
        fun ready() = consent.consume(comparison = true, hardwareRequested = true, visible = true)
        assertFalse(ready())
        for (missing in 0..2) {
            consent.begin()
            assertFalse(consent.consume(missing != 0, missing != 1, missing != 2))
            assertFalse(ready())
        }
        consent.begin()
        consent.cancel()
        assertFalse(ready())
        consent.begin()
        now += 60_000L
        assertFalse(ready())
        consent.begin()
        assertTrue(ready())
        assertFalse(ready())
    }

    @Test fun oneProofPerPhoneSessionAndNoSilentFallback() {
        assertNull(session.offer())
        assertTrue(runCatching { session.receive("DAC1", false, false, challenge, key) }.isFailure)
        session.start()
        assertEquals("DAC1", session.offer())
        assertTrue(runCatching { session.offer() }.isFailure)
        for (answer in listOf(null, "DPA1", "DIC1")) {
            assertTrue(runCatching { session.receive(answer, false, false, challenge, key) }.isFailure)
        }
        assertTrue(runCatching { session.receive("DAC1", true, false, challenge, key) }.isFailure)
        assertTrue(runCatching { session.receive("DAC1", false, true, challenge, key) }.isFailure)
        session.receive("DAC1", false, false, challenge, key)
        assertEquals("$challenge|$key", session.binding)
        assertFalse(session.consume(key, placeholder))
        assertFalse(session.consume("$challenge|$key", "bad"))
        assertTrue(session.consume("$challenge|$key", placeholder))
        assertFalse(session.consume("$challenge|$key", placeholder))
        assertNull(session.binding)
        assertNull(session.offer())
    }

    @Test fun aCancelledOrExpiredSetupCannotReleaseAnotherProof() {
        session.start()
        session.offer()
        session.receive("DAC1", false, false, challenge, key)
        now += 120_000
        assertFalse(session.consume("$challenge|$key", placeholder))
        session.cancel()
        assertNull(session.binding)
        assertNull(session.offer())
    }
}
