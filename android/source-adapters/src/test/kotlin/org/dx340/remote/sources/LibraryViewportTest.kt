package org.dx340.remote.sources

import org.junit.Assert.*
import org.junit.Test

class LibraryViewportTest {
    // The phone verifies these two distinct renderings before sharing a
    // preview. Keep the fixtures in sync with artwork_sync_test.dart.
    @Test fun downloadedSongsAndPlaylistKeysIncludeTheirOwnCellLayout() {
        val prefix = "com.apple.android.music:id/"
        fun read(title: String, playlist: Boolean): String {
            val nodes = listOf(
                UiNode("0.0", "0", prefix + "navigation_bar_item_large_label_view", "Library", selected = true),
                UiNode("0.1", "0", prefix + if (playlist) "collection_header_title" else "toolbar_title",
                    if (playlist) "Fixture" else "Songs"),
                UiNode("0.2", "0", prefix + if (playlist) "recycler_view" else "library_details_list"),
                UiNode("0.2.0", "0.2", prefix + if (playlist) "collection_list_item" else "small_list_d_item",
                    clickable = true, className = if (playlist) "android.view.ViewGroup" else "android.widget.FrameLayout"),
                UiNode("0.2.0.0", "0.2.0", prefix + "title", title),
                UiNode("0.2.0.1", "0.2.0", prefix + "subtitle", "Artist"),
                UiNode("0.2.0.2", "0.2.0", prefix + if (playlist) "track_action_button" else "action_button",
                    description = "Downloaded Song"))
            val parsed = AppleUiModel.parse(nodes, true)
            return LibraryViewport.key(parsed.rows.single(), parsed.identities.single())
        }
        assertEquals("e4382d1510887f0db58ba98c8900a9f4", read("Track 17", false))
        assertEquals("097beb49b76ee28a8ddc90e82b5ac2fc", read("Track 17", true))
        assertEquals("bd5c3010b2c5f196c8fb3b3741540bcc", read("測試 🎧", false))
        assertEquals("8b9d9b1edd76e663409d2cc05c21d3cc", read("測試 🎧", true))
    }

    private val id = "com.apple.android.music:id/library_details_list"
    private val nodes = listOf(UiNode("0.2", "0", id, className = "androidx.recyclerview.widget.RecyclerView"),
        UiNode("0.2.0", "0.2"), UiNode("0.2.1", "0.2"), UiNode("0.2.2", "0.2"))
    @Test fun sourceRangesRequireFreshCompleteMatchingCollection() {
        val range = LibraryViewport.Range(7, id, 91, 93, 180, 101)
        assertEquals(mapOf("0.2.0" to 91, "0.2.1" to 92, "0.2.2" to 93), range.positions(nodes, 7, 100))
        assertTrue(range.positions(nodes, 8, 100).isEmpty())
        assertTrue(range.positions(nodes, 7, 102).isEmpty())
        assertTrue(range.positions(nodes.dropLast(1), 7, 100).isEmpty())
        assertTrue(range.positions(nodes.reversed(), 7, 100).isEmpty())
        for (bad in listOf(range.copy(resource = "other"), range.copy(from = -1), range.copy(to = 92),
            range.copy(count = 93), range.copy(count = Int.MAX_VALUE))) {
            assertTrue(bad.positions(nodes, 7, 100).isEmpty())
        }
    }
    @Test fun labelsBeyondDisplayTruncationMatterButMovingPathsDoNot() {
        val row = UiRow("0.1", "Name", "Band", playable = true, browsable = false)
        val key = LibraryViewport.key(row, "full title")
        assertEquals(key, LibraryViewport.key(row.copy(path = "0.9"), "full title"))
        assertNotEquals(key, LibraryViewport.key(row, "full title 2"))
        assertNotEquals(key, LibraryViewport.key(row.copy(playable = false), "full title"))
        assertNotEquals(LibraryViewport.key(row.copy(title = "a", subtitle = "bc")),
            LibraryViewport.key(row.copy(title = "ab", subtitle = "c")))
    }
}
