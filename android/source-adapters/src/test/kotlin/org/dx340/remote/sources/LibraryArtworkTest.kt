package org.dx340.remote.sources

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class LibraryArtworkTest {
    private val rows = List(7) { LibraryArtwork.Credit("Track $it", "Artist") }

    private fun page(mango: Boolean, indexes: List<Int> = listOf(2, 3, 4)) =
        JSONObject().put("uiAssisted", true).put("continuous", true).put("revision", "current")
            .apply {
                if (mango) put("mangoPlaylist", true).put("mangoPlaylistSize", rows.size)
                else put("appleLayout", "tracks").put("appleSection", "Songs")
            }.put("items", JSONArray().apply {
                for (index in indexes) put(JSONObject().put("position", if (mango) index + 1 else index)
                    .put("id", "original-$index").put("playable", true).put("browsable", false)
                    .put("title", rows[index].title).put("subtitle", rows[index].artist))
            })

    @Test fun publicQueueIllustrationsRequireUniqueCompleteConsecutiveCredits() {
        for (mango in listOf(true, false)) {
            val list = page(mango)
            list.getJSONArray("items").getJSONObject(1).put("thumbKey", "already has a reference")
            val view = requireNotNull(LibraryArtwork.window(list, mango))
            assertEquals(listOf(0, 2), view.missing)
            fun match(items: List<LibraryArtwork.Credit>) = LibraryArtwork.align(view, items.size) { items[it] }
            assertEquals(2, match(rows))
            assertNull(match(rows.toMutableList().apply { this[1] = rows[3] }))
            assertNull(match(rows.toMutableList().apply { this[3] = rows[3].copy(artist = "Different") }))
            assertNull(match(rows.reversed()))
            assertNull(match(rows.toMutableList().apply { this[2] = rows[5] }))
            assertNull(match(rows + rows))
            if (mango) {
                assertNull(match(rows.drop(1)))
                assertNull(match(rows.drop(1) + rows.take(1)))
            } else {
                // Apple Music can remove a played prefix.
                assertEquals(1, match(rows.drop(1)))
            }
        }
    }

    @Test fun rejectPartialSearchAlbumMissingArtistUnorderedOrMismatchedRows() {
        for (mango in listOf(true, false)) {
            fun reject(list: JSONObject) = assertNull(LibraryArtwork.window(list, mango))
            reject(page(!mango))
            reject(page(mango, listOf(1, 2)))
            reject(page(mango, listOf(1, 3, 4)))
            reject(page(mango, listOf(1, 2, 2)))
            reject(page(mango).put("appleSongQuery", "example"))
            reject(page(mango).put("albumTracks", true))
            reject(page(mango).put("atEnd", true))
            for ((key, value) in listOf("subtitle" to "", "title" to "cut…", "playable" to false,
                "browsable" to true, "position" to "3", "position" to JSONObject.NULL)) {
                val list = page(mango)
                list.getJSONArray("items").getJSONObject(0).put(key, value)
                reject(list)
            }
        }
    }

    @Test fun twoRowsWorkOnlyWhenTheyAreTheEntireOrderedMangoPlaylist() {
        val list = page(true, listOf(0, 1)).put("mangoPlaylistSize", 2)
        val view = requireNotNull(LibraryArtwork.window(list, true))
        assertEquals(0, LibraryArtwork.align(view, 2) { rows[it] })
        assertNull(LibraryArtwork.align(view, 3) { rows[it] })
    }

    @Test fun hintsNeverDisplaceAnExistingImageOrChangeActions() {
        val list = page(true)
        val items = list.getJSONArray("items")
        items.getJSONObject(0).put("thumbKey", "provider")
        val image = MusicPreviews.Tile("d".repeat(64), "image")
        MusicPreviews.attach(list, (0..2).associateWith { image }, emptySet(), queueHint = true)
        assertFalse(items.getJSONObject(0).has("queueThumbKey"))
        assertEquals("provider", items.getJSONObject(0).getString("thumbKey"))
        assertEquals("image", items.getJSONObject(1).getString("queueThumb"))
        assertFalse(items.getJSONObject(2).has("queueThumb"))
        for (i in 1..2) {
            assertFalse(items.getJSONObject(i).has("thumbKey"))
            assertEquals(image.key, items.getJSONObject(i).getString("queueThumbKey"))
            assertEquals("original-${i + 2}", items.getJSONObject(i).getString("id"))
        }
        assertEquals(3, items.length())
    }

    @Test fun nativeMangoColdPageStaysBoundedAndRetainsShortcutsAndAllIds() {
        val items = JSONArray().apply { repeat(28) { put(JSONObject().put("id", "id-$it")) } }
        val list = JSONObject().put("items", items).put("nextPage", 1)
        val tiles = (3..27).associateWith { MusicPreviews.Tile("%064x".format(it), "x".repeat(2200)) }
        MusicPreviews.attach(list, tiles, emptySet(), budget = 35000)
        assertTrue(list.toString().toByteArray().size <= 51000)
        assertEquals(1, list.getInt("nextPage"))
        assertEquals(28, items.length())
        for (i in 0..27) {
            val row = items.getJSONObject(i)
            assertEquals("id-$i", row.getString("id"))
            if (i < 3) assertFalse(row.has("thumbKey"))
            assertEquals(row.has("thumbKey"), row.has("thumb"))
        }
        assertTrue(items.getJSONObject(3).has("thumb"))
    }

    @Test fun folderSamplesAreBoundedAndNeverBorrowFromOtherDirectories() {
        fun file(name: String) = MusicCatalog.Entry(name, false, 12, 1)
        val rows = listOf(file("a.m4a"), MusicCatalog.Entry("folder", true, 0, 1), file("0.wav"),
            file("1.flac"), file("2.flac"), file("3.flac"), file("4.flac"), file("notes.txt"))
        assertEquals(rows.subList(2, 6), MusicPreviews.folderCandidates(rows))
        assertEquals(listOf(rows[2], rows[0]), MusicPreviews.folderCandidates(rows.take(3)))
        assertTrue(MusicPreviews.folderCandidates(listOf(rows[1], rows.last())).isEmpty())
    }
}
