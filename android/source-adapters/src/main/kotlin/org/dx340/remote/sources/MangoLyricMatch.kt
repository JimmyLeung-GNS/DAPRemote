package org.dx340.remote.sources

/** A concert folder can be named differently from the album in its audio tags.
 * Only a complete, bounded search for one current recording may bridge that gap.
 * No folder ranking, closest duration or manual version choice is used as evidence. */
internal object MangoLyricMatch {
    data class Tags(val title: String?, val artist: String?, val album: String?, val durationMs: Long?)

    private const val MAX_ENTRIES = 4096
    private val header = Regex("""\[(ti|title|ar|artist|al|album)\s*:\s*([^]]*)]""", RegexOption.IGNORE_CASE)

    /** Folder names can be correct even when a sibling is from a different show.
     * Missing optional tags in older files are not a contradiction. */
    fun consistent(song: MusicLyrics.Song, tags: Tags): Boolean {
        fun agrees(value: String?, expected: String) =
            value.isNullOrBlank() || expected.isBlank() || MusicLyrics.sameTag(value, expected)
        return agrees(tags.title, song.title) && agrees(tags.artist, song.artist) &&
            agrees(tags.album, song.album) &&
            (tags.durationMs == null || tags.durationMs in (song.duration - 1)..(song.duration + 1))
    }

    /** Never return a conflicting LRC automatically, even for a matching audio file. */
    fun consistentHeaders(song: MusicLyrics.Song, text: String): Boolean = text.lineSequence().all { line ->
        val match = header.matchEntire(line.trim()) ?: return@all true
        val expected = when (match.groupValues[1].lowercase()) {
            "ti", "title" -> song.title
            "ar", "artist" -> song.artist
            else -> song.album
        }
        val value = match.groupValues[2]
        expected.isBlank() || value.isBlank() || MusicLyrics.sameTag(value, expected)
    }

    // Some transfers omit characters forbidden in Windows filenames. This
    // alternate stem is only a candidate filter. Never use it as a path, a
    // recording identifier or as evidence in place of the original tags.
    fun filenameTitle(title: String): String? {
        if (title.length !in 1..255 || title.startsWith('/') || title.endsWith('/') ||
            title.contains("..") || title.contains('\\') || title.contains("//") ||
            title.contains("/.") || title.contains(":/")) return null
        return title.filterNot { it in ":<>/?*|\"" }.trim().takeIf(MusicCatalog::validName)
    }

    /** Only compare existing names. Some desktop transfers omit forbidden
     * characters, others substitute typographic quotes or question marks.
     * None of these spellings changes the key or proves the recording. */
    class Names(title: String) {
        val lookupTitle = filenameTitle(title) ?: title
        private val spellings = buildSet {
            add(title)
            add(lookupTitle)
            if (title.any { it in ":<>/?*|\"" }) {
                val replaced = title.map { if (it in ":<>/?*|\"") '_' else it }.joinToString("")
                if (MusicCatalog.validName(replaced)) add(replaced)
            }
            if ('\u2019' in title) filenameTitle(title.replace('\u2019', '\''))?.let { add(it) }
            if ('"' in title || '?' in title) {
                val quoted = title.replace('"', '”').replace('?', '？')
                filenameTitle(quoted)?.let { add(it) }
            }
        }
        val hasVariants get() = spellings.size > 1
        fun accepts(name: String) = spellings.any { MusicLyrics.matchesTitle(name, it) }
    }

    /** For a changed filename, always require the original title and artist.
     * Only the explicit recording picker can request a different take. */
    private fun verified(song: MusicLyrics.Song, tags: Tags, explicit: Boolean = false): Boolean =
        MusicLyrics.sameTag(tags.title, song.title) && MusicLyrics.sameTag(tags.artist, song.artist) &&
            (explicit || (MusicLyrics.sameTag(tags.album, song.album) &&
                tags.durationMs != null && tags.durationMs in 1..86_400_000L &&
                tags.durationMs in (song.duration - 1)..(song.duration + 1)))

    fun acceptsRecording(song: MusicLyrics.Song, name: String, tags: Tags, explicit: Boolean): Boolean {
        if (MusicLyrics.matchesTitle(name, song.title)) return explicit || consistent(song, tags)
        return Names(song.title).accepts(name) && verified(song, tags, explicit)
    }

    private fun appleDuration(song: MusicLyrics.Song, duration: Long?): Boolean =
        duration != null && song.duration >= 1000 && song.duration % 1000L == 0L &&
            duration / 1000 == song.duration / 1000

