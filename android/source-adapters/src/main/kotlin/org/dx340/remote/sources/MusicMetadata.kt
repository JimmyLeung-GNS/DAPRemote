package org.dx340.remote.sources

import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.charset.Charset

/** Seek only to container metadata in a validated Music document. In particular,
 * a WAV's ID3 chunk can follow gigabytes of samples. Never buffer audio data. */
internal class MusicMetadata(private val channel: FileChannel) {
    private val size = channel.size()
    private val maxPicture = 5 * 1024 * 1024
    private var remaining = maxPicture + 128 * 1024

    private fun read(at: Long, length: Int): ByteArray {
        require(at >= 0 && length in 1..remaining && at <= size - length)
        remaining -= length
        val buf = ByteBuffer.allocate(length)
        while (buf.hasRemaining()) require(channel.read(buf, at + buf.position()) > 0)
        return buf.array()
    }

    private fun ByteArray.id(offset: Int = 0) = String(this, offset, 4, Charsets.US_ASCII)
    private fun ByteArray.uint(at: Int, count: Int = 4, little: Boolean = false, sync: Boolean = false): Long {
        var n = 0L
        repeat(count) {
            val byte = this[at + if (little) count - it - 1 else it].toInt() and 255
            if (sync) require(byte < 128)
            n = n * (if (sync) 128 else 256) + byte
        }
        return n
    }

    private data class Span(val start: Long, val bytes: Int)
    private var picture: Span? = null
    private var front = false

    private fun remember(kind: Long, start: Long, bytes: Long) {
        if (kind != 3L && kind != 0L || bytes !in 24L..maxPicture.toLong()) return
        if (front || picture != null && kind == 0L) return
        picture = Span(start, bytes.toInt())
        front = kind == 3L
    }

    fun embedded(): ByteArray? {
        when (read(0, 4).id()) {
            "fLaC" -> flac()
            "RIFF" -> wave(false)
            else -> if (size >= 16 && read(4, 8).id() == "ftyp") m4a() else return null
        }
        val span = picture ?: return null
        val data = read(span.start, span.bytes)
        // Validate the actual signature. A FLAC block labelled JPEG can
        // contain a static WebP. The decoder still checks image dimensions.
        return data.takeIf {
            it.uint(0, 3) == 0xffd8ffL ||
                (it.uint(0) == 0x89504e47L && it.uint(4) == 0x0d0a1a0aL) ||
                (it.id() == "RIFF" && it.uint(4, little = true) + 8 == it.size.toLong() &&
                    it.id(8) == "WEBP" && (it.id(12) in setOf("VP8 ", "VP8L") ||
                    it.id(12) == "VP8X" && it[20].toInt() and 2 == 0))
        }
    }

    // Only the cover of an ordinary M4A in shared Music. Skip mdat by
    // length even if it precedes moov. Never scan the media for markers.
    private fun m4a() {
        val path = listOf("moov", "udta", "meta", "ilst", "covr", "data")
        var start = 0L
        var end = size
        var boxes = 0
        for (label in path) {
            var next = -1L
            var limit = -1L
            var pos = start
            while (pos < end) {
                if (++boxes > 256 || end - pos < 8) return
                val header = read(pos, 8)
                val type = header.id(4)
                var count = header.uint(0)
                val bytes = if (count == 1L) 16 else 8
                if (end - pos < bytes) return
                if (bytes == 16) count = ByteBuffer.wrap(read(pos + 8, 8)).long
                else if (count == 0L) count = end - pos
                if (count < bytes || count > end - pos) return
                if (pos == 0L && (type != "ftyp" || count < bytes + 8 ||
                        read(pos + bytes, 4).id() != "M4A ")) return
                if (type == label) {
                    if (next >= 0) return // Ambiguous container or multiple covers.
                    next = pos + bytes
                    limit = pos + count
                }
                pos += count
            }
            if (next < 0) return
            start = next
            end = limit
            if (label == "meta") {
                if (end - start < 4 || read(start, 4).uint(0) != 0L) return
                start += 4
            }
        }
        if (end - start < 8 || read(start, 4).uint(0) !in 13L..14L) return
        remember(3, start + 8, end - start - 8)
    }

    private fun flac() {
        var pos = 4L
        repeat(64) {
            val block = read(pos, 4)
            pos += 4
            val end = pos + block.uint(1, 3)
            require(end <= size)
            if ((block[0].toInt() and 127) == 6 && end - pos >= 32) {
                val info = read(pos, 8)
                val mime = info.uint(4)
                if (mime in 0..128 && pos + 32 + mime <= end) {
                    val lenAt = pos + 8 + mime
                    val dataAt = lenAt + 24 + read(lenAt, 4).uint(0)
                    if (dataAt <= end && read(dataAt - 4, 4).uint(0) == end - dataAt)
                        remember(info.uint(0), dataAt, end - dataAt)
                }
            }
            if (front || block[0] < 0) return
            pos = end
        }
    }

    /** Android's extractor can return just the duration for a tagged WAV.
     * Preserve absent values. Do not use names inferred from the path as tags. */
    private var onlyLatin1 = true
    fun waveTags(recording: MusicCatalog.File? = null, song: MusicLyrics.Song? = null): MangoLyricMatch.Tags? {
        if (read(0, 4).id() != "RIFF") return null
        val tags = wave(true) ?: return null
        return if (onlyLatin1 && song != null && recording != null)
            checkedEncoding(tags, recording, song) else tags
    }

