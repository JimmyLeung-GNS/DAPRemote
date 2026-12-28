package org.dx340.remote.sources

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

class MusicMetadataTest {
    private fun String.raw() = toByteArray(Charsets.US_ASCII)
    private fun n(i: Int, le: Boolean = false) = ByteBuffer.allocate(4)
        .order(if (le) ByteOrder.LITTLE_ENDIAN else ByteOrder.BIG_ENDIAN).putInt(i).array()
    private fun sync(i: Int) = ByteArray(4) { ((i shr (21 - it * 7)) and 127).toByte() }
    private val jpeg = byteArrayOf(-1, -40, -1, -32) + ByteArray(199) + byteArrayOf(-1, -39)
    private fun <T> read(data: ByteArray, block: MusicMetadata.() -> T): T {
        val file = File.createTempFile("music", ".test")
        try {
            file.writeBytes(data)
            return RandomAccessFile(file, "r").use { MusicMetadata(it.channel).block() }
        } finally {
            file.delete()
        }
    }

    private fun picture(kind: Int, bytes: ByteArray, last: Boolean = true): ByteArray {
        val info = n(kind) + n(10) + "image/jpeg".raw() + n(5) + "front".raw() +
            n(100) + n(100) + n(24) + n(0) + n(bytes.size) + bytes
        return byteArrayOf(if (last) -122 else 6) + n(info.size).drop(1).toByteArray() + info
    }

    @Test fun selectsTheActualFrontAndRejectsOtherKindsAndTruncatedBlocks() {
        val flac = "fLaC".raw()
        val other = jpeg + byteArrayOf(1)
        val data = flac + picture(0, other, false) + picture(3, jpeg)
        assertArrayEquals(jpeg, read(data) { embedded() })
        assertArrayEquals(other, read(flac + picture(0, other)) { embedded() })
        assertNull(read(flac + picture(4, jpeg)) { embedded() })
        assertNull(read(flac + picture(3, ByteArray(200))) { embedded() })
        assertThrows(IllegalArgumentException::class.java) { read(data.copyOf(data.size - 1)) { embedded() } }
        assertNull(read(flac + picture(3, jpeg).also { n(Int.MAX_VALUE).copyInto(it, 8) }) { embedded() })
    }

    @Test fun webpSignatureOverridesMimeLabelButRejectsAnimatedAndTruncatedImages() {
        val body = "WEBP".raw() + chunk("VP8 ", ByteArray(32))
        val image = chunk("RIFF", body)
        fun decode(bytes: ByteArray) = read("fLaC".raw() + picture(3, bytes)) { embedded() }
        assertArrayEquals(image, decode(image))
        assertNull(decode(image.copyOf(image.size - 2)))
        val extended = chunk("RIFF", "WEBP".raw() + chunk("VP8X", ByteArray(10)))
        assertArrayEquals(extended, decode(extended))
        assertNull(decode(extended.also { it[20] = 2 }))
        assertNull(decode(chunk("RIFF", "WAVE".raw() + chunk("data", ByteArray(16)))))
    }

    private fun box(type: String, payload: ByteArray) = n(8 + payload.size) + type.raw() + payload

    @Test fun readsOnlyAnEmbeddedM4aCoverBeforeOrAfterTheMediaData() {
        val header = box("ftyp", "M4A ".raw() + n(0))
        val body = box("mdat", box("covr", jpeg))
        val art = box("data", n(13) + n(0) + jpeg)
        fun movie(data: ByteArray = art) = box("moov", box("udta",
            box("meta", n(0) + box("ilst", box("covr", data)))))
        for (value in listOf(header + body + movie(), header + movie() + body,
            header + n(1) + "free".raw() + n(0) + n(16) + movie())) {
            assertArrayEquals(jpeg, read(value) { embedded() })
        }
        for (bad in listOf(header + body, header + box("mdat", movie()), header + movie(art + art),
            header + movie(box("data", n(1) + n(0) + jpeg)), header + movie(art) + movie(art),
            header + movie(box("data", n(13) + n(0) + ByteArray(64))),
            box("ftyp", "M4P ".raw() + n(0)) + movie(), header + movie().dropLast(1).toByteArray(),
            header + n(1) + "moov".raw() + n(Int.MAX_VALUE) + n(-1),
            header + n(0) + "mdat".raw() + movie(), header + n(6) + "moov".raw() + art)) {
            assertNull(runCatching { read(bad) { embedded() } }.getOrNull())
        }
    }

