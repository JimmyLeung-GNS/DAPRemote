# Use your own timed lyrics offline

Use **Player → Lyrics** for the current song. The reader follows timed lines automatically. If you have one file, choose **Add lyrics → Open LRC or TXT file**, check it against the recording, then tap **Save offline**. Plain text scrolls by hand.

For hundreds of songs, Remote 17 and later can import one local collection per saved player and source. Prepare it once on your computer, then use it without internet. This leaves the DX340 music library and Apple Music downloads alone. The [device report](test-results/2026-12-27-offline-media.md) lists what has been tested.

## Prepare the file on Windows

Use a local folder containing your own music and timed lyrics. Each audio file and its LRC need the same name in the same directory. For example, pair `01. Sample.flac` with `01. Sample.lrc`. Keep the track number. Choose ordinary local files, outside any streaming service's download folders.

Run from the repository root with Python 3.10 or later and Mutagen installed. No network connection or device is needed. The first command checks the files and prints totals. It writes nothing.

```powershell
python -X utf8 scripts/prepare_offline_lyrics.py --music 'D:\ExampleMusic'
```

To create a private file, choose a new name. The tool refuses to overwrite a file. It rechecks matching filenames, audio file details and lyric contents before finishing. If the collection changes during a scan, let the edits finish and run the command again.

```powershell
python -X utf8 scripts/prepare_offline_lyrics.py --music 'D:\ExampleMusic' --out "$env:USERPROFILE\Downloads\Music.dx340-lyrics.json"
```