    fun acceptsAppleRecording(song: MusicLyrics.Song, tags: Tags): Boolean {
        val length = tags.durationMs
        if (length == null || length !in 1..86_400_000L) return false
        if (consistent(song, tags)) return true
        return appleDuration(song, length) && verified(song.copy(duration = length), tags)
    }

    // Two tours can have the very same track title and duration. Exclude a
    // different album only if all of its identifying tags are present. A
    // blank/missing field, unsupported file, or conflicting artist is not
    // evidence that a competing recording can be ignored.
    private fun otherAlbum(song: MusicLyrics.Song, tags: Tags) =
        MusicLyrics.sameTag(tags.artist, song.artist) && MusicLyrics.sameTag(tags.title, song.title) &&
            !tags.album.isNullOrBlank() && MusicCatalog.validName(tags.album) &&
            !MusicLyrics.sameTag(tags.album, song.album) && tags.durationMs != null &&
            tags.durationMs in 1..86_400_000L

    /** A folder can have the label of edition A while its recording is
     * explicitly tagged edition B. Only an unbound, current request may
     * continue looking for A. Never substitute for a user or album choice. */
    fun resolve(binding: MusicLyrics.Binding, apple: Boolean, explicitChoice: Boolean, expired: () -> Boolean,
                listing: (List<String>) -> MusicCatalog.Listing,
                metadata: (MusicCatalog.File) -> Tags?): MusicLyrics.Document? {
        val song = binding.song
        val unbound = !explicitChoice && binding.file == null && binding.albumAnchor == null
        if (expired() || unbound && MusicLyrics.lookupKey(source(apple), song) != binding.key) return null
        val direct = MusicLyrics.document(binding, apple, listing)
        val file = direct?.recording
        if (file != null) {
            if (explicitChoice && MusicLyrics.matchesTitle(file.entry.name, song.title)) return direct
            val tags = metadata(file) ?: return null
            val matches = if (apple) acceptsAppleRecording(song, tags)
                else acceptsRecording(song, file.entry.name, tags, explicitChoice)
            if (matches) return direct
            if (!unbound || !otherAlbum(song, tags)) return null
        } else if (direct != null || !unbound) return direct
        return tagged(binding, apple, expired, listing, metadata, recheckAlbum = true, otherEdition = file)
    }

    fun find(binding: MusicLyrics.Binding, expired: () -> Boolean,
             listing: (List<String>) -> MusicCatalog.Listing,
             metadata: (MusicCatalog.File) -> Tags?) =
        tagged(binding, false, expired, listing, metadata)

    /** Only an Apple session's own key can ask for the corresponding local
     * recording. A track number, artist or title alone can never pick a take. */
    fun findApple(binding: MusicLyrics.Binding, expired: () -> Boolean,
                  listing: (List<String>) -> MusicCatalog.Listing,
                  metadata: (MusicCatalog.File) -> Tags?) =
        tagged(binding, true, expired, listing, metadata)

    private fun source(apple: Boolean) = if (apple) "com.apple.android.music" else "com.ibasso.music"
    private val release = Regex("""^(.+) - [0-9]{4} - (.+)$""")

    // Some transfers flatten Music/Artist/Artist - YYYY - Album into
    // Music/Artist - YYYY - Album, or remove a final period on Windows.
    // Use these spellings to locate candidates only. Every accepted file
    // must bear the full original artist, title and album in its tags.
    private fun roots(song: MusicLyrics.Song, expired: () -> Boolean,
                      listing: (List<String>) -> MusicCatalog.Listing): List<List<String>> {
        val artist = song.artist
        val dirs = listing(emptyList()).rows.filter { it.directory }
        val exact = dirs.filter { MusicLyrics.sameTag(it.name, artist) }
        if (exact.size > 1) return emptyList()
        val shorter = artist.substringBefore(", ").trimEnd('.')
        val alt = if (exact.isEmpty() && shorter != artist && MusicCatalog.validName(shorter))
            dirs.filter { MusicLyrics.sameTag(it.name, shorter) } else emptyList()
        if (alt.size > 1) return emptyList()
        val releases = dirs.filter {
            val name = release.matchEntire(it.name)?.groupValues?.get(1)
            MusicLyrics.sameTag(name, artist)
        }
        val ordinary = (exact + alt + releases).distinct()
        if (ordinary.isNotEmpty()) return ordinary.map { listOf(it.name) }

        // A concert can credit a different artist in its track tags. Only
        // consider one literal "Group - YYYY - Concert" in Music/Group if
        // the complete album tag is "Group Concert". Do not scan siblings,
        // infer an artist alias or use this for the manual version picker.
        val credit = dirs.singleOrNull {
            song.album.startsWith(it.name + " ", ignoreCase = true)
        }?.name ?: return emptyList()
        if (expired()) return emptyList()
        val folder = listing(listOf(credit)).rows.singleOrNull { entry ->
            if (!entry.directory) return@singleOrNull false
            val parts = release.matchEntire(entry.name)?.groupValues ?: return@singleOrNull false
            MusicLyrics.sameTag(credit, parts[1]) && MusicLyrics.sameTag(parts[1] + " " + parts[2], song.album)
        } ?: return emptyList()
        return listOf(listOf(credit, folder.name))
    }