    @Test fun m4aPreviewDoesNotCreateAPlaybackOrLyricHandle() {
        val cache = MusicPreviews()
        val track = MusicCatalog.Entry("A.m4a", false, 1024, 10)
        val page = MusicCatalog.Listing(listOf(track), setOf("A.lrc"))
        assertFalse(track.playable)
        assertFalse(page.hasLyrics(track))
        val checked = mutableListOf<String>()
        fun inspect(target: MusicCatalog.Listing) {
            cache.page(listOf("Artist"), target, 0, { false }, { page }) { _, entry ->
                checked += entry.name
                null
            }
        }
        inspect(page)
        inspect(MusicCatalog.Listing(listOf(track.copy(name = "Album", directory = true))))
        for (ignored in listOf(track.copy(name = "other.aac"), track.copy(bytes = 0),
            track.copy(modified = 0), track.copy(name = "../x.m4a"))) inspect(MusicCatalog.Listing(listOf(ignored)))
        assertEquals(listOf("A.m4a", "A.m4a"), checked)
        val catalog = MusicCatalog()
        catalog.directory("e", MusicCatalog.ROOT, 0, null)
        val row = catalog.render("e", emptyList(), MusicCatalog.ROOT, 0, page, true)
            .getJSONArray("items").getJSONObject(0)
        assertFalse(row.getBoolean("playable"))
        assertFalse(row.has("musicLyricsFile"))
        assertTrue(row.getString("id").startsWith("music:unavailable:"))
    }

    private fun chunk(type: String, data: ByteArray) =
        type.raw() + n(data.size, true) + data + ByteArray(data.size % 2)

    private fun wave(v: Int, after: Boolean, legacy: List<ByteArray>? = null): ByteArray {
        fun field(key: String, value: ByteArray) = key.raw() +
            (if (v == 3) n(value.size) else sync(value.size)) + ByteArray(2) + value
        val frames = if (legacy != null)
            field("TIT2", legacy[0]) + field("TPE1", legacy[1]) + field("TALB", legacy[2])
        else field("TIT2", byteArrayOf(1) + "Track 01".toByteArray(Charsets.UTF_16)) +
            field("TPE1", byteArrayOf(3) + "Artist".raw()) +
            field("APIC", byteArrayOf(1) + "image/jpeg".raw() + byteArrayOf(0, 3) +
                "絵".toByteArray(Charsets.UTF_16) + ByteArray(2) + jpeg) +
            field("TALB", byteArrayOf(0) + "Album".raw())
        val footer = v == 4 && !after
        val header = byteArrayOf(v.toByte(), 0, if (footer) 16 else 0) + sync(frames.size)
        val id3 = chunk(if (after) "id3 " else "ID3 ", "ID3".raw() + header + frames +
            (if (footer) "3DI".raw() + header else ByteArray(0)))
        val samples = chunk("data", ByteArray(192000))
        val chunks = "WAVE".raw() + chunk("fmt ", byteArrayOf(1, 0, 2, 0) + n(48000, true) +
            n(192000, true) + byteArrayOf(4, 0, 16, 0)) + chunk("JUNK", ByteArray(3)) +
            (if (after) samples + id3 else id3 + samples)
        return "RIFF".raw() + n(chunks.size, true) + chunks
    }

    @Test fun readsBothKindsOfWaveWithoutAssumingTagsComeBeforeAudio() {
        for (version in 3..4) for (after in listOf(true, false)) {
            val data = wave(version, after)
            assertArrayEquals(jpeg, read(data) { embedded() })
            assertEquals(MangoLyricMatch.Tags("Track 01", "Artist", "Album", 1000), read(data) { waveTags() })
            assertThrows(IllegalArgumentException::class.java) {
                read(data.copyOf(48)) { embedded() }
            }
        }
    }