* **Ready for phone validation** counts potential imports. The phone checks each entry again. Neither count measures how many Apple Music songs will match.
* **Short files requiring review** have fewer than five distinct timestamps with text. Check the words, recording and timing individually. One line may be correct for an interlude or incomplete for a song. If a file really is complete, add `--reviewed-short 'D:\ExampleMusic\Artist\Album\01. Intro.lrc'` to the command, replacing the example with its exact path. Repeat the option for each one you checked. This does not bypass any other check.
* **Repeated text requiring review** means the file has at least five nonempty timestamps but repeats a single line throughout. Word timestamps, case or extra spaces alone do not create another line. If you checked the file and this is intentional, use `--reviewed-repeated` with its exact path. A song with other lines and a repeated chorus does not need this extra check.
* **Filename and title disagree** means the audio tag cannot confirm the file name, even after removing a track number. An artist prefix such as `Artist - 『Song』` is accepted only when the full artist and title agree. Check other recordings individually.
* **Legacy WAV text** can appear garbled in the player. The tool accepts a reversible GB18030 correction for mislabeled Latin-1 tags only when the corrected song and artist agree with the filename and an enclosing folder. It leaves the original files unchanged. If the same timed text passes validation under both spellings, the tool can include the original tags too. These extra entries appear under **legacy WAV aliases**. Remote counts them separately when you import. Your number of distinct recordings is the **ready for phone validation** count. Conflicting names, explicit headers that disagree or insufficient space prevent the extra entry.
* **Missing or incomplete tags** need a title, one artist, an album and a duration. Other exclusions include conflicting headers, duplicate recordings, links and ambiguous audio files. Individual import is available for recordings you can identify yourself.
* **Limits** are 4,096 entries including aliases on Remote 33, with the same 8 MiB limit on the transfer file. Use up to 2,048 entries on older phones. If either limit is exceeded, choose a smaller folder. Remote 23 and later can [add songs to the collection you already use](#add-songs-or-improve-the-timing-later). Earlier builds support only one import at a time. The tool reads ordinary FLAC, WAV, M4A, MP3, AIFF, Ogg and Opus metadata. That does not add playback formats to Mango.
* **Timing** uses UTF-8 or BOM-marked UTF-16 LRC files, up to 64 KiB and 600 timestamps per file. Check the album version and timing against the song. A valid lyric file can still contain wrong or incomplete words.

### Prepare lyrics without a matching audio file

If you already have timed lyrics for a song that only plays in Apple Music, you don't need a copy of the audio. On Remote 24 or later, tap the song title in **Player** or check the empty **Lyrics** screen for the album and exact length. Narrow screens and large type show the details directly. Use the title, artist, album and length of **that recording**. A live version or a single can have a different timeline.

Put your own LRCs in a separate local folder. Include these four lines **before** the timed words in each file. These example details belong to `01. Sample.lrc`.

```text
[ti:Sample]
[ar:Artist]
[al:Album]
[length:04:13.031]
```

Check the folder, then choose a new output file. This mode reads only LRCs at the top level of that folder. It needs Python 3.10 or later and works without Mutagen or any audio files.

```powershell
python -X utf8 scripts/prepare_offline_lyrics.py --lyric-folder 'D:\My timed files'
python -X utf8 scripts/prepare_offline_lyrics.py --lyric-folder 'D:\My timed files' --out "$env:USERPROFILE\Downloads\Timed.dx340-lyrics.json"
```

Use three digits for milliseconds. The last timestamp in a file doesn't tell you the recording length. The tool skips incomplete details, conflicting names and duplicate versions. The same checks for short and repeated files apply. For one song or a file without complete details, use **Add lyrics** in the reader and check it before saving.

## Optional check for retitled WAV and FLAC copies

If a PC WAV has a matching LRC and the DX340 uses a differently named FLAC of the same recording, check both sets of tags before preparing the collection. This extra step requires an authorized USB connection to the player and Android Platform Tools on the PC. Everyday control remains Bluetooth-only.

1. Run `python -X utf8 scripts/android-player-inventory.py --list` and identify the player's current transport number. If more than one device is connected, choose the player. Check again after reconnecting.
2. Replace `7` below with that number. Keep the files in their usual artist and album folders. Wait for edits to finish. This first command prints totals only.

```powershell
python -X utf8 scripts/prepare_offline_lyrics.py --music 'D:\ExampleMusic' --player-transport 7
```

3. Check **verified player FLAC aliases**. To include these in a new file, repeat the command with the same `--player-transport` and add `--out` as above. If the connection or files change, repeat the check.

The comparison reads FLAC metadata from shared internal **Music** and checks the sample rate, channel count, bit depth, frame count and audio checksum against an uncompressed local WAV. It requires unique recordings, the same artist, matching durations in milliseconds and complete labels. Titles must match. For concert tracks, a title can include a caption naming both the artist and the concert in the player’s album tag. Numbered MC tracks can differ by a space. A matching checksum alone cannot resolve a mislabeled track. It never changes the files. It trusts the player file's recorded checksum and does not decode the FLAC audio or inspect streaming-app storage. It skips files it cannot identify. This can add alternate names, not new words. The phone still needs the right recording and the same duration.

### Optional check for small differences between concert tracks

Some editions divide a continuous show a few samples earlier or later. To check these as well, repeat the read-only USB comparison with **both** flags. Replace `7` with your player's current USB transport number.

```powershell
python -X utf8 scripts/prepare_offline_lyrics.py --music 'D:\ExampleMusic' --player-transport 7 --concert-boundaries
```

**Verified concert boundary aliases** are additional names for the same performances. The tool requires corroborating artist, song and concert labels, unambiguous numbered PC tracks and an exact checksum for the **entire player track**. It reads local PCM samples in memory. Where necessary it checks an immediate WAV neighbor on the same disc with matching album, artist and event. Keep the numbered WAV and LRC siblings together. It cannot use a similarly named studio song.

At most two milliseconds may differ at either end or in total length. The start must be a whole millisecond. The comparison rejects ambiguous positions, conflicting tags, and player lengths exactly halfway between two milliseconds. It leaves the original lyrics and timings unchanged, so the displayed times can differ by up to two milliseconds from that cut. The phone still checks the player edition's own tags and length. Short files still require review.

Use both flags again when creating a file with `--out`. Only the PC comparison uses USB. Imported lyrics work without the PC or internet.

## Import on Android or iPhone

1. Transfer just the new file privately to a **local** folder on your phone. Keep the full `.dx340-lyrics.json` ending. On iPhone, choose a file already downloaded under **On My iPhone**. Avoid cloud-only files.
2. Connect over Bluetooth. Select **Mango Player** or **Apple Music** on **Player**.
3. In **Setup → Offline lyrics**, choose **Lyric collection** for that source. On Remote 24 or later, you can start directly from an empty **Lyrics** screen with **Import lyric collection** or **Add to collection**. Check the player and source shown, then tap **Choose file**.
4. Review the recording count and any skipped entries. **Cancel** makes no change. **Save collection** stores the files privately in Remote. The original file is no longer needed for playback. When you import from Lyrics, the reader checks the current song again locally. If a different song has started, check its details before trying again.
5. To use the same collection with the other music app, change source and repeat the import. The apps can report different album names or durations. Check each one separately.
6. Leave **Lyrics** open through a song change. The old words should clear as the next recording is identified. Restart Remote and reconnect to verify offline reuse.

**Checking current song…** means the phone is waiting for the player to confirm the recording. If it changes to **Waiting for song details**, you can tap **Refresh player**. Neither message means the lyric file is missing. Wait for the new title before choosing a different file.

### Add songs or improve the timing later

From Remote 23, open **Setup → Offline lyrics → Lyric collection → Add or update → Choose file**. Choose the new collection for this player and music app. Check the counts before saving.

* **Add new only** keeps every existing entry and adds recordings it has never seen.
* **Add and update** also replaces changed entries with the same title, artist, album and duration. When there are only changes, the button reads **Update changed**. This can replace better timing on your phone, so check the file first.
* Songs left out of the new file stay on your phone. **Cancel** leaves the old collection intact. Your individual song saves and the choice of which source opens first are separate.

The combined collection must fit the same size and entry limits. For a song with corrected album or artist information, check **Search offline collection** if two versions appear. Repeat the update for the other music app if needed.

### Compare two copies of one song

On Remote 25 or later, keep **Use player first** and import a collection for the current music app. When a song already has lyrics, you can check your other copy without changing the preference for the whole collection.

1. In **Lyrics**, tap **… → Compare phone lyrics**. This appears when the phone has a collection for this player and source, the recording details are complete and you're viewing the Music file or an exact individual save.
2. Compare the number of nonempty lines, the last timed line and any second-language lines. The last timestamp is the start of a line. It cannot tell you whether words are missing after that point.
3. Tap **Preview phone lyrics** to follow the imported copy. Use **Original** to go back. Closing the preview leaves your files unchanged.
4. To use the preview next time, tap **Save**. If you already have an individual copy, choose **Review → Replace offline copy** only if you want to replace it. This affects one recording on this phone. It leaves the collection and the DX340 file alone.

This comparison checks the full title, artist, album and duration in milliseconds. A whole-second fallback or a different concert take cannot replace the current words through this check. Identical words and timings need no preview. The comparison runs on the phone and sends no new lyric request to the player.

### Choose which file opens first

If your phone collection has a more complete or better timed file than the one beside the music, open **Setup → Offline lyrics → Lyric collection → Use phone first** after import. This option is available from Remote 21. It applies only to the selected player and music app. Your individual saved choices always come first.

* **Use phone first** opens the imported file immediately when the title, artist, album and exact duration match. Remote skips the Bluetooth file request for that song. If those details differ, the usual player lookup still runs. A similar title or rounded duration cannot override a player file.
* **Use player first** restores the default. Removing the collection also resets this preference. Neither option changes a song or lyric file on the player.

### Why a song can still be missing

**Default lookup** starts with your individual saved copy, then checks for a matching LRC in shared Music on the player. When no matching file is available, Remote checks the collection for the same title, artist, album and duration. Apple Music sometimes loses the fraction of a second after a restart. If there is no exact match, a whole second can match a single precise duration in that second. Two different precise durations never match. Mango requires the exact duration. The collection check stays on the phone. A timeout, interrupted transfer or changed track can require another attempt.

**Same title, different artist** means that Remote 20 found the title in the local collection with different credits. Tap **Review title matches** to see artists, albums and durations. Tap one recording to preview its words. You can change the title or artist to refine the list. This works offline on both phone platforms. The app never uses that suggestion automatically.

**Other recordings on this phone** appears when the title and artist match but the album or duration differs. Compare the current album and duration with the candidates. Tap one to preview it. The timing can differ between a studio recording and a concert. Only tap **Save offline** if the words and timing fit. Previewing a recording never starts a song or overwrites a saved copy. **Find in Music** checks the player's shared Music folder separately.

**Search offline collection** lets you enter a different artist name or title, such as a Japanese credit instead of its romanization. For an artist and title search, copy the spelling and capitalization from the tags. If there are already suggestions, choose **Other recordings on this phone → Change title or artist**. Only recordings from the imported collection are listed. Tap one to preview the words. No internet, automatic substitutions or new files on the player are involved.

**Title found with different capitals** on Remote 33 means the phone found a possible title in the imported collection. Tap **Review similar titles** and check the version before saving. A title-only search tries lowercase, uppercase, the first capital and initial capitals after spaces. Enter the exact title yourself for unusual spellings. This extra check never chooses words automatically or opens Apple Music. It applies to the collection on this phone. The player’s Music folder is checked separately.

**Search by title only** is available for collections imported with Remote 18 or later. Use this when the phone shows an English credit and your file has a different artist name. Open **Search offline collection**, keep or edit the exact title, then tap **Search by title only**. Check the artist, album and duration of each result. The list shows up to 24 recordings, with the closest lengths first. Tap a recording to preview it. The phone never chooses based on title alone.

Older collections still match exact recordings, even when their index has no artist labels. On Remote 23 or later, open **Add or update** and select the original transfer file again. Check that you want to use those words and timings, then choose **Update changed** or **Add and update**. This adds artist labels for the matching entries so you can find them by title alone. **Add new only** leaves older entries as they were. Your individual saved copies stay in place.

**No match** means the phone needs a matching file, or the recording details are incomplete. A cover image or an Apple Music download alone does not supply a timed file. **Read Apple Music lyrics** is a separate action that can wake the player. The temporary panel is never added to this collection. **Find online** is optional and requires internet.

### Privacy and removal

The transfer file contains song names, artists, albums, durations and words. Keep it private and out of Git. It contains no audio or signing material. The phone keeps only scoped fingerprints, integrity and offset information, album labels, artist labels for new imports, durations and lyrics. LRC headers themselves can also contain credits. No title, path or lyrics are sent to an online service by import or automatic matching.

Open **Setup → Offline lyrics → Lyric collection** on the same player and source to see the count or remove that collection. This keeps your individual saved choices. **Manage saved lyrics** handles those copies separately, up to 200. Neither action changes the original files on the PC, player or phone.
