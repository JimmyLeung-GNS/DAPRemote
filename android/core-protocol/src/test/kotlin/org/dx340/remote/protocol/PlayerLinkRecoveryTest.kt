package org.dx340.remote.protocol

import org.dx340.remote.protocol.PlayerLinkRecovery.Step
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class PlayerLinkRecoveryTest {
    @Test fun disconnectDuringApprovedServiceReplacementWaitsForTheSavedAdvertisementFirst() {
        val recovery = PlayerLinkRecovery()
        recovery.authorized()
        assertFalse(recovery.probingReplacement)
        assertEquals(Step.FIND_SAVED, recovery.afterLoss(true, serviceRemoved = true))
        assertTrue(recovery.probingReplacement)
        // A second event cannot start an extra search or extend the budget.
        assertEquals(Step.FINAL, recovery.afterLoss(true, serviceRemoved = true))
        assertFalse(recovery.probingReplacement)
        assertEquals(Step.WAIT, recovery.afterLoss(true))
        assertEquals(Step.LAST_DIRECT, recovery.afterLoss(true))
        assertEquals(Step.STOP, recovery.afterLoss(true))
        recovery.authorized()
        assertEquals(Step.DIRECT, recovery.afterLoss(true))
        assertFalse(recovery.probingReplacement)
    }

    @Test fun endingOrReplacingTheSessionCannotShortenTheNextDiscovery() {
        val recovery = PlayerLinkRecovery()
        for (end in listOf<() -> Unit>({ recovery.begin(false) }, { recovery.begin(true, resume = true) },
                { recovery.authorized() }, { recovery.afterLoss(false) })) {
            recovery.authorized()
            assertEquals(Step.FIND_SAVED, recovery.afterLoss(true, serviceRemoved = true))
            assertTrue(recovery.probingReplacement)
            end()
            assertFalse(recovery.probingReplacement)
        }
    }

    @Test fun serviceEventsCannotTurnAnUnapprovedCancelledOrUnpairedLinkIntoARetry() {
        val recovery = PlayerLinkRecovery()
        recovery.begin(false)
        assertEquals(Step.STOP, recovery.afterLoss(true, serviceRemoved = true))
        recovery.authorized()
        assertEquals(Step.STOP, recovery.afterLoss(false, serviceRemoved = true))
        recovery.authorized()
        recovery.begin(false)
        assertEquals(Step.STOP, recovery.afterLoss(true, serviceRemoved = true))
    }

    @Test fun aManualConnectionNeverInheritsTheAutomaticServiceReturnBudget() {
        val recovery = PlayerLinkRecovery()
        recovery.begin(true)
        assertEquals(Step.FIND_SAVED, recovery.afterLoss(true, serviceRemoved = true))
        assertEquals(Step.FINAL, recovery.afterLoss(true, serviceRemoved = true))
        assertEquals(Step.STOP, recovery.afterLoss(true, serviceRemoved = true))
    }

    @Test fun freshSetupKeepsTimeToPairAndDoesNotRepeatSystemPrompts() {
        val recovery = PlayerLinkRecovery()
        recovery.begin(false)
        assertEquals(30_000L, recovery.setupTimeoutMs)
        assertEquals(Step.STOP, recovery.afterLoss(true))
        recovery.authorized()
        assertEquals(8_000L, recovery.setupTimeoutMs)
        assertEquals(Step.DIRECT, recovery.afterLoss(true))
    }

    @Test fun lostAuthorizedLinkUsesOneBoundedWaitAndCanRetireAStalledWaiter() {
        val recovery = PlayerLinkRecovery()
        recovery.authorized()
        assertEquals(listOf(Step.DIRECT, Step.FIND_SAVED, Step.FINAL, Step.WAIT, Step.LAST_DIRECT, Step.STOP, Step.STOP),
            List(7) { recovery.afterLoss(true) })
        recovery.authorized()
        assertEquals(Step.DIRECT, recovery.afterLoss(true))
    }

    @Test fun aResumedBondCanWaitForCompanionButCanBeCancelledAtAnyStep() {
        val steps = listOf(Step.FIND_SAVED, Step.FINAL, Step.WAIT, Step.LAST_DIRECT, Step.STOP)
        for (count in 0..steps.size) {
            val recovery = PlayerLinkRecovery()
            recovery.begin(true, resume = true)
            assertEquals(steps.take(count), List(count) { recovery.afterLoss(true) })
            recovery.begin(false, resume = true)
            assertEquals(Step.STOP, recovery.afterLoss(true))
            assertEquals(Step.STOP, recovery.afterLoss(false))
        }
        assertEquals(60_000L, PlayerLinkRecovery.WAIT_MS)
    }

    @Test fun unavailableSavedPlayerCannotLoopOrRetryAfterBondRemoval() {
        val recovery = PlayerLinkRecovery()
        recovery.begin(true)
        assertEquals(Step.FIND_SAVED, recovery.afterLoss(true))
        assertEquals(Step.FINAL, recovery.afterLoss(true))
        assertEquals(Step.STOP, recovery.afterLoss(true))
        recovery.authorized()
        assertEquals(Step.STOP, recovery.afterLoss(false))
        assertEquals(Step.STOP, recovery.afterLoss(true))
    }

    @Test fun savedReturnMatchesForegroundAndBackgroundCases() {
        val fixture = JSONObject(javaClass.getResource("/saved-player-return.json")!!.readText())
        assertEquals(fixture.getLong("waitMs"), PlayerLinkRecovery.WAIT_MS)
        assertEquals("leave_or_cancel", fixture.getString("phoneVisibleWaitEndsOn"))
        val cases = fixture.getJSONArray("cases")
        for (index in 0 until cases.length()) {
            val row = cases.getJSONObject(index)
            val recovery = PlayerLinkRecovery()
            when (row.getString("begin")) {
                "authorized" -> recovery.authorized()
                "resume" -> recovery.begin(true, resume = true)
                "manual" -> recovery.begin(true)
                "new" -> recovery.begin(false)
                else -> error("Unknown fixture setup")
            }
            val steps = row.getJSONArray("expected")
            for (i in 0 until steps.length()) {
                val change = if (i == row.optInt("changeAt", -1)) row.getString("change") else ""
                if (change == "cancel") recovery.begin(false)
                if (change == "authorized") recovery.authorized()
                val step = recovery.afterLoss(stillBonded = change != "missing",
                    visible = row.getBoolean("visible") && change != "hide", unavailable = row.getBoolean("unavailable"))
                assertEquals(row.getString("name"), steps.getString(i), step.name.lowercase())
                if (step == Step.VISIBLE_WAIT) {
                    assertNull(recovery.timeoutMs(step, connected = false))
                    assertEquals(8_000L, recovery.timeoutMs(step, connected = true))
                }
            }
            assertEquals(Step.STOP, recovery.afterLoss(true, visible = true, unavailable = true))
        }
    }

    @Test fun savedPlayerGetsOneServiceWaitWhetherHomeComesBeforeOrAfterTheLastAttempt() {
        for (resume in listOf(false, true)) for (visible in listOf(false, true)) {
            val recovery = PlayerLinkRecovery()
            if (resume) recovery.begin(true, resume = true) else recovery.authorized()
            fun missing() = recovery.afterLoss(true, visible, unavailable = true, serviceActive = true)
            if (!resume) assertEquals(Step.DIRECT, missing())
            assertEquals(listOf(Step.FIND_SAVED, Step.FINAL, Step.WAIT, Step.LAST_DIRECT),
                List(4) { missing() })
            val pending = missing()
            assertEquals(Step.SERVICE_WAIT, pending)
            assertTrue(pending.passive)
            assertTrue(pending.hasOwner(visible = false, serviceActive = true))
            assertTrue(pending.hasOwner(visible = true, serviceActive = true))
            assertFalse(pending.hasOwner(visible = false, serviceActive = false))
            assertFalse(pending.hasOwner(visible = true, serviceActive = false))
            assertFalse(PlayerLinkRecovery.canResume(true, "waiting", "A", "A"))
            assertEquals(Step.STOP, missing())
            assertEquals(Step.STOP, missing())
            recovery.authorized()
            assertEquals(Step.DIRECT, missing())
        }
    }

    @Test fun serviceDoesNotExtendSetupOrStartANewConnectionAfterOptOut() {
        fun last() = PlayerLinkRecovery().apply {
            begin(true, resume = true)
            repeat(4) { afterLoss(true) }
        }
        assertEquals(Step.STOP, last().afterLoss(true, true, unavailable = false, serviceActive = true))
        assertEquals(Step.STOP, last().afterLoss(false, true, unavailable = true, serviceActive = true))
        assertEquals(Step.STOP, last().afterLoss(true, false, unavailable = true, serviceActive = false))
        val visible = last().afterLoss(true, true, unavailable = true, serviceActive = false)
        assertEquals(Step.VISIBLE_WAIT, visible)
        assertFalse(visible.hasOwner(visible = false, serviceActive = true))
        assertTrue(visible.hasOwner(visible = true, serviceActive = false))
        for (count in 0..5) {
            val recovery = PlayerLinkRecovery()
            recovery.begin(true, resume = true)
            repeat(count) { recovery.afterLoss(true, unavailable = true, serviceActive = true) }
            recovery.begin(false)
            assertEquals(Step.STOP, recovery.afterLoss(true, true, unavailable = true, serviceActive = true))
        }
        val manual = PlayerLinkRecovery().apply { begin(true) }
        assertEquals(listOf(Step.FIND_SAVED, Step.FINAL, Step.STOP),
            List(3) { manual.afterLoss(true, true, unavailable = true, serviceActive = true) })
        assertEquals(listOf(Step.WAIT, Step.VISIBLE_WAIT, Step.SERVICE_WAIT), Step.entries.filter { it.passive })
    }

    @Test fun onlyTheFinalPassivePhoneWaitCanOutliveTheOldForegroundDeadline() {
        val recovery = PlayerLinkRecovery()
        assertEquals(30_000L, recovery.timeoutMs(Step.VISIBLE_WAIT, connected = false))
        recovery.begin(true)
        assertEquals(8_000L, recovery.timeoutMs(Step.VISIBLE_WAIT, connected = false))
        recovery.authorized()
        for (step in Step.entries) {
            val expected = when (step) {
                Step.VISIBLE_WAIT, Step.SERVICE_WAIT -> null
                Step.WAIT -> 60_000L
                else -> 8_000L
            }
            assertEquals(expected, recovery.timeoutMs(step, connected = false))
            assertEquals(8_000L, recovery.timeoutMs(step, connected = true))
        }
        recovery.begin(false)
        assertEquals(30_000L, recovery.timeoutMs(Step.WAIT, connected = false))
    }

    @Test fun openingRemoteDoesNotRetireAnActiveGattWaitOrRefillItsRetryBudget() {
        val recovery = PlayerLinkRecovery()
        recovery.authorized()
        assertEquals(listOf(Step.DIRECT, Step.FIND_SAVED, Step.FINAL, Step.WAIT),
            List(4) { recovery.afterLoss(true) })
        repeat(3) {
            if (PlayerLinkRecovery.canResume(true, "waiting", "player", "player")) {
                recovery.begin(true, resume = true)
            }
        }
        assertEquals(Step.LAST_DIRECT, recovery.afterLoss(true, visible = true, unavailable = true))
        assertEquals(Step.VISIBLE_WAIT, recovery.afterLoss(true, visible = true, unavailable = true))
        assertEquals(Step.STOP, recovery.afterLoss(true, visible = true, unavailable = true))
    }

    @Test fun foregroundResumeRequiresIntentAndExactIdleApprovedBond() {
        for (phase in listOf("idle", "failed")) {
            assertTrue(PlayerLinkRecovery.canResume(true, phase, "A", "A"))
            assertFalse(PlayerLinkRecovery.canResume(false, phase, "A", "A"))
            assertFalse(PlayerLinkRecovery.canResume(true, phase, "A", "B"))
            assertFalse(PlayerLinkRecovery.canResume(true, phase, null, null))
            assertFalse(PlayerLinkRecovery.canResume(true, phase, "A", null))
        }
        for (phase in listOf("waiting", "searching", "choosing", "approval", "busy", "switching", "connecting",
            "retrying", "connected", "moved", "permission", "bluetoothOff", "preparing", ""))
            assertFalse(PlayerLinkRecovery.canResume(true, phase, "A", "A"))
    }
}