    private fun tagged(binding: MusicLyrics.Binding, apple: Boolean, expired: () -> Boolean,
                       listing: (List<String>) -> MusicCatalog.Listing,
                       metadata: (MusicCatalog.File) -> Tags?, recheckAlbum: Boolean = false,
                       otherEdition: MusicCatalog.File? = null): MusicLyrics.Document? {
        val song = binding.song
        if (binding.file != null || binding.albumAnchor != null || !MusicCatalog.validName(song.album) ||
            MusicLyrics.lookupKey(source(apple), song) != binding.key || expired()) return null
        val names = Names(song.title)
        val pending = ArrayDeque<List<String>>()
        pending.addAll(roots(song, expired, listing))
        if (pending.isEmpty() || pending.size > MusicLyricVersions.MAX_ALBUMS) return null
        var directories = pending.size - 1
        var examined = 0
        var candidates = 0
        var match: MusicCatalog.File? = null
        var exact: List<String>? = null
        var otherConfirmed = false
        while (pending.isNotEmpty()) {
            if (expired()) return null
            val path = pending.removeFirst()
            val page = listing(path)
            if (path == exact) {
                val possible = page.rows.filter { !it.directory && names.accepts(it.name) }
                if (otherEdition == null) {
                    // An exact folder with no such song may be a different
                    // edition. Never bypass a missing or ambiguous sidecar.
                    if (page.containsDocument(song.title + ".lrc")) return null
                    // Apple standalone lookup uses the literal title exclusively.
                    // A typographic variant is eligible only as a real recording
                    // with its own sibling and full tag proof in the loop below.
                    if (possible.isNotEmpty()) {
                        val entry = possible.singleOrNull() ?: return null
                        if (!apple || MusicLyrics.matchesTitle(entry.name, song.title) ||
                            !page.hasLyrics(entry)) return null
                    }
                } else if (path != otherEdition.parent || !otherEdition.matches(possible.singleOrNull()) ||
                    !page.hasLyrics(otherEdition.entry)) return null
            }
            for (entry in page.rows) {
                if (++examined > MAX_ENTRIES) return null
                if (entry.directory) {
                    // Preserve the ordinary album lookup's rejection of duplicate
                    // folders, conflicting files and a missing exact sidecar.
                    if (path.size == 1 && MusicLyrics.matchesAlbum(entry.name, song)) {
                        if (!recheckAlbum || exact != null) return null
                        exact = path + entry.name
                    }
                    if (++directories > MusicLyricVersions.MAX_ALBUMS || path.size >= MusicCatalog.MAX_DEPTH) return null
                    pending.add(path + entry.name)
                    continue
                }
                if (!names.accepts(entry.name)) continue
                // Even a recording without lyrics can make the result ambiguous.
                if (!entry.canCheckDuration || ++candidates > MusicLyricVersions.MAX_MATCHES || expired()) return null
                val file = MusicCatalog.File(path, entry, song.epoch)
                val tags = metadata(file) ?: return null
                val duration = tags.durationMs?.takeIf { it in 1..86_400_000L } ?: return null
                if (file == otherEdition) {
                    if (!otherAlbum(song, tags)) return null
                    otherConfirmed = true
                    continue
                }
                // Mango and the platform extractor can round the last sample differently.
                val roundedApple = apple && appleDuration(song, duration)
                if (!roundedApple && duration !in (song.duration - 1)..(song.duration + 1)) continue
                if (entry.playable && otherAlbum(song, tags)) continue
                if (match != null || !entry.playable || !page.hasLyrics(entry) ||
                    !verified(if (roundedApple) song.copy(duration = duration) else song, tags)) return null
                match = file
            }
        }
        val file = match ?: return null
        if (expired() || otherEdition != null && (!otherConfirmed || exact != otherEdition.parent)) return null
        return MusicLyrics.Document(file.parent, MusicLyrics.sidecar(file) ?: return null, file,
            checkFolder = file.parent == exact && names.hasVariants)
    }
}
