package org.dx340.remote.sources

import org.junit.Assert.*
import org.junit.Test

class MangoLyricMatchTest {
    private val song = MusicLyrics.Song("session", "Écho", "Group", "Night", 130_000, 8, 1)
    private val tags = MangoLyricMatch.Tags("E\u0301cho", "GROUP", " Night ", song.duration)
    private val name = "01. Écho.flac"
    private val sidecar = "01. Écho.lrc"
    private val folder = listOf("Group", "Tour - Night 1")
    private val file = MusicCatalog.Entry(name, false, 100, 10)
    private val recording = MusicCatalog.File(folder, file, song.epoch)
    private fun dir(value: String) = MusicCatalog.Entry(value, true, 0, 10)
    private fun binding(track: MusicLyrics.Song = song, source: String = "com.ibasso.music") =
        MusicLyrics.Binding(null, track, MusicLyrics.lookupKey(source, track).orEmpty())
    private val album = MusicCatalog.Listing(listOf(file), setOf(sidecar))
    private val tree = mapOf(
        emptyList<String>() to MusicCatalog.Listing(listOf(dir("Other"), dir("Group"))),
        listOf("Group") to MusicCatalog.Listing(listOf(dir(folder.last()))),
        folder to album
    )
    private fun find(library: Map<List<String>, MusicCatalog.Listing> = tree,
                     forSong: MusicLyrics.Binding = binding(), expired: () -> Boolean = { false },
                     read: (MusicCatalog.File) -> MangoLyricMatch.Tags? = { tags }) =
        MangoLyricMatch.find(forSong, expired, { library.getValue(it) }, read)

    @Test fun appleNeedsItsOwnKeyAndOneCompleteRecordingInSharedMusic() {
        val key = binding(source = "com.apple.android.music")
        fun match(choose: MusicLyrics.Binding = key, actual: MangoLyricMatch.Tags = tags,
                  library: Map<List<String>, MusicCatalog.Listing> = tree) =
            MangoLyricMatch.findApple(choose, { false }, { library.getValue(it) }) { actual }
        assertEquals(recording, match()?.recording)
        assertNull(match(binding()))
        assertNull(match(key.copy(albumAnchor = recording)))
        assertNull(match(key.copy(file = recording)))
        assertNull(match(actual = tags.copy(artist = null)))
        assertNull(match(actual = tags.copy(album = "Studio")))
        assertNull(match(actual = tags.copy(title = "Another track")))
        assertNull(match(actual = tags.copy(durationMs = 131000)))
        assertEquals(recording, match(actual = tags.copy(durationMs = 130972))?.recording)
        assertNull(match(binding(song.copy(duration = 130570), "com.apple.android.music"), tags.copy(durationMs = 130972)))
        val other = tree + (listOf("Group") to MusicCatalog.Listing(listOf(dir(folder.last()), dir("Other")))) +
            (listOf("Group", "Other") to MusicCatalog.Listing(listOf(file)))
        assertNull(match(library = other))
        assertTrue(MangoLyricMatch.acceptsAppleRecording(song, tags.copy(durationMs = 130972)))
        assertFalse(MangoLyricMatch.acceptsAppleRecording(song, tags.copy(durationMs = 130972, artist = null)))
        assertFalse(MangoLyricMatch.acceptsAppleRecording(song, tags.copy(durationMs = null)))
        assertFalse(MangoLyricMatch.acceptsAppleRecording(song, tags.copy(album = "Studio")))
    }

    @Test fun windowsStrippedArtistPeriodAndFlatReleaseAreCandidatesOnly() {
        val dotted = song.copy(artist = "Group.")
        assertEquals(recording, find(forSong = binding(dotted)) { tags.copy(artist = dotted.artist) }?.recording)
        assertNull(find(forSong = binding(dotted)))
        val release = "Group - 2025 - Concert"
        val flat = mapOf(emptyList<String>() to MusicCatalog.Listing(listOf(dir(release))), listOf(release) to album)
        assertEquals(listOf(release), find(flat)?.parent)
        assertNull(find(flat) { tags.copy(album = null) })
        val both = tree + flat + (emptyList<String>() to MusicCatalog.Listing(listOf(dir(release), dir("Group"))))
        assertNull(find(both))
        val guest = binding(song.copy(artist = "Group, Guest"))
        assertNull(find(forSong = guest))
        assertNotNull(find(forSong = guest) { tags.copy(artist = guest.song.artist) })
    }

