package org.dx340.remote.sources

import android.graphics.Bitmap
import android.util.LruCache
import java.io.ByteArrayOutputStream
import java.security.MessageDigest

/** Only public MediaMetadata artwork. No source-private files or network fetches. */
class ArtworkRepository {
    private val images = object : LruCache<String, ByteArray>(1024 * 1024) {
        override fun sizeOf(key: String, value: ByteArray) = value.size
    }
    private val latest = mutableMapOf<String, Pair<Int, String>>()
    // Watch links get the same small, bounded JPEG format as Music rows.
    // Only scale an already public playback image, never open another source.
    private val previews = MusicPreviews()
    private var watchKey: String? = null
    private var watchTile: MusicPreviews.Tile? = null
    internal fun rememberPreview(tile: MusicPreviews.Tile): String? {
        val bytes = runCatching { java.util.Base64.getDecoder().decode(tile.jpeg) }.getOrNull() ?: return null
        if (bytes.size !in 1..1700 || hash(bytes) != tile.key) return null
        images.put(tile.key, bytes)
        watchTile = tile
        watchKey = tile.key
        return tile.key
    }

    private fun hash(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { "%02x".format(it.toInt() and 255) }
    internal fun watchImage(key: String): MusicPreviews.Tile? {
        val bytes = images.get(key) ?: return null
        // A normal timer refresh should do no hashing, decoding or scaling.
        if (watchKey != key) {
            watchTile = runCatching { previews.picture(bytes) }.getOrNull()
            watchKey = key
        }
        return watchTile
    }
    fun remember(source: String, bitmap: Bitmap?): String? {
        if (bitmap == null || bitmap.isRecycled) return null
        latest[source]?.takeIf { it.first == bitmap.generationId && images.get(it.second) != null }?.let { return it.second }
        val scale = minOf(1.0, 256.0 / maxOf(bitmap.width, bitmap.height))
        val small = Bitmap.createScaledBitmap(bitmap, maxOf(1, (bitmap.width * scale).toInt()), maxOf(1, (bitmap.height * scale).toInt()), true)
        val out = ByteArrayOutputStream()
        var quality = 80
        try {
            do {
                out.reset()
                if (!small.compress(Bitmap.CompressFormat.JPEG, quality, out)) return null
                quality -= 15
            } while (out.size() > 44 * 1024 && quality >= 20)
        } finally {
            if (small !== bitmap) small.recycle()
        }
        if (out.size() !in 1..44 * 1024) return null
        val bytes = out.toByteArray()
        val key = hash(bytes)
        images.put(key, bytes); latest[source] = bitmap.generationId to key; return key
    }
    fun get(key: String): ByteArray? = images.get(key)
}
