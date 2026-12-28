package org.dx340.remote.sources

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class QueuePagesTest {
    @Test fun acceptBothPublicAppleImageFormsButNeverARequestForAnotherResource() {
        fun fields(token: String) = mapOf("token" to listOf(token))
        val wide = fields("collection/image")
        assertTrue(QueuePreviews.appleQuery(wide))
        assertTrue(QueuePreviews.appleQuery(wide + ("trackPid" to listOf("12345"))))
        for (bad in listOf("", "  ", "a".repeat(251), "/file", "file:test", "a/../b", "HtTpS", "a\nb"))
            assertFalse(QueuePreviews.appleQuery(fields(bad)))
        for (ids in listOf(emptyList(), listOf(""), listOf("abc"), listOf("1", "2")))
            assertFalse(QueuePreviews.appleQuery(wide + ("trackPid" to ids)))
        assertFalse(QueuePreviews.appleQuery(mapOf("token" to listOf("image", "other"))))
        assertFalse(QueuePreviews.appleQuery(mapOf("trackPid" to listOf("1"))))
        assertFalse(QueuePreviews.appleQuery(wide + ("url" to listOf("url"))))
    }

    @Test fun exactSessionQueryCanUseJustANumericTrackIdWithoutReconstructingTheUri() {
        fun id(value: String) = mapOf("trackPid" to listOf(value))
        for (value in listOf("8962", "-47", Long.MAX_VALUE.toString(), Long.MIN_VALUE.toString())) {
            assertTrue(QueuePreviews.appleQuery(id(value), "trackPid=$value"))
        }
        for (bad in listOf("0", "", "01", " 7", "+7", "18446744073709551617", "1.0", "7/", "7#x", "٠٧"))
            assertFalse(QueuePreviews.appleQuery(id(bad), "trackPid=$bad"))
        for (query in listOf(null, "", "trackPid=8", "trackPid=%37", "trackPid=7&", "trackPid=7&trackPid=7",
            "trackPid=7&url=x", "other=7")) assertFalse(QueuePreviews.appleQuery(id("7"), query))
        for (other in listOf("token", "id", "url", "pid", ""))
            assertFalse(QueuePreviews.appleQuery(id("7") + (other to listOf("")), "trackPid=7"))
        assertFalse(QueuePreviews.appleQuery(mapOf("trackPid" to listOf("7", "7")), "trackPid=7"))
        assertFalse(QueuePreviews.appleQuery(emptyMap(), "trackPid=7"))
    }

    @Test fun previewsSplitAtTheSixthNewImageWithoutLosingAnyQueueId() {
        val tiles = (0..11).associateWith { MusicPreviews.Tile("%016x".format(it) + "a".repeat(48), "x".repeat(2490)) }
        val entries = List(30) { QueuePages.Entry((it + 1).toString(), "Same name", true) }
        fun page() = QueuePages.render(entries, "rev", JSONObject().put("revision", "rev").put("offset", 5), 12) {
            "marker-$it"
        }
        val first = page()
        QueuePages.decorate(first, tiles, emptySet())
        val items = first.getJSONArray("items")
        assertEquals(5, items.length())
        assertEquals(10, first.getInt("nextOffset"))
        assertEquals("10", items.getJSONObject(4).getString("id"))
        assertEquals("marker-9", items.getJSONObject(4).getString("mangoTrackKey"))
        assertEquals(30, first.getInt("total"))
        assertEquals("rev", first.getString("revision"))
        assertTrue(first.toString().toByteArray().size < QueuePages.MAX_PAGE_BYTES)
        val warm = page()
        QueuePages.decorate(warm, tiles, tiles.values.map { it.key.take(16) }.toSet())
        assertEquals(17, warm.getInt("nextOffset"))
        assertFalse(warm.toString().contains("\"thumb\""))
        val album = page()
        QueuePages.decorate(album, tiles.keys.filter { it != 2 }.associateWith { tiles.getValue(0) }, emptySet())
        assertEquals(12, album.getJSONArray("items").length())
        assertFalse(album.getJSONArray("items").getJSONObject(2).has("thumbKey"))
        assertFalse(album.getJSONArray("items").getJSONObject(3).has("thumb"))
        assertEquals(tiles.getValue(0).key, album.getJSONArray("items").getJSONObject(11).getString("thumbKey"))
    }

    @Test fun nextPageResumesAtFirstUnvisitedCoverAfterSlowProvider() {
        val album = List(73) { QueuePages.Entry((it + 1).toString(), "Song") }
        fun page(offset: Int) = QueuePages.render(album, "r",
            JSONObject().put("revision", "r").put("offset", offset), 12)
        val tile = MusicPreviews.Tile("e".repeat(64), "picture")
        val first = page(60)
        QueuePages.decorate(first, mapOf(0 to tile, 7 to tile), emptySet(), visited = 9)
        assertEquals(9, first.getJSONArray("items").length())
        assertEquals(69, first.getInt("nextOffset"))
        assertFalse(first.getJSONArray("items").getJSONObject(8).has("thumbKey"))
        val last = page(first.getInt("nextOffset"))
        QueuePages.decorate(last, mapOf(0 to tile), emptySet(), visited = 4)
        assertEquals("70", last.getJSONArray("items").getJSONObject(0).getString("id"))
        assertTrue(last.isNull("nextOffset"))
        val stalled = page(2)
        QueuePages.decorate(stalled, emptyMap(), emptySet(), visited = 0)
        assertEquals(3, stalled.getInt("nextOffset"))
    }

    @Test fun queueImagesRequireKnownAppVersionAndBoundedCacheHints() {
        val apple = SourceApp(true, "7.1.0", 1635, 0)
        assertTrue(QueuePreviews.supported(QueuePreviews.APPLE, apple))
        assertTrue(QueuePreviews.supported(QueuePreviews.MANGO, SourceApp(true, "4.1.37", 240, 1)))
        assertFalse(QueuePreviews.supported(QueuePreviews.MANGO, apple))
        assertFalse(QueuePreviews.supported(QueuePreviews.APPLE, apple.copy(enabled = false)))
        assertFalse(QueuePreviews.supported(QueuePreviews.APPLE, apple.copy(code = 1636L)))
        assertFalse(QueuePreviews.supported("another", apple))
        assertNull(QueuePages.known(JSONObject()))
        val key = "f".repeat(16)
        fun args(keys: List<Any>) = JSONObject().put("knownCovers", org.json.JSONArray(keys))
        assertEquals(setOf(key), QueuePages.known(args(listOf(key, key))))
        for (bad in listOf(args(List(97) { key }), args(listOf(key.drop(1))), args(listOf(1000000000000000L)),
            args(listOf("content://private")), JSONObject().put("knownCovers", key))) {
            assertEquals("INVALID_ARGUMENT", assertThrows(Exception::class.java) { QueuePages.known(bad) }.message)
        }
    }
    private val entries = (0..100).map { QueuePages.Entry(it.toString(), "Track $it") }
    @Test fun reachesEveryQueueItemWithoutRepeatingOrSkipping() {
        val seen = mutableListOf<String>(); var offset = 0
        do {
            val page = QueuePages.render(entries, "r1", JSONObject().put("offset", offset).put("revision", if (offset == 0) JSONObject.NULL else "r1"))
            assertEquals(101, page.getInt("total")); assertEquals(offset, page.getInt("offset"))
            val items = page.getJSONArray("items")
            repeat(items.length()) { seen.add(items.getJSONObject(it).getString("id")) }
            if (page.isNull("nextOffset")) break
            offset = page.getInt("nextOffset")
        } while (true)
        assertEquals(entries.map { it.id }, seen)
    }
    @Test fun oldClientsStillReceiveTheFirstWindowAndEmptyQueuesTerminate() {
        assertEquals(50, QueuePages.render(entries, "r", JSONObject()).getJSONArray("items").length())
        val empty = QueuePages.render(emptyList(), "r", JSONObject())
        assertEquals(0, empty.getInt("total")); assertTrue(empty.isNull("nextOffset"))
    }
    @Test fun queueChangesCannotBeSilentlyMixedAcrossWindows() {
        for (args in listOf(JSONObject().put("offset", 50), JSONObject().put("offset", 50).put("revision", "old"), JSONObject().put("revision", "old"))) {
            val error = assertThrows(IllegalArgumentException::class.java) { QueuePages.render(entries, "new", args) }
            assertEquals("STALE_LIBRARY", error.message)
        }
    }
    @Test fun rejectsInvalidOffsetsAndUnboundedQueues() {
        for (offset in listOf(-1, 102, 10001, 1.5, "50", JSONObject.NULL, Long.MAX_VALUE)) {
            assertThrows(IllegalArgumentException::class.java) { QueuePages.render(entries, "r", JSONObject().put("offset", offset).put("revision", "r")) }
        }
        assertThrows(IllegalArgumentException::class.java) { QueuePages.render(List(10001) { entries[0] }, "r", JSONObject()) }
    }
    @Test fun reducesWindowByEncodedUtf8SizeAndKeepsWholeTitles() {
        val title = "音樂\"\\".repeat(800)
        val queue = (0..49).map { QueuePages.Entry("$it", title) }
        val first = QueuePages.render(queue, "r", JSONObject())
        assertTrue(first.toString().toByteArray(Charsets.UTF_8).size <= QueuePages.MAX_PAGE_BYTES)
        val count = first.getJSONArray("items").length()
        assertTrue(count in 1..49); assertEquals(count, first.getInt("nextOffset"))
        assertEquals(title, first.getJSONArray("items").getJSONObject(0).getString("title"))
        assertEquals(count, QueuePages.render(queue, "r", JSONObject().put("offset", count).put("revision", "r")).getInt("offset"))
        assertThrows(IllegalArgumentException::class.java) { QueuePages.render(listOf(QueuePages.Entry("large", title.repeat(20))), "r", JSONObject()) }
    }
}