    @Test fun replacedPunctuationRequiresOriginalSpellingInTheTag() {
        val title = "Écho? Part: Two"
        val changed = file.copy(name = "01. Écho_ Part_ Two.flac")
        val updated = tree + (folder to MusicCatalog.Listing(listOf(changed), setOf("01. Écho_ Part_ Two.LRC")))
        val key = binding(song.copy(title = title))
        assertNull(find(updated, key) { tags.copy(title = "Écho_ Part_ Two") })
        val document = requireNotNull(find(updated, key) { tags.copy(title = title) })
        assertEquals("01. Écho_ Part_ Two.LRC", document.recheck(key.song, updated.getValue(folder)))
    }

    @Test fun aDatedLiveAlbumCanSupplyTheFolderCreditButNeverTheArtistTag() {
        val live = song.copy(artist = "Ensemble", album = "Group Tour - Night 1")
        val release = "Group - 2025 - Tour - Night 1"
        val path = listOf("Group", release)
        val root = emptyList<String>()
        val band = listOf("Group")
        val shared = mapOf(root to MusicCatalog.Listing(listOf(dir("Group"), dir("Unrelated"))),
            band to MusicCatalog.Listing(listOf(dir(release), dir("Other tour"))), path to album)
        val exact = tags.copy(artist = live.artist, album = live.album)
        for (apple in listOf(false, true)) {
            fun locate(data: Map<List<String>, MusicCatalog.Listing> = shared,
                       values: MangoLyricMatch.Tags? = exact,
                       track: MusicLyrics.Song = live): MusicLyrics.Document? {
                val request = binding(track, if (apple) "com.apple.android.music" else "com.ibasso.music")
                return MangoLyricMatch.resolve(request, apple, false, { false }, { data.getValue(it) }) {
                    assertEquals(path, it.parent)
                    values
                }
            }
            val result = requireNotNull(locate())
            assertEquals(path, result.parent)
            assertEquals(sidecar, result.recheck(live, album))
            for (other in listOf(null, exact.copy(artist = "Group"), exact.copy(title = "Outro"),
                exact.copy(album = "Tour - Night 1"), exact.copy(durationMs = live.duration + 1_500),
                exact.copy(artist = null), exact.copy(durationMs = null))) assertNull(locate(values = other))
            assertNull(locate(shared + (path to MusicCatalog.Listing(listOf(file)))))
            assertNull(locate(shared + (band to MusicCatalog.Listing(listOf(dir(release),
                dir("Group - 2022 - Tour - Night 1"))))))
            assertNull(locate(shared + (root to MusicCatalog.Listing(listOf(dir("Group"), dir("Group Tour"))))))
            assertNull(locate(shared + (root to MusicCatalog.Listing(listOf(dir("Group"), dir("Ensemble")))) +
                (listOf("Ensemble") to MusicCatalog.Listing(emptyList()))))
            assertNull(locate(shared + (root to MusicCatalog.Listing(
                listOf(dir("Ensemble"), dir("ensemble"), dir("Group"))))))
            assertNull(locate(track = live.copy(album = "Group Unrelated")))
            assertNull(locate(track = live.copy(album = "Groupie Tour - Night 1")))
        }
    }

