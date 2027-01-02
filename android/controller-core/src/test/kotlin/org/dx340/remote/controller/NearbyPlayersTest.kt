package org.dx340.remote.controller

import org.junit.Assert.*
import org.junit.Test

class NearbyPlayersTest {
    @Test fun staleTapFailsBeforeExpiryCallbackAndOldTimerCannotEraseNewScan() {
        for (wait in listOf(null, "wait")) {
            var now = 172L
            val picker = NearbyPlayers { now }
            val first = picker.begin("active", wait)
            assertTrue(picker.offer(first, "other"))
            assertTrue(picker.finish(first, true))
            now += 59_999
            assertFalse(picker.expire(first))
            assertTrue(picker.permits(first, "active", "other", wait))
            now++
            assertFalse(picker.permits(first, "active", "other", wait))
            assertTrue(picker.expire(first))
            assertEquals("expired", picker.phase)
            assertFalse(picker.offer(first, "late"))
            val second = picker.begin("active", wait)
            assertTrue(picker.offer(second, "other"))
            assertTrue(picker.permits(second, "active", "other", wait))
            assertTrue(picker.finish(second, true))
            now += 60_001
            assertFalse(picker.expire(first))
            assertEquals("ready", picker.phase)
            assertTrue(picker.expire(second))
            assertFalse(picker.expire(second))
        }
    }

    @Test fun recoveryOrAnotherWaitInvalidatesASelectionEvenForTheSamePlayer() {
        val picker = NearbyPlayers()
        val scan = picker.begin("DX340-id", wait = "first-wait")
        assertFalse(picker.offer(scan, "DX340-id"))
        assertTrue(picker.offer(scan, "DX180-id"))
        assertTrue(picker.permits(scan, "DX340-id", "DX180-id", "first-wait"))
        assertFalse(picker.permits(scan, "DX340-id", "DX180-id"))
        assertFalse(picker.permits(scan, "DX340-id", "DX180-id", "next-wait"))
        assertFalse(picker.permits(scan, "different", "DX180-id", "first-wait"))
        assertTrue(picker.finish(scan, true))
        assertTrue(picker.permits(scan, "DX340-id", "DX180-id", "first-wait"))
        picker.clear()
        assertFalse(picker.permits(scan, "DX340-id", "DX180-id", "first-wait"))
        val live = picker.begin("DX340-id")
        assertTrue(picker.offer(live, "DX180-id"))
        assertFalse(picker.permits(live, "DX340-id", "DX180-id", "first-wait"))
        assertTrue(picker.permits(live, "DX340-id", "DX180-id"))
    }

    @Test fun onlyShowTheLastThreeBytesWhileChoosing() {
        val picker = NearbyPlayers()
        assertNull(picker.activeSuffix)
        picker.begin("11:22:33:44:55:66")
        assertEquals("445566", picker.activeSuffix)
        picker.clear()
        assertNull(picker.activeSuffix)
    }

    @Test fun choosingRequiresTheSameScanTheSamePlayerAndAnOfferedIdentity() {
        val picker = NearbyPlayers()
        val first = picker.begin("active")
        assertEquals("searching", picker.phase)
        assertFalse(picker.offer(first, "active"))
        assertFalse(picker.offer(first, ""))
        assertFalse(picker.permits(first, "active", "other"))
        assertTrue(picker.offer(first, "other"))
        assertFalse(picker.offer(first, "other"))
        assertTrue(picker.permits(first, "active", "other"))
        assertFalse(picker.permits(first, "replacement", "other"))
        assertFalse(picker.permits(first, null, "other"))
        assertTrue(picker.finish(first, true))
        assertEquals("ready", picker.phase)
        assertFalse(picker.offer(first, "late"))
        assertTrue(picker.permits(first, "active", "other"))
        val next = picker.begin("active")
        assertNotEquals(next, first)
        assertFalse(picker.permits(first, "active", "other"))
        assertFalse(picker.permits(next, "active", "other"))
        assertFalse(picker.finish(first, true))
        assertTrue(picker.offer(next, "other"))
        assertFalse(picker.permits(first, "active", "other"))
        picker.clear()
        assertNull(picker.phase)
        assertNull(picker.ticket)
        assertFalse(picker.finish(next, true))
        assertFalse(picker.permits(next, "active", "other"))
    }

    @Test fun emptyOrFailedSearchOffersNoSwitch() {
        val picker = NearbyPlayers()
        val first = picker.begin("a")
        assertTrue(picker.finish(first, true))
        assertEquals("empty", picker.phase)
        val second = picker.begin("a")
        assertTrue(picker.offer(second, "b"))
        assertTrue(picker.finish(second, false))
        assertFalse(picker.permits(second, "a", "b"))
        assertEquals("failed", picker.phase)
    }

    @Test fun historyBootstrapsTheExistingPlayerAndStoresOnlyEightDistinctLocalScopes() {
        val a = RecentPlayers.scope("saved")
        val b = RecentPlayers.scope("other")
        val history = RecentPlayers.afterGrant(null, a, b)
        assertEquals(listOf(b, a), history)
        assertEquals(listOf(a, b), RecentPlayers.afterGrant(history.joinToString(","), b, a))
        assertEquals(listOf(a), RecentPlayers.afterGrant("bad,${"x".repeat(32)}", a, a))
        val keys = (1..12).map { RecentPlayers.scope("player$it") }
        assertEquals(keys.take(8), RecentPlayers.afterGrant(keys.drop(2).joinToString(","), keys[1], keys[0]))
        assertTrue(keys.all { it.matches(Regex("[a-f0-9]{32}")) })
    }
}
