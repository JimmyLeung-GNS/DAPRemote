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

internal typealias QueuePictures = PreviewBatch<Uri, MusicPreviews.Tile>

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
                !appleQuery(uri.queryParameterNames.associateWith { uri.getQueryParameters(it) }, uri.encodedQuery)) return null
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
                browser: Boolean = false, done: (QueuePictures, Int) -> Unit) {
        require(pkg == MANGO || pkg == APPLE)
        require(!browser || pkg == MANGO)
        require(icons.size <= (if (browser) 25 else WINDOW) &&
            (nativeIcons == null || nativeIcons.size == icons.size))
        if (outstanding >= 2 || worker.isShutdown ||
            icons.none { it != null } && nativeIcons.orEmpty().none { it != null }) return done(QueuePictures(), icons.size)
        val generations = nativeIcons?.map { it?.takeUnless { image -> image.isRecycled }?.generationId }
        val signal = CancellationSignal()
        val expired = AtomicBoolean()
        val deadline = SystemClock.elapsedRealtime() + 2600
        lateinit var timeout: Runnable
        fun finish(tiles: QueuePictures, visited: Int = icons.size) {
            if (pending.remove(signal) == null) return
            main.removeCallbacks(timeout)
            done(tiles, visited)
        }
        val cancel = {
            expired.set(true)
            canceller.execute { signal.cancel() }
            finish(QueuePictures())
        }
        outstanding++
        pending[signal] = cancel
        timeout = Runnable(cancel)
        main.postDelayed(timeout, 3350)
        worker.execute {
            val tiles = QueuePictures(preferEmbedded = browser)
            val seen = mutableSetOf<String>()
            var visited = icons.size
            val owner = runCatching { if (expired.get()) null else provider(pkg) }.getOrNull()
            if (owner != null || nativeIcons != null) {
                for ((index, uri) in icons.withIndex()) {
                    if (expired.get() || SystemClock.elapsedRealtime() >= deadline) {
                        visited = index
                        break
                    }
                    val generation = generations?.get(index)
                    val tile = tiles.resolve(index, uri, generation, read = { key ->
                        if (owner == null || expired.get()) null else read(pkg, owner, key, signal)
                    }, picture = {
                        nativeIcons?.get(index)?.takeIf { !expired.get() && !it.isRecycled &&
                            it.generationId == generation }?.let(pictures::picture)
                    }) ?: continue
                    if (!browser && tile.key.take(16) !in known &&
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
        const val APPLE = SupportedSources.APPLE
        const val MANGO = SupportedSources.MANGO
        const val WINDOW = 12

        // Apple Music 7.1 supplies token-only, token + trackPid, and occasionally
        // a single decimal trackPid. Accept the latter only as an exact query on
        // the original session URI. Never build a request from an ID or drop a
        // malformed token to try another variant.
        fun appleQuery(fields: Map<String, List<String>>, encoded: String? = null): Boolean {
            if (fields.keys.any { it != "token" && it != "trackPid" }) return false
            if ("trackPid" in fields) {
                val id = fields["trackPid"]?.singleOrNull()?.toLongOrNull() ?: return false
                if ("token" !in fields) return id != 0L && encoded == "trackPid=$id"
            }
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