    @Test fun oneCompleteMatchAmongFifteenConcertsUsesOnlyItsOwnSidecar() {
        val albums = (1..15).map { "Tour - Night $it" }
        val library = tree.toMutableMap()
        library[listOf("Group")] = MusicCatalog.Listing(albums.map(::dir))
        val alternate = MusicCatalog.Listing(listOf(file.copy(name = "Écho.wav"), file.copy(name = "Other.flac")),
            setOf("Écho.lrc", "Other.lrc"))
        for (name in albums.drop(1)) library[listOf("Group", name)] = alternate
        val probed = mutableListOf<MusicCatalog.File>()
        val result = find(library) {
            probed += it
            if (it == recording) tags.copy(durationMs = song.duration - 1)
            else MangoLyricMatch.Tags(null, null, null, song.duration + 4372)
        }
        assertEquals(15, probed.size)
        assertEquals(MusicLyrics.Document(folder, sidecar, recording), result)
        result!!.recheck(song, album)
        for (changed in listOf(MusicCatalog.Listing(listOf(file)),
            MusicCatalog.Listing(listOf(file.copy(modified = 11)), setOf(sidecar)))) {
            assertTrue(runCatching { result.recheck(song, changed) }.isFailure)
        }
    }

    @Test fun sameLengthConcertsNeedOneFullyTaggedEditionEvenWhenTheFolderIsMisleading() {
        val first = listOf(song.artist, song.album)
        val firstFile = recording.copy(parent = first)
        val other = tags.copy(album = "Group - 2026 - Night")
        val concerts = tree + (listOf(song.artist) to MusicCatalog.Listing(listOf(dir(song.album),
            dir(folder.last())))) + (first to album)
        for (apple in listOf(false, true)) {
            val request = binding(source = if (apple) "com.apple.android.music" else "com.ibasso.music")
            fun resolve(original: MangoLyricMatch.Tags? = other, alternative: MangoLyricMatch.Tags? = tags,
                        library: Map<List<String>, MusicCatalog.Listing> = concerts,
                        selected: MusicLyrics.Binding = request) =
                MangoLyricMatch.resolve(selected, apple, false, { false }, { library.getValue(it) }) {
                    if (it.parent == first) original else alternative
                }
            assertEquals(recording, resolve()?.recording)
            assertEquals(firstFile, resolve(original = tags)?.recording)
            assertNull(resolve(selected = request.copy(file = firstFile)))
            assertNull(resolve(selected = request.copy(albumAnchor = firstFile)))
            assertNull(resolve(selected = request.copy(key = "expired")))
            assertNull(resolve(original = null))
            assertNull(resolve(original = other.copy(artist = null)))
            assertNull(resolve(original = other.copy(title = "Outro")))
            assertNull(resolve(original = other.copy(durationMs = null)))
            assertNull(resolve(alternative = other))
            assertNull(resolve(alternative = tags.copy(album = "")))
            assertNull(resolve(alternative = tags.copy(durationMs = 142000)))
            assertNull(resolve(library = concerts + (first to MusicCatalog.Listing(listOf(file)))))
            assertNull(resolve(library = concerts + (first to MusicCatalog.Listing(
                listOf(file, file.copy(name = "03. Écho.wav")), setOf(sidecar)))))
            assertEquals(recording, resolve(library = concerts + (first to MusicCatalog.Listing(
                listOf(file.copy(name = "Outro.flac")))))?.recording)
            var reads = 0
            assertNull(MangoLyricMatch.resolve(request, apple, false, { false }, { concerts.getValue(it) }) {
                if (it.parent == first && ++reads == 1) other else tags
            })
        }
    }

