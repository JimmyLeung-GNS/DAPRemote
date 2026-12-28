package org.dx340.remote.sources

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.security.MessageDigest

/** The phone gets opaque handles, never a filesystem path, document ID or permission.
 * Directory handles survive paging. A file handle is bound to one exact listing. */
internal class MusicCatalog {
    companion object {
        const val ROOT = "music:root"
        const val DIRECTORY = "music:folder:"
        // This is a direct listing but playback needs Mango's longer assisted preparation budget.
        const val FILE = "mango-ui:music:"
        const val PAGE_SIZE = 25
        // Five different pictures fit even on a cold phone. The phone appends
        // these windows automatically. Never change the window for cache hits.
        const val PREVIEW_PAGE_SIZE = 5
        const val LIMIT = 10000
        const val MAX_DEPTH = 20
        fun validName(name: String) = name.isNotBlank() && name.length <= 255 && !name.startsWith(".") &&
            name.none { it.isISOControl() || it == '/' || it == '\\' }
        fun supported(name: String) = name.endsWith(".flac", true) || name.endsWith(".wav", true)
        fun include(name: String, directory: Boolean) = validName(name) &&
            (directory || supported(name) || name.substringAfterLast('.', "").lowercase() in
                setOf("m4a", "mp3", "aac", "dsf", "dff", "aiff", "ape", "alac", "ogg", "opus", "wv", "wma"))
    }
    data class Entry(val name: String, val directory: Boolean, val bytes: Long, val modified: Long) {
        val playable get() = !directory && supported(name) && bytes > 0 && modified > 0
        // A public M4A may supply a cover without authorizing playback or lyrics.
        val hasPreviewFormat get() = playable || canCheckDuration && name.endsWith(".m4a", true)
        // A listed recording may help rule out a namesake by duration.
        // This grants neither a playback handle nor access to its sidecar.
        val canCheckDuration get() = !directory && bytes > 0 && modified > 0 && include(name, false)
    }
    /** Computed on the directory worker. Include off-screen entries, since
     * insertion or replacement can shift a later page without changing total. */
    class Listing(entries: List<Entry>, sidecars: Set<String> = emptySet()) {
        private fun spelling(name: String) =
            java.text.Normalizer.normalize(name, java.text.Normalizer.Form.NFC).lowercase(java.util.Locale.ROOT)
        // Use the provider's literal spelling. Two canonically equivalent
        // files cannot be distinguished safely, even on a case-sensitive DAP.
        private val lyrics = sidecars.filter { it.endsWith(".lrc", true) && validName(it) }
            .groupBy(::spelling)
        fun lyricName(name: String) = lyrics[spelling(name)]?.singleOrNull()
        fun containsDocument(name: String) = spelling(name) in lyrics
        fun hasDocument(name: String) = lyricName(name) != null
        fun hasLyrics(entry: Entry) = entry.playable &&
            hasDocument(entry.name.substringBeforeLast('.') + ".lrc")
        fun checkLyrics(file: File) {
            require(file.matches(rows.singleOrNull { it.name == file.entry.name })) { "STALE_LIBRARY" }
            if (!hasLyrics(file.entry)) error("LYRICS_UNAVAILABLE")
        }
        val rows: List<Entry>
        val identity: String
        fun pageSize(folder: List<String>, previews: Boolean) =
            if (previews && (folder.isNotEmpty() || rows.any { it.hasPreviewFormat })) PREVIEW_PAGE_SIZE else PAGE_SIZE
        init {
            require(entries.size <= LIMIT) { "SOURCE_LIBRARY_LIMIT" }
            rows = entries.filter { include(it.name, it.directory) }.sortedWith(
                compareByDescending<Entry> { it.directory }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.name }.thenBy { it.name })
            require(rows.distinctBy { it.name }.size == rows.size) { "SOURCE_ID_AMBIGUOUS" }
            val digest = MessageDigest.getInstance("SHA-256")
            for (entry in rows) {
                // Names containing control characters never enter the catalog.
                digest.update("${entry.name}\u0000${entry.directory}\u0000${entry.bytes}\u0000${entry.modified}\u0000".toByteArray())
            }
            identity = digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
        }
    }
    data class File(val parent: List<String>, val entry: Entry, val revision: String) {
        val path get() = parent + entry.name
        fun matches(latest: Entry?) = entry.playable && entry == latest
        fun matchesForMetadata(latest: Entry?) = entry.canCheckDuration && entry == latest
    }
    private var epoch = ""
    private val folders = LinkedHashMap<String, List<String>>()
    private val files = LinkedHashMap<String, File>()
    private fun id(prefix: String) = prefix + UUID.randomUUID()
    fun clear() { folders.clear(); files.clear(); epoch = "" }
    fun directory(sourceEpoch: String, parent: String, page: Int, revision: String?): List<String> {
        if (sourceEpoch != epoch) { clear(); epoch = sourceEpoch }
        require(page in 0 until (LIMIT / PREVIEW_PAGE_SIZE)) { "INVALID_ARGUMENT" }
        if (parent == ROOT && page == 0) return emptyList()
        require(revision == epoch) { "STALE_LIBRARY" }
        if (parent == ROOT) return emptyList()
        return folders[parent] ?: error("EXPIRED_ITEM")
    }
    fun file(sourceEpoch: String, item: String, revision: String): File {
        require(sourceEpoch == epoch && revision == epoch) { "STALE_LIBRARY" }
        return files[item]?.takeIf { it.revision == revision } ?: error("EXPIRED_ITEM")
    }
    fun render(sourceEpoch: String, folder: List<String>, parent: String, page: Int, listing: Listing,
               previews: Boolean = false): JSONObject {
        require(sourceEpoch == epoch && directory(sourceEpoch, parent, page, epoch) == folder) { "STALE_LIBRARY" }
        val rows = listing.rows
        val size = listing.pageSize(folder, previews)
        require(page in 0 until (LIMIT / size)) { "INVALID_ARGUMENT" }
        val start = page * size
        require(page == 0 || start < rows.size) { "STALE_LIBRARY" }
        // Retire changed or removed files, including those outside this page.
        val current = rows.associateBy { it.name }
        files.entries.removeAll { (_, file) -> file.parent == folder && !file.matches(current[file.entry.name]) }
        val items = JSONArray()
        for (entry in rows.drop(start).take(size)) {
            val child = folder + entry.name
            val browse = entry.directory && child.size <= MAX_DEPTH
            val token = when {
                browse -> id(DIRECTORY).also {
                    if (folders.size >= LIMIT) folders.remove(folders.keys.first())
                    folders[it] = child
                }
                entry.playable -> id(FILE).also {
                    if (files.size >= LIMIT) files.remove(files.keys.first())
                    files[it] = File(folder, entry, epoch)
                }
                else -> id("music:unavailable:")
            }
            val hint = when {
                browse -> "Folder"
                entry.directory -> "Folder too deep"
                entry.playable -> "Mango Player"
                !supported(entry.name) -> "Format not verified in Mango"
                else -> "File not ready"
            }
            val row = JSONObject().put("id", token).put("title", entry.name).put("subtitle", hint)
                .put("browsable", browse).put("playable", entry.playable)
            if (listing.hasLyrics(entry)) row.put("musicLyricsFile", true)
            items.put(row)
        }
        return JSONObject().put("musicFolder", true).put("continuous", true).put("parent", parent).put("page", page)
            .put("collectionId", listing.identity)
            .put("title", folder.lastOrNull() ?: "Music").put("total", rows.size).put("revision", epoch)
            .put("nextPage", if (start + size < rows.size) page + 1 else JSONObject.NULL).put("items", items)
    }
}
