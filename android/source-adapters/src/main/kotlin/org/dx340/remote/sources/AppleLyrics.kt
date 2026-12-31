package org.dx340.remote.sources

import java.security.MessageDigest

/** Semantic checks for an explicit, temporary view of Apple Music's lyric panel.
 * No text search, scrolling, account access or private files. */
object AppleLyrics {
    private const val PREFIX = "com.apple.android.music:id/"
    data class Track(val key: String, val title: String, val artist: String)
    data class Panel(val mini: String?, val lyrics: String?, val selected: Boolean,
                     val container: String?, val lines: List<String>, val credit: String?,
                     val expanded: Boolean = false, val timedLines: Map<String, TimedLine> = emptyMap())
    data class TimedLine(val parts: List<String>, val translation: String?)
    // Optional zero-based indices into the existing flat text. A translation
    // is paired only when the player placed it INSIDE that same verified row.
    // No timing or second copy of the lyric text goes into ordinary state.
    data class Display(val text: String, val credit: String?, val excerpt: Boolean,
                       val translationRows: List<Int>? = emptyList())

    private const val LABEL = "android.widget.TextView"
    private const val WORD_ROW = PREFIX + "karaoke_lyrics_line_container"
    private const val LINE_ROW = PREFIX + "song_lyrics_line_container"
    private const val LINE = PREFIX + "song_lyrics_line"
    private const val WORD = PREFIX + "song_lyrics_word"
    private const val TRANSLATION = PREFIX + "lyrics_translation_line"
    private val groups = setOf(PREFIX + "karaoke_line_flexbox",
        PREFIX + "lyrics_pronunciation_vertical_container", PREFIX + "lyrics_no_break_container")
    private val groupTypes = setOf("android.view.ViewGroup", "android.widget.LinearLayout",
        "androidx.constraintlayout.widget.ConstraintLayout")
    private val labels = setOf(LINE, PREFIX + "writers_credits_line", WORD, TRANSLATION)
    private val masked = labels + groups + setOf(WORD_ROW, LINE_ROW,
        PREFIX + "pronunciation_word", PREFIX + "lyrics_pronunciation_line")

    /** One traversal, parents first. Mask the entire panel (including phonetics,
     * wrapper descriptions and unknown future children) from normal UI trees.
     * Only an explicit read may evaluate a lyric label's text. */
    class TextCapture(private val requested: Boolean) {
        private val panel = mutableSetOf<String>()
        private val values = mutableMapOf<String, String>()
        private var remaining = 18000 + 512
        val text: Map<String, String> get() = values

        fun visit(path: String, parent: String?, id: String, value: () -> CharSequence?): Boolean {
            if (id != PREFIX + "lyrics_main_content" && parent !in panel) {
                // An isolated label is still sensitive, but does not start a panel.
                return id in masked
            }
            panel.add(path)
            if (requested && id in labels && remaining > 0) {
                val label = value()
                if (label != null && label.length in 1..minOf(16000, remaining)) {
                    values[path] = label.toString()
                    remaining -= label.length
                }
            }
            return true
        }
    }

