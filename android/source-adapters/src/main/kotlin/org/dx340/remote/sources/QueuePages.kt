package org.dx340.remote.sources

import org.json.JSONArray
import org.json.JSONObject

/** A bounded window of the current public source queue, never a playback operation. */
object QueuePages {
    data class Entry(val id: String, val title: String, val mangoPlayable: Boolean? = null)
    const val MAX_ITEMS = 10000
    const val MAX_PAGE_BYTES = 49152

    internal fun known(args: JSONObject): Set<String>? {
        if (!args.has("knownCovers")) return null
        val values = args.optJSONArray("knownCovers") ?: error("INVALID_ARGUMENT")
        require(values.length() <= 96) { "INVALID_ARGUMENT" }
        val key = Regex("[a-f0-9]{16}")
        return (0 until values.length()).map {
            val value = values.opt(it)
            require(value is String && key.matches(value)) { "INVALID_ARGUMENT" }
            value
        }.toSet()
    }

    // Only clip the tail. No missing cover can remove a song from the queue.
    // A cold page has at most five distinct JPEG payloads. A whole album with
    // one repeating picture can fit in the same read.
    internal fun decorate(page: JSONObject, tiles: Map<Int, MusicPreviews.Tile>, known: Set<String>,
                          visited: Int = Int.MAX_VALUE) {
        val items = page.getJSONArray("items")
        val distinct = mutableSetOf<String>()
        // Stop before a slow provider's unvisited tail. The next GET_QUEUE
        // resumes there. An absent provider must still allow browsing.
        var limit = minOf(visited.coerceAtLeast(1), items.length())
        for (index in 0 until limit) {
            val key = tiles[index]?.key ?: continue
            if (key.take(16) !in known && distinct.add(key) && distinct.size > MusicCatalog.PREVIEW_PAGE_SIZE) {
                limit = index
                break
            }
        }
        if (limit < items.length()) {
            while (items.length() > limit) items.remove(items.length() - 1)
            page.put("nextOffset", page.getInt("offset") + limit)
        }
        MusicPreviews.attach(page, tiles.filterKeys { it in 0 until items.length() }, known, MAX_PAGE_BYTES)
    }

    fun render(queue: List<Entry>, revision: String, args: JSONObject, window: Int = 50,
               marker: ((Int) -> String?)? = null): JSONObject {
        require(window in 1..50) { "INVALID_ARGUMENT" }
        val rawOffset = if (args.has("offset")) args.get("offset") else 0
        require(rawOffset is Int || rawOffset is Long) { "INVALID_ARGUMENT" }
        val offsetLong = (rawOffset as Number).toLong()
        require(offsetLong in 0..MAX_ITEMS.toLong()) { "INVALID_ARGUMENT" }
        val offset = offsetLong.toInt()
        require(queue.size <= MAX_ITEMS) { "QUEUE_LIMIT" }
        val expected = if (args.isNull("revision")) null else args.get("revision").also {
            require(it is String) { "INVALID_ARGUMENT" }
        } as String
        require((offset == 0 && expected == null) || expected == revision) { "STALE_LIBRARY" }
        require(offset <= queue.size) { "INVALID_ARGUMENT" }
        val items = JSONArray()
        val result = JSONObject().put("revision", revision).put("offset", offset).put("total", queue.size).put("items", items)
        fun continuation() { result.put("nextOffset", (offset + items.length()).takeIf { it < queue.size } ?: JSONObject.NULL) }
        for (index in offset until minOf(offset + window, queue.size)) {
            val entry = queue[index]
            items.put(JSONObject().put("id", entry.id).put("title", entry.title).apply {
                entry.mangoPlayable?.let { put("mangoPlayable", it) }
                if (entry.mangoPlayable == true) marker?.invoke(index)?.let { put("mangoTrackKey", it) }
            })
            continuation()
            if (result.toString().toByteArray(Charsets.UTF_8).size > MAX_PAGE_BYTES) {
                items.remove(items.length() - 1)
                require(items.length() > 0) { "MESSAGE_TOO_LARGE" }
                break
            }
        }
        continuation()
        return result
    }
}