    @Test fun appleInTheExactAlbumChecksAChangedFilenameAgainstTheOriginalTags() {
        for ((title, stem) in listOf("Song?" to "Song？", "\"Song\"" to "”Song”", "Part: One" to "Part One")) {
            val track = song.copy(title = title)
            val key = binding(track, "com.apple.android.music")
            val entry = file.copy(name = "03. $stem.flac")
            val lyric = "03. $stem.lrc"
            val page = MusicCatalog.Listing(listOf(entry), setOf(lyric))
            val actual = tags.copy(title = title)
            fun match(data: MangoLyricMatch.Tags? = actual, contents: MusicCatalog.Listing = page,
                      request: MusicLyrics.Binding = key) =
                MangoLyricMatch.resolve(request, true, false, { false }, { path ->
                    when (path.size) {
                        0 -> tree.getValue(path)
                        1 -> MusicCatalog.Listing(listOf(dir(track.album)))
                        else -> contents
                    }
                }) { data }
            val result = requireNotNull(match())
            assertEquals(entry, result.recording?.entry)
            assertEquals(lyric, result.recheck(track, page))
            for (bad in listOf(null, actual.copy(title = stem), actual.copy(artist = null),
                actual.copy(album = null), actual.copy(album = "Other"), actual.copy(durationMs = 132000))) {
                assertNull(match(bad))
            }
            assertNull(match(request = binding(track)))
            assertNull(match(request = key.copy(key = "stale")))
            for (changed in listOf(MusicCatalog.Listing(listOf(entry)),
                MusicCatalog.Listing(listOf(entry), setOf(lyric, "$title.lrc")),
                MusicCatalog.Listing(listOf(entry, entry.copy(name = "1. $title.wav")), setOf(lyric)))) {
                assertNull(match(contents = changed))
                assertTrue(runCatching { result.recheck(track, changed) }.isFailure)
            }
        }
    }

    @Test fun sameLengthNamesakesWithDifferentAlbumsAndPunctuationNeedFullTagProof() {
        val input = song.copy(title = "Écho?")
        val same = tags.copy(title = input.title)
        val otherPath = listOf(song.artist, "Other night")
        val concerts = tree + (listOf(song.artist) to MusicCatalog.Listing(listOf(dir("Other night"),
            dir(folder.last())))) + (otherPath to MusicCatalog.Listing(listOf(file)))
        for (apple in listOf(false, true)) {
            val binding = binding(input, if (apple) "com.apple.android.music" else "com.ibasso.music")
            fun match(other: MangoLyricMatch.Tags?, current: MangoLyricMatch.Tags = same) =
                MangoLyricMatch.resolve(binding, apple, false, { false }, { concerts.getValue(it) }) {
                    if (it.parent == otherPath) other else current
                }
            val other = same.copy(album = "Studio")
            assertEquals(recording, match(other)?.recording)
            assertNull(match(same))
            assertNull(match(null))
            assertNull(match(other.copy(artist = null)))
            assertNull(match(other.copy(album = null)))
            assertNull(match(other, tags))
            assertNull(match(other, same.copy(album = null)))
        }
    }

    @Test fun noGuessFromMissingOrDifferentTagsOrDuration() {
        for (wrong in listOf(null, tags.copy(album = null), tags.copy(artist = "Other"),
            tags.copy(title = "Écho live"), tags.copy(album = "Second Night"), tags.copy(title = ""),
            tags.copy(durationMs = null), tags.copy(durationMs = 0), tags.copy(durationMs = song.duration + 2),
            tags.copy(durationMs = song.duration - 2))) assertNull(find { wrong })
        assertNotNull(find { tags.copy(durationMs = song.duration + 1) })
        assertNull(find(tree + (folder to MusicCatalog.Listing(listOf(file), setOf("Écho.lrc")))))
    }

    @Test fun anotherPossibleRecordingBlocksTheMatchEvenWithoutItsOwnLyrics() {
        val other = file.copy(name = "02. Écho.wav")
        val both = tree + (folder to MusicCatalog.Listing(listOf(file, other), setOf(sidecar)))
        assertNull(find(both))
        assertNull(find(both) { if (it.entry == other) null else tags })
        assertNull(find(both) { if (it.entry == other) tags.copy(album = null) else tags })
        assertNull(find(tree + (folder to MusicCatalog.Listing(listOf(file, other.copy(name = "Écho.mp3")), setOf(sidecar)))))
    }

