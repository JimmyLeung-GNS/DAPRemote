package org.dx340.remote.host

import org.dx340.remote.sources.SupportedSources
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CompanionReportTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun onlyNamedBooleansAndKnownEventCategoriesReachTheDocument() {
        val report = CompanionReport()
        report.record("CONNECTED: private address")
        report.record("REQUEST_ERROR:PRIVATE")
        report.record("PRIVATE")
        val snapshot = report.snapshot(33, 2, { it == SupportedSources.MANGO }) {
            JSONObject().put("canPlay", true).put("canBrowse", false).put("canSeek", "true")
                .put("canPause", JSONObject().put("title", "private"))
                .put("canReadCovers", 1).put("canNewFeature", true)
                .put("reason", "private").put("rootProbe", "private").put("hostEpoch", "private")
        }
        assertEquals(setOf("formatVersion", "androidApi", "controllerCount", "sources", "events"), snapshot.keySet())
        assertEquals("""["CONNECTED","REQUEST_ERROR","OTHER"]""", snapshot.getJSONArray("events").toString())
        assertFalse(snapshot.toString().contains("private", ignoreCase = true))
        val sources = snapshot.getJSONArray("sources")
        assertEquals(2, sources.length())
        for (i in 0 until sources.length()) {
            val source = sources.getJSONObject(i)
            assertEquals(setOf("id", "installed", "capabilities"), source.keySet())
            assertEquals(source.getString("id") == SupportedSources.MANGO, source.getBoolean("installed"))
            val flags = source.getJSONObject("capabilities")
            assertEquals(setOf("canPlay", "canBrowse"), flags.keySet())
            assertTrue(flags.getBoolean("canPlay"))
            assertFalse(flags.getBoolean("canBrowse"))
        }
    }

    @Test fun installationEventsNeverCopyPublicIdentifiersOrProofsIntoReports() {
        val fixture = JSONObject(javaClass.getResource("/installation.json")!!.readText())
        val report = CompanionReport()
        report.record("AUTHORITY_REQUIRED:" + fixture.getString("computerID"))
        report.record("CERTIFICATE_REQUEST:$fixture")
        val snapshot = report.snapshot(33, 0, { false }) { JSONObject() }
        assertEquals(listOf("AUTHORITY_REQUIRED", "CERTIFICATE_REQUEST"),
            snapshot.getJSONArray("events").toList())
        for (name in listOf("installationID", "computerID", "challenge", "proof", "leaf", "root", "pin", "appKey")) {
            assertFalse(snapshot.toString().contains(fixture.getString(name)))
        }
    }

    @Test fun historyIsBoundedAndDoesNotSurviveServiceRecreation() {
        val report = CompanionReport()
        fun events(r: CompanionReport) = r.snapshot(33, 0, { false }) { JSONObject() }.getJSONArray("events")
        report.record("NEW_CONTROLLER")
        repeat(200) { report.record("ADVERTISING") }
        assertEquals(200, events(report).length())
        assertEquals("ADVERTISING", events(report).getString(0))
        assertEquals(0, events(CompanionReport()).length())
    }

    @Test fun upgradeCleanupOnlyRemovesTheLegacySnapshotAndIsRepeatable() {
        val snapshot = folder.newFile("diagnostic.json")
        val other = folder.newFile("dx340-diagnostic.json")
        val nested = folder.newFolder("other").resolve("diagnostic.json").apply { writeText("preserve") }
        repeat(2) { assertTrue(CompanionReport.removeLegacySnapshot(folder.root)) }
        assertFalse(snapshot.exists())
        assertTrue(other.exists())
        assertEquals("preserve", nested.readText())
    }
}
