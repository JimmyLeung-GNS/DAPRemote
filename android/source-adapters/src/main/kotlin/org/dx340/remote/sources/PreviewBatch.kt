package org.dx340.remote.sources

/** One bounded page. Only a successful provider read belongs to its URI.
 * Embedded artwork belongs to a single row and a particular bitmap generation. */
internal class PreviewBatch<K : Any, T : Any>(private val preferEmbedded: Boolean = false) {
    private val shared = mutableMapOf<K, T>()
    private val rows = mutableMapOf<Int, T>()
    private val embedded = mutableMapOf<Int, Int>()

    fun resolve(index: Int, key: K?, generation: Int?, read: (K) -> T?, picture: () -> T?): T? {
        fun provider(): T? {
            if (key == null) return null
            return shared[key] ?: try { read(key) } catch (_: Exception) { null }
                ?.also { shared[key] = it }
        }
        fun direct(): T? {
            if (generation == null) return null
            val image = try { picture() } catch (_: Exception) { null }
            if (image != null) embedded[index] = generation
            return image
        }
        val tile = if (preferEmbedded) direct() ?: provider() else provider() ?: direct()
        if (tile != null) rows[index] = tile
        return tile
    }

    /** Keep independent provider images even if an unused bitmap changed. */
    fun verified(generation: (Int) -> Int?): Map<Int, T> =
        if (embedded.isEmpty()) rows else rows.filterKeys { i -> i !in embedded || embedded[i] == generation(i) }
}