    @Test fun differentLengthM4aOnAnotherDiscDoesNotHideAnExactConcertFlac() {
        val other = file.copy(name = "01_13_Écho.m4a")
        val artist = listOf(song.artist)
        val disc = artist + "Studio" + "Disc 1"
        val library = tree + mapOf(
            artist to MusicCatalog.Listing(listOf(dir(folder.last()), dir("Studio"))),
            disc.dropLast(1) to MusicCatalog.Listing(listOf(dir("Disc 1"))),
            disc to MusicCatalog.Listing(listOf(other), setOf("01_13_Écho.lrc"))
        )
        for (duration in listOf(194_219L, 65_000L)) {
            val checked = mutableListOf<MusicCatalog.Entry>()
            val found = find(library) {
                checked += it.entry
                if (it == recording) tags else MangoLyricMatch.Tags(null, null, null, duration)
            }
            assertEquals(listOf(file, other), checked)
            assertEquals(MusicLyrics.Document(folder, sidecar, recording), found)
        }
        // The other recording cannot supply lyrics, or be assumed different
        // merely because it is not a supported Mango play target.
        for (duration in listOf(null, -1L, 0L, song.duration - 1, song.duration, song.duration + 1, Long.MAX_VALUE)) {
            assertNull(find(library) { if (it == recording) tags else tags.copy(durationMs = duration) })
        }
        assertNull(find(library) { if (it == recording) tags else null })
        assertNull(find(library + (folder to MusicCatalog.Listing(emptyList()))))
        assertFalse(other.playable)
        assertFalse(library.getValue(disc).hasLyrics(other))
        assertNull(MusicLyrics.sidecar(MusicCatalog.File(disc, other, song.epoch)))
    }

    @Test fun metadataOnlyChecksRequireAnUnchangedProviderListingAndNeverGrantPlayback() {
        val other = file.copy(name = "02. Écho.m4a")
        val candidate = MusicCatalog.File(folder, other, song.epoch)
        assertTrue(candidate.matchesForMetadata(other))
        assertFalse(candidate.matches(other))
        for (changed in listOf(null, other.copy(bytes = 10), other.copy(modified = 11),
            other.copy(name = "03. Écho.m4a"), other.copy(directory = true))) {
            assertFalse(candidate.matchesForMetadata(changed))
        }
        for (invalid in listOf(other.copy(bytes = 0), other.copy(modified = 0), other.copy(directory = true),
            other.copy(name = "Écho.txt"), other.copy(name = "../Écho.m4a"), other.copy(name = ".Écho.mp3"))) {
            assertFalse(candidate.copy(entry = invalid).matchesForMetadata(invalid))
        }
    }

    @Test fun neverOverridesDirectSelectionAlbumAnchorAppleOrStaleBinding() {
        val other = song.copy(epoch = "old")
        for (request in listOf(binding().copy(file = recording), binding().copy(albumAnchor = recording),
            binding(source = "com.apple.android.music"), binding(other).copy(song = song),
            binding(song.copy(album = "")), binding(song.copy(album = "../bad")), binding(song.copy(duration = 0)))) {
            assertNull(find(forSong = request) { error("Unexpected tag read") })
        }
    }

    @Test fun conflictingOrMissingFoldersCannotBeBypassed() {
        for (names in listOf(listOf("Night"), listOf("Group - 2024 - Night"), listOf("Night", "Group - 2024 - Night"))) {
            val library = tree + (listOf("Group") to MusicCatalog.Listing((names + folder.last()).map(::dir)))
            assertNull(find(library) { error("Do not override the exact album") })
        }
        for (root in listOf(listOf("Other"), listOf("Group", "group"))) {
            assertNull(find(tree + (emptyList<String>() to MusicCatalog.Listing(root.map(::dir)))))
        }
    }

    @Test fun scansDiscFoldersAndRejectsAnIncompleteOrCancelledSearch() {
        val nested = tree + (folder to MusicCatalog.Listing(listOf(dir("Disc 1")))) + ((folder + "Disc 1") to album)
        assertEquals(folder + "Disc 1", find(nested)?.parent)
        assertNull(find(expired = { true }) { error("Expired") })
        var cancelled = false
        assertNull(find(expired = { cancelled }) { cancelled = true; tags })
        val albums = (0..MusicLyricVersions.MAX_ALBUMS).map { dir("Concert $it") }
        assertNull(find(tree + (listOf("Group") to MusicCatalog.Listing(albums))))
        val many = (1..MusicLyricVersions.MAX_MATCHES + 1).map { file.copy(name = "$it. Écho.flac") }
        val crowded = tree + (folder to MusicCatalog.Listing(many, setOf("1. Écho.lrc")))
        assertNull(find(crowded) { if (it.entry == many.first()) tags else tags.copy(durationMs = 220_000) })
    }

