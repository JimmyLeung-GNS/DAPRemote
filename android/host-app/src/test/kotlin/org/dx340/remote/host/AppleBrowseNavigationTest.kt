package org.dx340.remote.host

import org.dx340.remote.protocol.ReplyBudget
import org.dx340.remote.sources.ApplePlayerPanel.Page
import org.dx340.remote.sources.ApplePlayerPanel.Panel
import org.dx340.remote.sources.ApplePlayerPanel.View
import org.dx340.remote.sources.AppleRecentGrid.Tile
import org.dx340.remote.sources.AppleRootNavigation
import org.dx340.remote.sources.AppleRootNavigation.Action
import org.dx340.remote.sources.AppleRootNavigation.Decision
import org.dx340.remote.sources.AppleUiModel
import org.dx340.remote.sources.ParsedAppleUi
import org.dx340.remote.sources.UiNode
import org.dx340.remote.sources.UiRow
import org.junit.Assert.*
import org.junit.Test

class AppleBrowseNavigationTest {
    private val start = 750_000L
    private val playlist = View(7, "same", Panel.LYRICS, Page.PLAYLIST, null)
    private val section = playlist.copy(page = Page.SECTION, section = "Playlists")
    private val downloaded = playlist.copy(page = Page.DOWNLOADED)
    private val library = playlist.copy(page = Page.LIBRARY)
    private fun request(extended: Boolean = true, cold: Boolean = false, name: String? = "Playlists",
                        page: Int = 0, fresh: Boolean = true) =
        AppleBrowseNavigation(start, name, cold, extended, page, fresh)

    private fun AppleBrowseNavigation.back(view: View, at: Long) {
        assertTrue(beginRootRead(start + at - 205))
        assertFalse(dismissPanel(view, start + at - 205) { fail("Single sample") })
        assertTrue(beginRootRead(start + at))
        var count = 0
        assertTrue(dismissPanel(view, start + at) { assertEquals(view, it); count++ })
        assertEquals(1, count)
    }

    @Test fun recordedPanelStepsLeaveRoomForAnotherBackAndStableDownloadedRootOnlyWithNegotiation() {
        for (extended in listOf(false, true)) for (cold in listOf(false, true)) {
            val route = request(extended, cold)
            val initial = if (cold) 9000L else 7900L
            assertEquals(initial, route.limitMs)
            route.back(playlist, 4863)
            assertEquals(initial, route.limitMs)
            route.back(section, 6204)
            assertEquals(if (extended) 14_000L else initial, route.limitMs)
            route.back(downloaded, 7202)
            // The last observed read took 574 ms. The fourth step and later
            // times below are a simulation, not a fourth recorded dispatch.
            assertFalse(route.expired(start + 7202 + 574))
            assertEquals(!extended && !cold, route.expired(start + 7900))
            if (!extended) {
                assertFalse(route.beginRootRead(start + initial))
                assertEquals("deadline", route.stopReason)
                continue
            }
            route.back(library, 8760)
            val root = AppleRootNavigation()
            val shortcut = UiNode("0.1", "0", clickable = true)
            fun read(ms: Long): Long {
                assertTrue(route.beginRootRead(start + ms))
                return start + ms
            }
            assertFalse(root.ready(7, Action.DOWNLOADS, shortcut, null, true, read(9540)))
            assertTrue(root.ready(7, Action.DOWNLOADS, shortcut, null, true, read(10360)))
            root.started(Action.DOWNLOADS, null)
            val item = UiRow("0.2", "Playlists", playable = false, browsable = true)
            val page = ParsedAppleUi("Downloaded", listOf(item), null, null, true, "root")
            assertEquals(Decision.WAIT, root.observe(page, false, read(11180)))
            assertEquals(Decision.PUBLISH, root.observe(page, false, read(12000)))
            assertFalse(route.expired(start + 13_999))
            assertTrue(ApplePreviewBudget.skipAfterNavigation(13_999, route.panels.started, route.negotiated, false))
            assertTrue(route.expired(start + 14_000))
            assertEquals(6000L, ReplyBudget.milliseconds("BROWSE", gridReturn = route.negotiated) - route.limitMs)
        }
    }

