package org.dx340.remote.host

import org.junit.Assert.*
import org.junit.Test

class PlayerSetupTest {
    @Test fun showsAnAvailableModelWithoutAssumingAnySpecificHardware() {
        for (model in listOf(null, "", " Unknown ", "  \t  ")) {
            assertEquals("DAP Companion", PlayerSetup.heading(model))
        }
        assertEquals("DAP Companion · DX340", PlayerSetup.heading("DX340"))
        assertEquals("DAP Companion · Player X", PlayerSetup.heading("  Player X\n"))
        assertTrue(PlayerSetup.heading("a".repeat(512)).length < 80)
    }

    @Test fun previewConsentStaysVisibleEvenWhenAChosenVersionBecomesUnavailable() {
        for (browsing in listOf(false, true)) {
            assertTrue(PlayerSetup.coverHelp(false, browsing).contains("turn them off"))
            val help = PlayerSetup.coverHelp(true, browsing)
            assertTrue(help.contains("temporarily captures"))
            assertTrue(help.contains("never saves"))
            assertEquals(!browsing, help.contains("browsing first"))
        }
    }

    @Test fun onlyAvailableAppsHaveBrowsingStatuses() {
        assertEquals("Music folder · shared\nMango · on    Apple Music · off",
            PlayerSetup.browsing(true, "on", "off"))
        assertEquals("Music folder · not shared\nMango · needs access",
            PlayerSetup.browsing(false, "needs access", null))
        val apple = PlayerSetup.browsing(true, null, "on")
        assertFalse(apple.contains("Mango ·"))
        assertTrue(apple.contains("Apple Music · on"))
        assertTrue(apple.contains("needs Mango Player"))
        assertTrue(PlayerSetup.browsing(false, null, null).contains("No supported music app"))
    }
}
