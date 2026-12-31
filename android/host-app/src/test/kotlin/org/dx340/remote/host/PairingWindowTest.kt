package org.dx340.remote.host

import org.junit.Assert.*
import org.junit.Test

class PairingWindowTest {
    @Test fun aSavedPhoneMayLeaveAndReturnWhileOnlyTheWatchCanUseTheLiveCode() {
        window.openPlayer(OwnerPin.Permit(OwnerPin.Use.PLAYER, time + 1000) { time })
        val ticket = window.directTicket
        assertTrue(window.allowsSetup(connected = true))
        window.disconnected("phone", approvedPeer = true)
        assertSame(ticket, window.directTicket)
        assertTrue(window.request("watch", link))
        val request = window.pending!!
        assertTrue(window.keepOnJoin("phone"))
        assertFalse(window.keepOnJoin("watch"))
        assertFalse(window.request("second", Any()))
        window.disconnected("phone", approvedPeer = true)
        assertSame(request, window.pending)
        assertFalse(approve(request, Any()))
        assertTrue(approve(request))
        assertEquals(listOf("watch"), saved)
        assertFalse(window.allowsSetup(true))
        assertFalse(approve(request))
    }

    @Test fun lostCandidateExpiresAndOtherSetupMethodsStillRequireAnIdlePlayer() {
        window.openPlayer(OwnerPin.Permit(OwnerPin.Use.PLAYER, time + 1000) { time })
        assertTrue(window.request("watch", link))
        val stale = window.pending!!
        window.disconnected("watch")
        assertNull(window.directTicket)
        assertFalse(approve(stale))
        window.openPlayer(OwnerPin.Permit(OwnerPin.Use.PLAYER, time + 1000) { time })
        time += 60000
        assertFalse(window.allowsSetup(true))
        assertFalse(window.keepOnJoin("phone"))
        window.open()
        assertFalse(window.allowsSetup(true))
        assertTrue(window.allowsSetup(false))
        window.openDirect(OwnerPin.Permit(OwnerPin.Use.DIRECT, time + 1000) { time })
        assertFalse(window.allowsSetup(true))
        assertFalse(window.keepOnJoin("phone"))
    }

    private var time = 0L
    private val window = PairingWindow<String> { time }
    private val link = Any()
    private val saved = mutableListOf<String>()

    @Test fun aDirectWindowDiesOnDisconnectExpiryCancellationOrThreeMistakes() {
        fun start(): Any {
            window.openDirect(OwnerPin.Permit(OwnerPin.Use.DIRECT, time + 30_000) { time })
            assertTrue(window.request("phone", link))
            return checkNotNull(window.directTicket)
        }
        assertThrows(IllegalStateException::class.java) {
            window.openDirect(OwnerPin.Permit(OwnerPin.Use.CHANGE, time + 30_000) { time })
        }
        val first = start()
        val stale = window.pending!!
        window.disconnected("phone")
        assertNull(window.directTicket)
        assertFalse(approve(stale))
        assertNotSame(first, start())
        time += 60_000
        assertFalse(approve(window.pending!!))
        window.close()
        start()
        window.close()
        assertNull(window.directTicket)
        start()
        repeat(3) { i ->
            val result = window.approve(window.pending!!, link, true, true, false) { fail("No code match") }
            assertEquals(if (i == 2) PairingWindow.Result.CLOSED else PairingWindow.Result.WRONG_CODE, result)
        }
        assertNull(window.directTicket)
        assertTrue(saved.isEmpty())
    }
    private fun approve(request: PairingWindow.Request<String>, live: Any? = link,
                        bonded: Boolean = true, idle: Boolean = true) =
        window.approve(request, live, bonded, idle, codeMatches = true) { saved.add(it) } == PairingWindow.Result.APPROVED

    @Test fun wrongCodesCloseTheWindowEvenAcrossReconnectionsAndStaleButtonsDoNotCount() {
        fun wrong(request: PairingWindow.Request<String>) =
            window.approve(request, link, true, true, false) { fail("Must not save") }
        window.open()
        window.request("phone", link)
        val first = window.pending!!
        assertEquals(PairingWindow.Result.WRONG_CODE, wrong(first))
        window.disconnected("phone")
        window.request("phone", link)
        val next = window.pending!!
        assertEquals(PairingWindow.Result.DENIED, wrong(first))
        assertEquals(PairingWindow.Result.WRONG_CODE, wrong(next))
        assertEquals(PairingWindow.Result.CLOSED, wrong(next))
        assertFalse(approve(next))
        assertFalse(window.request("phone", link))
        window.open()
        window.request("phone", link)
        assertEquals(PairingWindow.Result.WRONG_CODE, wrong(window.pending!!))
        assertTrue(approve(window.pending!!))
    }

    @Test fun closedByDefaultAndExpiryIsCheckedEvenIfTimerNeverRuns() {
        assertFalse(window.request("phone", link))
        assertFalse(window.expired)
        window.open()
        assertFalse(window.request("phone", null))
        assertTrue(window.request("phone", link))
        val request = window.pending!!
        time = 60_000
        assertTrue(window.expired)
        assertFalse(approve(request))
        window.open()
        assertTrue(window.request("phone", link))
        assertFalse(approve(request))
        assertTrue(saved.isEmpty())
    }

    @Test fun onlyTheLiveBondedSubscriptionMayUseTheDisplayedApprovalOnce() {
        window.open()
        assertTrue(window.request("phone", link))
        val request = window.pending!!
        assertFalse(window.request("phone", link))
        assertFalse(window.request("other", Any()))
        assertSame(request, window.pending)
        assertFalse(approve(request, null))
        assertFalse(approve(request, Any()))
        assertFalse(approve(request, bonded = false))
        assertFalse(approve(request, idle = false))
        assertTrue(saved.isEmpty())
        time = 59_999
        assertTrue(approve(request))
        assertNull(window.pending)
        assertFalse(approve(request))
        assertFalse(window.request("other", Any()))
        assertEquals(listOf("phone"), saved)
    }

    @Test fun disconnectAndCancelInvalidateButtonsEvenForTheSameDevice() {
        window.open()
        window.request("phone", link)
        val first = window.pending!!
        window.disconnected("watch")
        assertSame(first, window.pending)
        window.disconnected("phone")
        val next = Any()
        assertTrue(window.request("phone", next))
        assertFalse(approve(first, next))
        assertFalse(approve(first, link))
        val second = window.pending!!
        window.close()
        assertFalse(window.expired)
        assertFalse(approve(second, next))
        assertFalse(window.request("phone", next))
        assertTrue(saved.isEmpty())
    }
}