    @Test fun unsupportedSectionChildAndRevisionCannotUseExtraTime() {
        for (route in listOf(request(name = null), request(name = "Other"), request(page = 1),
            request(fresh = false), request(extended = false))) {
            val initial = route.limitMs
            assertFalse(route.negotiated)
            route.back(playlist, 500)
            route.back(section, 1200)
            assertEquals(initial, route.limitMs)
            assertEquals(21, route.readLimit)
        }
        assertEquals(6000L, request(name = null, cold = true).limitMs)
    }

    @Test fun waitingChangedContextOrRejectedDispatchDoesNotEarnTimeOrRepeatBack() {
        val route = request()
        route.back(playlist, 4863)
        assertFalse(route.panels.sameTrack(null))
        assertFalse(route.panels.sameTrack("other"))
        assertTrue(route.panels.sameTrack("same"))
        for (view in listOf(null, playlist, downloaded, section.copy(window = 8), section.copy(track = "other"),
            section.copy(panel = Panel.QUEUE), section.copy(section = "Albums"))) {
            repeat(2) { i -> assertFalse(route.dismissPanel(view, start + 5100 + 205 * i) { fail() }) }
        }
        assertFalse(route.dismissPanel(section, start + 6000) { fail() })
        assertFalse(route.dismissPanel(null, start + 6250) { fail() })
        assertFalse(route.dismissPanel(section, start + 6600) { fail() })
        assertThrows(IllegalStateException::class.java) {
            route.dismissPanel(section, start + 7000) { error("UI_ACTION_INTERRUPTED") }
        }
        assertFalse(route.dismissPanel(section, start + 7900) { fail() })
        assertEquals(1, route.panels.steps)
        assertEquals(7900L, route.limitMs)
        assertEquals(21, route.readLimit)
    }

    @Test fun additionalRootReadsAreBoundedAndOnlyEarnedByProgress() {
        for (extended in listOf(false, true)) {
            val route = request(extended)
            repeat(15) { assertTrue(route.beginRootRead(start + 205L * it)) }
            route.back(playlist, 4863)
            route.back(section, 6204)
            route.back(downloaded, 7202)
            assertEquals(21, route.reads)
            if (extended) {
                route.back(library, 8400)
                assertEquals(33, route.readLimit)
                repeat(10) { assertTrue(route.beginRootRead(start + 8650L + 250L * it)) }
            }
            assertFalse(route.beginRootRead(start + if (extended) 11_500 else 7500))
            assertEquals("reads", route.stopReason)
            assertEquals(route.readLimit, route.reads)
        }
    }

    @Test fun firstGridScrollNeverTruncatesPanelTimeAndFurtherScrollsCannotRenewIt() {
        val route = request()
        route.back(playlist, 4863)
        route.back(section, 6204)
        route.back(downloaded, 7202)
        route.back(library, 8500)
        val before = route.readLimit
        repeat(8) { index ->
            val at = start + 9000L + 500L * index
            val view = AppleLibraryTop.View(7, "0.1", listOf(Tile("Artist", "Album $index")))
            assertFalse(route.top.ready(view, at))
            assertTrue(route.top.ready(view, at + 200))
            route.top.sent(view, false)
            assertEquals(14_000L, route.limitMs)
            assertEquals(before + index + 1, route.readLimit)
            assertFalse(route.top.ready(view, at + 400))
        }
        assertFalse(route.beginRootRead(start + 14_000))
        assertEquals("deadline", route.stopReason)
    }

    @Test fun panelReturnRemainsBoundToLiveTrackWindowAndFocusAfterTheLastBack() {
        val route = request()
        route.checkPanelReturn(7, { error("No panel") }) { error("No panel") }
        route.back(playlist, 4863)
        route.back(section, 6204)
        route.back(downloaded, 7202)
        route.back(library, 8760)
        route.checkPanelReturn(7, { true }) { "same" }
        for ((window, focus, key) in listOf(Triple(8, true, "same"), Triple(7, false, "same"),
            Triple(7, true, "other"), Triple(7, true, null))) {
            val failure = assertThrows(IllegalArgumentException::class.java) {
                route.checkPanelReturn(window, { focus }) { key }
            }
            assertEquals("UI_ACTION_INTERRUPTED", failure.message)
        }
    }