    @Test fun omittedFilenamePunctuationOnlyFindsCandidatesAndNeverReplacesTags() {
        val medley = song.copy(title = "Set: One</Two ~ Three")
        val entry = file.copy(name = "10. Set OneTwo ~ Three.flac")
        val text = "10. Set OneTwo ~ Three.lrc"
        val listing = tree + (folder to MusicCatalog.Listing(listOf(entry), setOf(text)))
        val request = binding(medley)
        assertTrue(request.key.isNotBlank())
        val actual = tags.copy(title = medley.title)
        assertEquals(text, find(listing, request) { actual }?.name)
        assertNull(find(listing, request) { actual.copy(title = "Set OneTwo ~ Three") })
        assertNull(find(listing, request) { actual.copy(album = "Another night") })
        assertNull(find(listing, request) { actual.copy(durationMs = song.duration - 3) })
        val apple = binding(medley, "com.apple.android.music")
        assertTrue(apple.key.isNotEmpty())
        assertNotEquals(request.key, apple.key)
        assertEquals(text, MangoLyricMatch.findApple(apple, { false }, { listing.getValue(it) }) { actual }?.name)
        assertNull(MangoLyricMatch.findApple(apple, { false }, { listing.getValue(it) }) {
            actual.copy(title = "Set OneTwo ~ Three")
        })
        assertNotEquals(request.key, binding(medley.copy(title = "Set OneTwo ~ Three")).key)
        for (bad in listOf("/root", "../x", "a/../b", "a\\b", "x//y", "a/", "x\u0001y")) {
            assertNull(MusicLyrics.lookupKey("com.ibasso.music", song.copy(title = bad)))
            assertNull(MusicLyrics.lookupKey("com.apple.android.music", song.copy(title = bad)))
        }
    }

    @Test fun appleSlashTitleNeedsAnActualTaggedRecordingAndCannotNameAStandaloneFile() {
        val apple = "com.apple.android.music"
        val track = song.copy(title = "20/20")
        val request = binding(track, apple)
        val entry = file.copy(name = "07. 2020.wav")
        val lyric = "07. 2020.lrc"
        val page = MusicCatalog.Listing(listOf(entry), setOf(lyric))
        val actual = tags.copy(title = track.title)
        fun resolve(read: MangoLyricMatch.Tags? = actual, contents: MusicCatalog.Listing = page,
                    key: MusicLyrics.Binding = request): MusicLyrics.Document? =
            MangoLyricMatch.resolve(key, true, false, { false }, { path ->
                when (path) {
                    emptyList<String>() -> MusicCatalog.Listing(listOf(dir(track.artist)))
                    listOf(track.artist) -> MusicCatalog.Listing(listOf(dir(track.album)))
                    listOf(track.artist, track.album) -> contents
                    else -> error("Title metadata must never become part of the path")
                }
            }) { read }
        assertTrue(request.key.isNotEmpty())
        assertNotEquals(request.key, binding(track.copy(title = "2020"), apple).key)
        val result = requireNotNull(resolve())
        assertEquals(lyric, result.recheck(track, page))
        assertEquals(lyric, resolve(actual.copy(durationMs = 130_994))?.name)
        assertNull(resolve(contents = MusicCatalog.Listing(emptyList(), setOf("2020.lrc", "20/20.lrc", lyric))))
        assertNull(resolve(key = binding(track)))
        assertNull(resolve(key = request.copy(song = track.copy(title = "2/020"))))
        for (bad in listOf(null, actual.copy(title = "2020"), actual.copy(artist = "Guest"),
            actual.copy(album = null), actual.copy(durationMs = 131_000))) assertNull(resolve(bad))
        val ambiguous = MusicCatalog.Listing(listOf(entry, entry.copy(name = "20_20.flac")), setOf(lyric))
        assertNull(resolve(contents = ambiguous))
        assertTrue(runCatching { result.recheck(track, ambiguous) }.isFailure)
        assertNull(MusicLyrics.lookupKey(apple, track.copy(album = "")))
        assertNull(MusicLyrics.lookupKey(apple, track.copy(artist = "A/B")))
        assertNull(MusicLyrics.lookupKey("other", track))
        for (bad in listOf("/start", "end/", "x/./y", "x/.hidden", "C:/a", "file:/music", "a//b", "x\\y"))
            assertNull(MusicLyrics.lookupKey(apple, track.copy(title = bad)))
    }

