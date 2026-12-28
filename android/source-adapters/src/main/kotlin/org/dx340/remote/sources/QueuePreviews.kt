package org.dx340.remote.sources

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.SystemClock
import java.io.DataInputStream
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Reads public MediaDescription artwork on an explicit queue or library browse.
 * The caller never supplies a URI. No path or provider token is reconstructed,
 * retained on disk, logged or sent over Bluetooth. No UI access or network API.
 */
internal class QueuePreviews(private val context: Context, private val main: Handler) {
    private val worker = Executors.newSingleThreadExecutor { Thread(it, "QueueImages") }
    // Cancellation can itself make a blocking call to the source's provider.
    private val canceller = ThreadPoolExecutor(0, 1, 10, TimeUnit.SECONDS, ArrayBlockingQueue(1),
        { Thread(it, "StopQueueImage") }, ThreadPoolExecutor.DiscardPolicy())
    private val pending = mutableMapOf<CancellationSignal, () -> Unit>()
    private var outstanding = 0
    private val clearing = AtomicBoolean()
    private val pictures = MusicPreviews()

    fun invalidate() {
        pending.values.toList().forEach { it() }
        if (!worker.isShutdown && clearing.compareAndSet(false, true)) worker.execute {
            clearing.set(false)
            pictures.clear()
        }
    }

    fun close() {
        invalidate()
        worker.shutdownNow()
        canceller.shutdown()
    }

    private fun provider(pkg: String): String? {
        val apple = pkg == APPLE
        val authority = if (apple) "$pkg.provider.ArtworkProvider" else pkg
        val type = if (apple) "$pkg.provider.ArtworkContentProvider" else "$pkg.services.AlbumCoverContentProvider"
        val info = context.packageManager.resolveContentProvider(authority, 0) ?: return null
        return authority.takeIf {
            info.packageName == pkg && info.name == type && info.exported && info.enabled &&
                info.readPermission == null && info.pathPermissions.isNullOrEmpty()
        }
    }

    private fun read(pkg: String, authority: String, uri: Uri, signal: CancellationSignal): MusicPreviews.Tile? {
        if (uri.scheme != "content" || uri.encodedAuthority != authority || uri.fragment != null ||
            uri.toString().length > 1024 || uri.toString().contains("http", true) ||
            uri.pathSegments.any { it == "." || it == ".." || ':' in it || '/' in it || it.any(Char::isISOControl) }) return null
        if (pkg == APPLE) {
            if (uri.pathSegments.size != 4 || uri.lastPathSegment?.toLongOrNull() == null ||
                !appleQuery(uri.queryParameterNames.associateWith { uri.getQueryParameters(it) })) return null
        } else if (uri.query != null || uri.pathSegments.size != 6) return null

        // loadThumbnail is unsupported by both tested providers. Their own
        // read-only image descriptors have known length. Reject streams/pipes.
        val descriptor = context.contentResolver.openAssetFileDescriptor(uri, "r", signal) ?: return null
        val bytes = descriptor.use { file ->
            val size = file.length
            if (size !in 24L..2_097_152L || file.parcelFileDescriptor.statSize < size) return null
            signal.throwIfCanceled()
            DataInputStream(file.createInputStream()).use { input ->
                ByteArray(size.toInt()).also { input.readFully(it) }
            }
        }
        signal.throwIfCanceled()
        return pictures.picture(bytes)
    }

    /** Count a timed-out provider call until its worker really returns. An
     * unavailable image must never delay playback or accumulate work. */
    fun request(pkg: String, icons: List<Uri?>, known: Set<String>, nativeIcons: List<Bitmap?>? = null,
                done: (Map<Int, MusicPreviews.Tile>, Int) -> Unit) {
        require(nativeIcons == null || nativeIcons.size == icons.size &&
            (pkg == MANGO && icons.size <= 25 || pkg == APPLE && icons.size <= WINDOW))
        if (outstanding >= 2 || worker.isShutdown ||
            icons.none { it != null } && nativeIcons.orEmpty().none { it != null }) return done(emptyMap(), icons.size)
        val signal = CancellationSignal()
        val expired = AtomicBoolean()
        val deadline = SystemClock.elapsedRealtime() + 2600
        lateinit var timeout: Runnable
        fun finish(tiles: Map<Int, MusicPreviews.Tile>, visited: Int = icons.size) {
            if (pending.remove(signal) == null) return
            main.removeCallbacks(timeout)
            done(tiles, visited)
        }
        val cancel = {
            expired.set(true)
            canceller.execute { signal.cancel() }
            finish(emptyMap())
        }
        outstanding++
        pending[signal] = cancel
        timeout = Runnable(cancel)
        main.postDelayed(timeout, 3350)
        worker.execute {
            val tiles = mutableMapOf<Int, MusicPreviews.Tile>()
            val local = mutableMapOf<Uri, MusicPreviews.Tile>()
            val seen = mutableSetOf<String>()
            var visited = icons.size
            val owner = runCatching { if (expired.get()) null else provider(pkg) }.getOrNull()
            if (owner != null || nativeIcons != null) {
                for ((index, uri) in icons.withIndex()) {
                    if (expired.get() || SystemClock.elapsedRealtime() >= deadline) {
                        visited = index
                        break
                    }
                    val direct = nativeIcons?.get(index)
                    if (direct != null) {
                        val picture = runCatching { pictures.picture(direct) }.getOrNull()
                        if (picture != null) {
                            tiles[index] = picture
                            continue
                        }
                    }
                    if (uri == null || owner == null) continue
                    val tile = local[uri] ?: try {
                        read(pkg, owner, uri, signal)
                    } catch (_: Exception) { null } ?: continue
                    local[uri] = tile
                    tiles[index] = tile
                    if (nativeIcons == null && tile.key.take(16) !in known &&
                        seen.add(tile.key) && seen.size > MusicCatalog.PREVIEW_PAGE_SIZE) break
                }
            }
            main.post {
                outstanding--
                finish(tiles, visited)
            }
        }
    }

    companion object {
        const val APPLE = "com.apple.android.music"
        const val MANGO = "com.ibasso.music"
        const val WINDOW = 12

        // The public queue has both album covers (with a track ID) and
        // individual widescreen thumbnails (token alone) on Apple Music 7.1.
        fun appleQuery(fields: Map<String, List<String>>): Boolean {
            if (fields.keys.any { it != "token" && it != "trackPid" }) return false
            if ("trackPid" in fields && fields["trackPid"]?.singleOrNull()?.toLongOrNull() == null) return false
            val token = fields["token"]?.singleOrNull() ?: return false
            return token.length in 1..250 && token.isNotBlank() && ':' !in token &&
                !token.startsWith('/') && ".." !in token && !token.contains("http", true) &&
                token.none(Char::isISOControl)
        }
        fun supported(pkg: String, app: SourceApp) = app.available && when (pkg) {
            APPLE -> app.version == "7.1.0" && app.code == 1635L
            MANGO -> app.version == "4.1.37" && app.code == 240L
            else -> false
        }
    }
}