    @Test fun globalBackRechecksTheRequestTrackAndFocusAfterResolvingTheLiveWindow() {
        for (change in listOf("focus", "window", "track", "missing", "lease", "deadline", "none")) {
            val route = request()
            route.back(playlist, 4863)
            route.back(section, 6204)
            assertFalse(route.dismissPanel(downloaded, start + 6997) { fail() })
            var resolved = false
            var clicked = false
            val result = runCatching {
                route.dismissPanel(downloaded, start + 7202) { expected ->
                    AppleBrowseNavigation.checkBack(expected, checkRequest = {
                        require(!resolved || change != "lease") { "AUTHORIZATION_DENIED" }
                        val at = if (resolved && change == "deadline") 14_000L else 7202L
                        require(!route.expired(start + at)) { "UI_ACTION_TIMEOUT" }
                    }, liveWindow = {
                        resolved = true
                        when (change) {
                            "window" -> 8
                            "missing" -> null
                            else -> 7
                        }
                    }, currentTrack = { if (resolved && change == "track") "new" else "same" },
                        focused = { it == 7 && (!resolved || change != "focus") })
                    clicked = true
                }
            }
            assertTrue(change, resolved)
            assertEquals(change, change == "none", clicked)
            assertEquals(change, if (clicked) 3 else 2, route.panels.steps)
            val error = when (change) {
                "none" -> null
                "lease" -> "AUTHORIZATION_DENIED"
                "deadline" -> "UI_ACTION_TIMEOUT"
                else -> "UI_ACTION_INTERRUPTED"
            }
            assertEquals(change, error, result.exceptionOrNull()?.message)
        }
    }

    @Test fun returningFromAPlaylistRequiresActualStableBrowsableRowsWithinTheSameDeadline() {
        val route = request()
        route.back(playlist, 4863)
        route.back(section, 6204)
        route.back(downloaded, 7202)
        route.back(library, 8760)
        val id = "com.apple.android.music:id/"
        val header = listOf(
            UiNode("0.0", "0", id + "top_level_library_page", description = "Library",
                className = "android.widget.FrameLayout", selected = true),
            UiNode("0.1", "0", id + "toolbar_title", text = "Playlists"),
            UiNode("0.2", "0", id + "library_details_list"))
        val shell = AppleUiModel.parse(header, true)
        val rows = AppleUiModel.parse(header + listOf(
            UiNode("0.2.0", "0.2", className = "android.view.ViewGroup", clickable = true),
            UiNode("0.2.0.0", "0.2.0", text = "List", description = "List", className = "android.widget.TextView")
        ), true)
        assertTrue(shell.rows.isEmpty())
        assertTrue(rows.rows.single().browsable)
        fun accept(value: ParsedAppleUi, at: Long) = route.rowsReady("before", value, true, start + at)
        assertFalse(accept(shell, 10_200))
        assertFalse(accept(shell, 10_800))
        assertFalse(accept(rows, 11_400))
        assertFalse(accept(rows.copy(rows = listOf(rows.rows.single().copy(playable = true))), 11_900))
        assertFalse(accept(rows, 12_200))
        assertFalse(accept(rows.copy(title = "Albums"), 12_800))
        assertFalse(accept(rows, 13_000))
        assertFalse(accept(rows, 13_449))
        assertTrue(accept(rows, 13_450))
        assertFalse(accept(rows, 14_000))
        // Do not infer prior playlist contents for an ordinary new library.
        val ordinary = request()
        assertFalse(ordinary.rowsReady("before", shell, true, start))
        assertTrue(ordinary.rowsReady("before", shell, true, start + 450))
    }

    @Test fun unchangedOrInterruptedRowsDoNotSettleAndChildTimingsArePreserved() {
        val route = request(name = null)
        val item = UiRow("0.2", "Title", playable = true, browsable = false)
        val page = ParsedAppleUi("List", listOf(item), null, null, false, "new")
        fun ready(value: ParsedAppleUi, at: Long) = route.rowsReady("old", value, true, start + at)
        assertFalse(ready(page, 0))
        assertFalse(ready(page.copy(fingerprint = "old"), 500))
        assertFalse(ready(page, 900))
        route.resetRows()
        assertFalse(ready(page, 1600))
        val playlistPage = page.copy(playlist = true, fingerprint = "playlist")
        assertFalse(ready(playlistPage, 2000))
        assertFalse(ready(playlistPage, 2719))
        assertTrue(ready(playlistPage, 2720))
        val album = page.copy(visibleAlbumFingerprint = "album")
        assertFalse(ready(album, 2800))
        assertFalse(ready(album, 3849))
        assertTrue(ready(album, 3850))
    }
}