    @Test fun alternateQuoteAndQuestionMarkNeedOriginalTags() {
        for ((original, stem) in listOf("Part \"One\"" to "Part ”One”", "Intro?" to "Intro？")) {
            val song = song.copy(title = original)
            val entry = file.copy(name = "08. $stem.flac")
            val page = MusicCatalog.Listing(listOf(entry), setOf("08. $stem.lrc"))
            val library = tree + (folder to page)
            assertEquals("08. $stem.lrc", find(library, binding(song)) { tags.copy(title = original) }?.name)
            assertNull(find(library, binding(song)) { tags.copy(title = stem) })
            assertNull(find(library, binding(song)) { tags.copy(title = original, artist = null) })
            assertNull(find(library, binding(song)) { tags.copy(title = original, durationMs = song.duration - 2) })
        }
    }

    @Test fun changedSpellingRequiresOriginalMetadataEvenWithAnAlbumAnchor() {
        val original = song.copy(title = "One</Two")
        val expected = tags.copy(title = original.title)
        fun accepts(input: MangoLyricMatch.Tags, manual: Boolean = false) =
            MangoLyricMatch.acceptsRecording(original, "09. OneTwo.flac", input, manual)
        assertTrue(accepts(expected))
        assertTrue(accepts(expected.copy(durationMs = song.duration + 1)))
        for (other in listOf(expected.copy(artist = ""), expected.copy(title = null),
                expected.copy(title = "OneTwo"), expected.copy(artist = "Other"))) {
            assertFalse(accepts(other))
            assertFalse(accepts(other, true))
        }
        for (other in listOf(expected.copy(album = null), expected.copy(album = "Other night"),
                expected.copy(durationMs = null), expected.copy(durationMs = song.duration + 2))) {
            assertFalse(accepts(other))
            assertTrue(accepts(other, true))
        }
        assertFalse(MangoLyricMatch.acceptsRecording(original, "Another.flac", expected, true))
        assertTrue(MangoLyricMatch.acceptsRecording(song, name, tags.copy(artist = null), false))
    }

    @Test fun conflictingRecordingNeverWinsFromTheFolderName() {
        assertTrue(MangoLyricMatch.consistent(song, tags))
        assertTrue(MangoLyricMatch.consistent(song, tags.copy(artist = null, durationMs = 129_999)))
        assertFalse(MangoLyricMatch.consistent(song, tags.copy(durationMs = 135_000)))
        assertFalse(MangoLyricMatch.consistent(song, tags.copy(album = "Other edition")))
        assertFalse(MangoLyricMatch.consistent(song, tags.copy(title = "Outro")))
        assertFalse(MangoLyricMatch.consistent(song, tags.copy(artist = "Guest")))
    }

    @Test fun mismatchedSidecarIsNotShownEvenIfItsFileNameLooksRight() {
        assertTrue(MangoLyricMatch.consistentHeaders(song, "[ti:E\u0301CHO]\n[ar:Group]\n[al: Night ]\n[00:01]A"))
        assertTrue(MangoLyricMatch.consistentHeaders(song, "[ar:]\n[offset:250]\n[00:03]B"))
        for (tag in listOf("ti", "title", "ar", "ARTIST", "al", "Album")) {
            assertFalse(MangoLyricMatch.consistentHeaders(song, "[ti:Écho]\n[$tag:Other]\n[00:00]C"))
        }
    }
}