    fun track(epoch: String, title: String, artist: String, album: String, duration: Long, item: Long): Track? {
        if (title.isBlank() || artist.isBlank() || epoch.isBlank() || title.length > 511 || artist.length > 511) return null
        // The key changes on a source/queue change, but never for a position tick.
        val digest = MessageDigest.getInstance("SHA-256")
        for (field in listOf(epoch, title, artist, album, duration.toString(), item.toString())) {
            digest.update(field.length.toString().toByteArray())
            digest.update(':'.code.toByte())
            digest.update(field.toByteArray())
        }
        return Track(digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) }, title, artist)
    }

    fun inspect(nodes: List<UiNode>, track: Track): Panel? {
        if (nodes.size > 400 || nodes.map { it.path }.distinct().size != nodes.size ||
            nodes.any { it.id == PREFIX + "message" || it.id == "android:id/message" }) return null
        val coordinator = nodes.singleOrNull { it.id == PREFIX + "player_coordinator" &&
            it.className == "android.view.ViewGroup" } ?: return null
        fun child(parent: UiNode, name: String) = nodes.singleOrNull {
            it.parent == parent.path && it.id == PREFIX + name && it.enabled
        }
        fun matches(parent: UiNode, title: String, artist: String) =
            child(parent, title)?.let { it.className == "android.widget.TextView" && it.text == track.title } == true &&
            child(parent, artist)?.let { it.className == "android.widget.TextView" && it.text == track.artist } == true
        val mini = child(coordinator, "mini_player_content")
        val controls = child(coordinator, "player_controls")
        if (mini != null) {
            if (controls != null || !mini.clickable || mini.className != "android.view.ViewGroup" ||
                !matches(mini, "mini_player_title", "mini_player_artist")) return null
            return Panel(mini.path, null, false, null, emptyList(), null)
        }
        val current = child(coordinator, "current_player_item")
        if (current != null) {
            if (!matches(current, "mini_player_title", "mini_player_subtitle")) return null
        } else if (!matches(coordinator, "title", "subtitle")) return null
        val action = if (controls == null) {
            // On 7.1 the transport controls fade while the lyrics stay visible.
            // A confirmed open panel has no button to press in this state.
            if (current == null || !visibleLyricsOnly(nodes, coordinator, current)) return null
            null
        } else {
            if (controls.className != "android.view.ViewGroup") return null
            nodes.singleOrNull {
                it.parent == controls.path && it.id == PREFIX + "player_lyrics" &&
                    it.className == "android.widget.ImageView" && it.description == "View Full Lyrics"
            } ?: return null
        }
        val selected = action?.selected ?: true
        val list = child(coordinator, "lyrics_main_content")?.takeIf {
            it.className == "androidx.recyclerview.widget.RecyclerView" && current != null && selected
        }
        val timedLines = mutableMapOf<String, TimedLine>()
        val lines = if (list == null) emptyList() else {
            val children = nodes.groupBy { it.parent }
            children[list.path].orEmpty().mapNotNull { row ->
                when {
                    !row.enabled -> null
                    row.id == LINE && row.className == LABEL -> row.path
                    row.id == LINE_ROW && row.className in groupTypes -> {
                        timedLines[row.path] = wholeLine(children[row.path].orEmpty()) ?: return@mapNotNull null
                        row.path
                    }
                    row.id == WORD_ROW && row.className in groupTypes -> {
                        timedLines[row.path] = wordLine(row, children) ?: return@mapNotNull null
                        row.path
                    }
                    else -> null
                }
            }
        }
        val credit = list?.let { child(it, "writers_credits_line") }?.takeIf {
            it.className == "android.widget.TextView"
        }?.path
        if (controls == null && lines.isEmpty()) return null
        return Panel(null, action?.takeIf { it.enabled && it.clickable }?.path, selected,
            list?.path, lines, credit, expanded = true, timedLines = timedLines)
    }

    // Accept only the observed full-screen header and lyric list. The live
    // title and artist already matched. An incomplete or competing control
    // tree must never be mistaken for a panel with hidden controls.
    private fun visibleLyricsOnly(nodes: List<UiNode>, coordinator: UiNode, current: UiNode): Boolean {
        if (coordinator.parent != "0" || !coordinator.enabled || coordinator.clickable ||
            current.className != "android.widget.LinearLayout" || !current.clickable ||
            nodes.any { it.id in incompatible || it.id.startsWith("android:id/") ||
                it.className == "android.widget.EditText" }) return false
        val panel = nodes.filter { it.parent == coordinator.path }
        if (panel.size != 2 || nodes.count { it.id == PREFIX + "player_coordinator" } != 1 ||
            nodes.count { it.id == PREFIX + "current_player_item" } != 1 ||
            nodes.count { it.id == PREFIX + "lyrics_main_content" } != 1) return false
        val cover = nodes.singleOrNull { it.id == PREFIX + "lyrics_thumbnail_container" } ?: return false
        if (cover.parent != current.path || !cover.enabled ||
            cover.className != "androidx.cardview.widget.CardView" || cover.description != "Album Artwork") return false
        val dialog = nodes.singleOrNull { it.id == PREFIX + "dialogs_host" } ?: return false
        if (dialog.parent != coordinator.parent || dialog.className != "androidx.compose.ui.platform.ComposeView" ||
            !dialog.enabled) return false
        val empty = nodes.singleOrNull { it.path.startsWith(dialog.path + ".") } ?: return false
        return empty.parent == dialog.path && empty.id.isEmpty() && empty.className == "android.view.View" &&
            !empty.clickable && empty.text.isEmpty() && empty.description.isEmpty()
    }

    private val incompatible = setOf("player_controls", "player_lyrics", "player_queue", "mini_player_content",
        "queue_main_content", "queue_thumbnail_container", "play_pause").mapTo(mutableSetOf()) { PREFIX + it }

    // On a line-timed track each RecyclerView row wraps one whole line. A
    // translation must belong to that very row, never to the next one.
    private fun wholeLine(children: List<UiNode>): TimedLine? {
        val line = children.singleOrNull { it.id == LINE } ?: return null
        val translations = children.filter { it.id == TRANSLATION }
        if (!line.enabled || line.className != LABEL || translations.size > 1 ||
            translations.any { !it.enabled || it.className != LABEL }) return null
        return TimedLine(listOf(line.path), translations.singleOrNull()?.path)
    }

    // Accessibility can omit layout-only parents. Walk the named groups in
    // child order, not the service's breadth-first order: a single word can
    // follow a nested group of syllables. Do not mix in pronunciation labels.
    private fun wordLine(row: UiNode, children: Map<String?, List<UiNode>>): TimedLine? {
        val words = mutableListOf<String>()
        var translation: String? = null
        fun collect(parent: UiNode, depth: Int): Boolean {
            if (depth > 3) return false
            for (node in children[parent.path].orEmpty()) {
                when (node.id) {
                    WORD, TRANSLATION -> {
                        if (!node.enabled || node.className != LABEL) return false
                        if (node.id == WORD) words.add(node.path)
                        else if (translation == null) translation = node.path else return false
                    }
                    in groups -> if (!node.enabled || node.className !in groupTypes ||
                        !collect(node, depth + 1)) return false
                }
            }
            return true
        }
        if (!collect(row, 0) || words.isEmpty()) return null
        return TimedLine(words, translation)
    }

    fun display(panel: Panel, text: Map<String, String>): Display? {
        if (panel.container == null || !panel.selected || panel.lines.size !in 1..100) return null
        val lines = mutableListOf<String>()
        val translations = mutableListOf<Int>()
        var separate = true
        for (path in panel.lines) {
            val row = panel.timedLines[path]
            // A visible spacer between verses is allowed. A missing part of
            // a word or an uncollected label still invalidates this frame.
            val line = if (row == null) text[path]?.trim() ?: return null
                else row.parts.map { text[it] ?: return null }.joinToString("").trim()
            val translation = text[row?.translation]?.trim()
            if (line.isEmpty()) {
                if (!translation.isNullOrEmpty()) return null
                continue
            }
            if (line.any { it == '\n' || it == '\r' }) separate = false
            lines += line
            if (!translation.isNullOrEmpty() && translation != line) {
                if (translation.any { it == '\n' || it == '\r' }) separate = false
                translations += lines.size
                lines += translation
            }
        }
        if (lines.isEmpty()) return null
        val value = lines.joinToString("\n")
        if (value.toByteArray().size > 18000 || value.any { it.code < 32 && it !in "\t\n\r" }) return null
        val credit = text[panel.credit]?.trim()?.takeIf { it.isNotEmpty() && it.length <= 512 }
        // A timed panel can expose just a few visible lines. Never label it as
        // the complete song, synthesize a timeline or join different frames.
        return Display(value, credit, panel.timedLines.isNotEmpty() || lines.size != 1 || credit == null || !value.contains('\n'),
            translations.takeIf { separate || it.isEmpty() })
    }
}