    @Test fun legacyWaveNeedsConsistentEncodingAndAnIndependentExactRecording() {
        val song = MusicLyrics.Song("epoch", "第一曲", "バンド", "公演", 1000, 1, 1)
        val file = MusicCatalog.File(listOf(song.artist, "Tour"),
            MusicCatalog.Entry("01-第一曲.wav", false, 1244, 11), song.epoch)
        val fields = listOf(song.title, song.artist, song.album)
        val legacy = fields.map { byteArrayOf(0) + it.toByteArray(charset("GB18030")) }
        val data = wave(3, true, legacy)
        val original = requireNotNull(read(data) { waveTags() })
        assertNotEquals(song.artist, original.artist)
        val expected = MangoLyricMatch.Tags(song.title, song.artist, song.album, 1000)
        assertEquals(expected, read(data) { waveTags(file, song) })
        for (different in listOf(song.copy(duration = 1300), song.copy(title = "第二曲"),
            song.copy(artist = "Another"), song.copy(album = "公演2"), song.copy(album = ""))) {
            assertEquals(original, read(data) { waveTags(file, different) })
        }
        for (other in listOf(file.copy(parent = listOf("Other")),
            file.copy(entry = file.entry.copy(name = "02-第二曲.wav")))) {
            assertEquals(original, read(data) { waveTags(other, song) })
        }
        val mixed = legacy.toMutableList()
        mixed[2] = byteArrayOf(3) + original.album!!.toByteArray()
        assertEquals(original, read(wave(3, true, mixed)) { waveTags(file, song) })
        val broken = legacy.toMutableList()
        broken[0] = byteArrayOf(0, -127)
        val bad = wave(4, false, broken)
        assertEquals(read(bad) { waveTags() }, read(bad) { waveTags(file, song) })
    }

    @Test fun boundsThePageAndReusesOneImageWithoutReorderingOrGuessing() {
        fun rows() = JSONObject().put("items", JSONArray().apply {
            repeat(25) { put(JSONObject().put("id", "track-$it")) }
        })
        val art = MusicPreviews.Tile("a".repeat(64), "/".repeat(1600))
        val tiles = (0..24).associateWith {
            if (it == 0 || it == 24) art else MusicPreviews.Tile("%064x".format(it), "x".repeat(2200))
        }
        val fresh = rows()
        MusicPreviews.attach(fresh, tiles, emptySet())
        val list = fresh.getJSONArray("items")
        assertEquals(art.jpeg, list.getJSONObject(0).getString("thumb"))
        assertEquals(art.key, list.getJSONObject(24).getString("thumbKey"))
        assertFalse(list.getJSONObject(24).has("thumb"))
        assertTrue(fresh.toString().length - rows().toString().length < 13500)
        for (i in 0..24) {
            val row = list.getJSONObject(i)
            assertEquals("track-$i", row.getString("id"))
            if (i != 24) assertEquals(row.has("thumbKey"), row.has("thumb"))
        }
        val warm = rows()
        MusicPreviews.attach(warm, mapOf(0 to art), setOf(art.key.take(16)))
        assertFalse(warm.getJSONArray("items").getJSONObject(0).has("thumb"))
        assertEquals(art.key, warm.getJSONArray("items").getJSONObject(0).getString("thumbKey"))
    }

    @Test fun unopenedRootAndExpiredRequestsNeverOpenChildFiles() {
        val folder = MusicCatalog.Entry("Artist", true, 0, 0)
        val track = MusicCatalog.Entry("Track.wav", false, 4096, 10)
        val cache = MusicPreviews()
        val listing = MusicCatalog.Listing(listOf(folder))
        assertTrue(cache.page(emptyList(), listing, 0, { false }, { error("directory") }) { _, _ ->
            error("audio")
        }.isEmpty())
        assertTrue(cache.page(listOf("Artist"), MusicCatalog.Listing(listOf(track)), 0, { true },
            { error("directory") }) { _, _ -> error("audio") }.isEmpty())
        var opens = 0
        cache.page(listOf("Artist"), listing, 0, { false }, { MusicCatalog.Listing(listOf(track)) }) { _, row ->
            assertEquals(track, row)
            opens++
            throw IllegalArgumentException()
        }
        assertEquals(1, opens)
    }
}
