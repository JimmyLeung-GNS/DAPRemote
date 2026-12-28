package org.dx340.remote.sources

import org.json.JSONObject

/** A display hint for an explicit library page. Do not infer an album,
 * return a queue ID or create a playback target from matching credits. */
internal object LibraryArtwork {
    data class Credit(val title: String, val artist: String)
    data class Window(val credits: List<Credit>, val missing: List<Int>, val mangoStart: Int?, val total: Int?)

    fun window(page: JSONObject, mango: Boolean): Window? {
        if (page.opt("uiAssisted") != true || page.opt("continuous") != true ||
            page.opt("atEnd") == true || page.opt("albumTracks") == true ||
            page.has("appleSongQuery") || page.optString("revision").isBlank()) return null
        val total = if (mango) {
            if (page.opt("mangoPlaylist") != true) return null
            page.opt("mangoPlaylistSize") as? Int ?: return null
        } else {
            if (page.opt("appleLayout") != "tracks" ||
                page.optString("appleSection") !in setOf("", "Songs") || page.has("mangoPlaylist")) return null
            null
        }
        val rows = page.optJSONArray("items") ?: return null
        // A complete two-song Mango playlist has a size and absolute ordinals.
        val minimum = if (mango && total == 2) 2 else 3
        if (rows.length() !in minimum..QueuePreviews.WINDOW) return null
        val credits = mutableListOf<Credit>()
        val missing = mutableListOf<Int>()
        var start: Int? = null
        for (i in 0 until rows.length()) {
            val row = rows.optJSONObject(i) ?: return null
            if (row.opt("playable") != true || row.opt("browsable") != false) return null
            val title = row.opt("title") as? String ?: return null
            val artist = row.opt("subtitle") as? String ?: return null
            if (listOf(title, artist).any { it.isBlank() || it != it.trim() || it.endsWith("…") ||
                it.endsWith("...") || it.any(Char::isISOControl) } || title.length >= 128 || artist.length >= 64) return null
            val position = row.opt("position") as? Int
            if (position == null && !row.isNull("position") || position != null && position !in 0..1_000_000) return null
            if (i == 0) start = position
            if (position != start?.plus(i) || mango && (position == null || position !in 1..total!!)) return null
            credits.add(Credit(title, artist))
            if (!row.has("thumbKey") && !row.has("thumb")) missing.add(i)
        }
        if (missing.isEmpty() || credits.toSet().size != credits.size) return null
        return Window(credits, missing, if (mango) start!! - 1 else null, total)
    }

    /** Require the whole visible sequence, with every complete credit unique
     * in the entire current queue. Mango also exposes size and 1-based rows. */
    fun align(view: Window, size: Int, credit: (Int) -> Credit?): Int? {
        if (size !in view.credits.size..QueuePages.MAX_ITEMS || view.total != null && size != view.total) return null
        val positions = view.credits.withIndex().associate { it.value to it.index }
        val seen = mutableSetOf<Int>()
        var start = view.mangoStart
        for (i in 0 until size) {
            val index = positions[credit(i) ?: continue] ?: continue
            if (!seen.add(index)) return null
            if (start == null) start = i - index
            if (i - index != start) return null
        }
        return start?.takeIf { it >= 0 && seen.size == view.credits.size }
    }
}