    companion object {
        // Some older WAV exporters wrote GB18030 bytes but marked every
        // ID3 text field as Latin-1. Keep the literal reading unless the
        // alternative explains the entire recording, not just the title.
        fun checkedEncoding(tags: MangoLyricMatch.Tags, file: MusicCatalog.File,
                            song: MusicLyrics.Song): MangoLyricMatch.Tags {
            val artist = tags.artist ?: return tags
            val duration = tags.durationMs ?: return tags
            if (artist.none { it.code > 127 } || MusicLyrics.sameTag(artist, song.artist) ||
                song.artist.none { it in '\u3040'..'\u30ff' || it in '\u3400'..'\u9fff' } ||
                !MusicLyrics.sameTag(file.parent.firstOrNull(), song.artist) ||
                !MusicLyrics.matchesTitle(file.entry.name, song.title) ||
                duration !in (song.duration - 1)..(song.duration + 1) || duration <= 0) return tags
            val charset = try { Charset.forName("GB18030") } catch (_: IllegalArgumentException) { return tags }
            fun alternate(value: String?, expected: String): String? {
                if (value.isNullOrBlank() || value.any { it.code > 255 }) return null
                val bytes = value.toByteArray(Charsets.ISO_8859_1)
                val corrected = try {
                    charset.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
                } catch (_: java.nio.charset.CharacterCodingException) { return null }
                return corrected.takeIf { MusicLyrics.sameTag(it, expected) && it.toByteArray(charset).contentEquals(bytes) }
            }
            return MangoLyricMatch.Tags(alternate(tags.title, song.title) ?: return tags,
                alternate(artist, song.artist) ?: return tags,
                alternate(tags.album, song.album) ?: return tags, duration)
        }
    }

    private fun wave(tags: Boolean): MangoLyricMatch.Tags? {
        val header = read(4, 8)
        val end = header.uint(0, little = true) + 8
        require(end <= size && header.id(4) == "WAVE")
        var pos = 12L
        val fields = mutableMapOf<String, String>()
        var byteRate = 0L
        var samples = 0L
        var chunks = 0
        while (pos + 8 <= end) {
            require(++chunks <= 64)
            val chunk = read(pos, 8)
            val length = chunk.uint(4, little = true)
            pos += 8
            require(pos + length <= end)
            when (chunk.id().lowercase()) {
                "fmt " -> if (tags && length >= 16) {
                    val fmt = read(pos, 16)
                    if (fmt.uint(0, 2, true) in setOf(1L, 3L, 65534L)) byteRate = fmt.uint(8, little = true)
                }
                "data" -> if (tags) {
                    require(samples == 0L)
                    samples = length
                }
                "id3 " -> if (length >= 10) id3(pos, pos + length, if (tags) fields else null)
            }
            if (!tags && front) return null
            pos += length + length % 2
        }
        if (!tags || samples <= 0 || byteRate <= 0) return null
        return MangoLyricMatch.Tags(fields["TIT2"], fields["TPE1"], fields["TALB"],
            (samples * 1000 + byteRate / 2) / byteRate)
    }

    private fun id3(start: Long, end: Long, fields: MutableMap<String, String>?) {
        val tag = read(start, 10)
        val version = tag[3].toInt()
        if (tag.uint(0, 3) != 0x494433L || version !in 3..4) return
        // Several WAV exporters append a v2.4 footer. The syncsafe
        // size excludes that footer, which must never be read as a frame.
        val footer = version == 4 && tag[5].toInt() == 0x10
        if (!footer && tag[5].toInt() != 0) return
        var pos = start + 10
        val limit = pos + tag.uint(6, sync = true)
        require(limit <= end)
        if (footer) {
            require(limit + 10 <= end)
            val tail = read(limit, 10)
            require(tail.uint(0, 3) == 0x334449L && (3..9).all { tag[it] == tail[it] })
        }
        repeat(128) {
            if (pos + 10 > limit) return
            val frame = read(pos, 10)
            if (frame[0].toInt() == 0) return
            pos += 10
            val length = frame.uint(4, sync = version == 4)
            require(length > 0 && pos + length <= limit)
            if (frame[9].toInt() == 0) {
                val key = frame.id()
                if (key == "APIC" && fields == null && length in 30L..(maxPicture + 2048L)) {
                    val head = read(pos, minOf(2048L, length).toInt())
                    val typeAt = (1 until head.size).firstOrNull { head[it].toInt() == 0 }?.plus(1)
                    if (typeAt != null && typeAt + 2 < head.size && head[0].toInt() in 0..3) {
                        val width = if (head[0].toInt() in 1..2) 2 else 1
                        var i = typeAt + 1
                        while (i + width <= head.size && head.uint(i, width) != 0L) i += width
                        if (i + width <= head.size) {
                            i += width
                            remember(head.uint(typeAt, 1), pos + i, length - i)
                            if (front) return
                        }
                    }
                } else if (fields != null && key in setOf("TIT2", "TPE1", "TALB") && length in 2..2048) {
                    val raw = read(pos, length.toInt())
                    if (raw[0].toInt() != 0) onlyLatin1 = false
                    val encoding = when (raw[0].toInt()) {
                        0 -> Charsets.ISO_8859_1
                        1 -> Charsets.UTF_16
                        2 -> Charsets.UTF_16BE
                        3 -> Charsets.UTF_8
                        else -> error("Invalid ID3 encoding")
                    }
                    val value = encoding.newDecoder().decode(ByteBuffer.wrap(raw, 1, raw.size - 1))
                        .toString().trimEnd('\u0000')
                    if (value.isNotBlank()) require(fields.put(key, value) == null)
                }
            }
            pos += length
        }
    }
}
