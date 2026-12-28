package org.dx340.remote.sources

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.util.Base64

/** Runs on MusicDirectory. Only small generated thumbnails survive a request.
 * A folder tile represents an illustrated recording in that folder.
 * A blank first track should not hide an otherwise illustrated album.
 * Each song uses its own metadata, including on multi-artist compilations. */
internal class MusicPreviews {
    data class Tile(val key: String, val jpeg: String)

    private val files = object : LinkedHashMap<Pair<List<String>, MusicCatalog.Entry>, Tile>(256, .75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Pair<List<String>, MusicCatalog.Entry>, Tile>) =
            size > 1024
    }
    private val pictures = object : LinkedHashMap<String, Tile>(64, .75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Tile>) = size > 128
    }

    fun clear() {
        files.clear()
        pictures.clear()
    }

    fun page(folder: List<String>, rows: MusicCatalog.Listing, page: Int, expired: () -> Boolean,
             children: (List<String>) -> MusicCatalog.Listing,
             read: (List<String>, MusicCatalog.Entry) -> ByteArray?): Map<Int, Tile> {
        val tiles = mutableMapOf<Int, Tile>()
        val size = rows.pageSize(folder, previews = true)
        for ((i, row) in rows.rows.drop(page * size).take(size).withIndex()) {
            if (expired()) break
            try {
                val path = if (row.directory) {
                    // No speculative tree walk at the Music root. Look just one
                    // level into the album folders of an already opened artist.
                    if (folder.isEmpty() || folder.size >= MusicCatalog.MAX_DEPTH) continue
                    folder + row.name
                } else folder
                val candidates = if (row.directory) folderCandidates(children(path).rows)
                    else listOfNotNull(row.takeIf { it.hasPreviewFormat })
                for (entry in candidates) {
                    if (expired()) break
                    val key = path to entry
                    val tile = files[key] ?: try {
                        read(path, entry)?.let { picture(it) }?.also { files[key] = it }
                    } catch (e: SecurityException) { throw e }
                    catch (_: Exception) { null }
                    if (tile != null) {
                        tiles[i] = tile
                        break
                    }
                }
            } catch (e: SecurityException) {
                throw e
            } catch (_: Exception) {
                // A damaged tag or a concurrently removed track must not hide
                // the directory or shift any of its playback handles.
            }
        }
        return tiles
    }

    fun picture(bytes: ByteArray): Tile? {
        val id = hash(bytes)
        return pictures[id] ?: thumbnail(bytes)?.also { pictures[id] = it }
    }

    private fun thumbnail(bytes: ByteArray): Tile? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        val long = maxOf(options.outWidth, options.outHeight)
        val short = minOf(options.outWidth, options.outHeight)
        if (long !in 16..8192 || short * 3 < long || options.outMimeType !in
            setOf("image/jpeg", "image/png", "image/webp")) return null
        options.inJustDecodeBounds = false
        while (long / options.inSampleSize.coerceAtLeast(1) > 192)
            options.inSampleSize = options.inSampleSize.coerceAtLeast(1) * 2
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        return try { picture(bitmap) } finally { bitmap.recycle() }
    }

    // MediaBrowser can supply an icon directly. Its bitmap belongs to the
    // source, even when a square crop returns the original bitmap.
    fun picture(bitmap: Bitmap): Tile? {
        if (bitmap.isRecycled) return null
        val side = minOf(bitmap.width, bitmap.height)
        val long = maxOf(bitmap.width, bitmap.height)
        if (long !in 16..2048 || side * 3 < long) return null
        val square = Bitmap.createBitmap(bitmap, (bitmap.width - side) / 2, (bitmap.height - side) / 2, side, side)
        try {
            for ((pixels, quality) in listOf(56 to 64, 40 to 50, 28 to 35)) {
                val scaled = Bitmap.createScaledBitmap(square, pixels, pixels, true)
                val out = ByteArrayOutputStream()
                try {
                    if (!scaled.compress(Bitmap.CompressFormat.JPEG, quality, out) || out.size() > 1700) continue
                    val jpeg = out.toByteArray()
                    val encoded = Base64.getEncoder().encodeToString(jpeg)
                    if (encoded.length + encoded.count { it == '/' } > 2500) continue
                    return Tile(hash(jpeg), encoded)
                } finally {
                    if (scaled !== square) scaled.recycle()
                }
            }
        } finally {
            if (square !== bitmap) square.recycle()
        }
        return null
    }

    companion object {
        // Keep the existing per-page deadline. Never descend into siblings
        // or use a folder's representative as another song's own picture.
        fun folderCandidates(rows: List<MusicCatalog.Entry>): List<MusicCatalog.Entry> =
            (rows.asSequence().filter { it.playable } +
                rows.asSequence().filter { !it.playable && it.hasPreviewFormat }).take(4).toList()

        private fun hash(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { "%02x".format(it.toInt() and 255) }

        /** One payload per distinct cover. Never send a bare reference for an
         * unsent, unknown image. Leave space for the enclosing BLE message. */
        fun attach(result: JSONObject, tiles: Map<Int, Tile>, known: Set<String>, maxBytes: Int = 51000,
                   budget: Int = 13500, queueHint: Boolean = false) {
            if (tiles.isEmpty()) return
            val rows = result.getJSONArray("items")
            val sent = mutableSetOf<String>()
            var remaining = minOf(budget, maxBytes - result.toString().toByteArray().size)
            for ((index, image) in tiles) {
                val row = rows.getJSONObject(index)
                if (queueHint && (row.has("thumbKey") || row.has("thumb"))) continue
                val send = image.key.take(16) !in known && image.key !in sent
                val cost = (if (queueHint) 130 else 110) + if (send) image.jpeg.length + image.jpeg.count { it == '/' } else 0
                if (cost > remaining) continue
                remaining -= cost
                row.put(if (queueHint) "queueThumbKey" else "thumbKey", image.key)
                if (send) {
                    row.put(if (queueHint) "queueThumb" else "thumb", image.jpeg)
                    sent.add(image.key)
                }
            }
        }
    }
}
