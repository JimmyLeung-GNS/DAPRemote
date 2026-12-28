# Offline covers and timed lyrics on the Pixel and DX340

**28 December 2026 · 16:06 HKT.** The [completed transfer and follow-up tests](2026-12-28-lyric-transfer.md) supersede the earlier pending-copy status below.

**Earlier on 28 December.** Start with [Remote 25](#remote-25-28-december-hkt), [recording matches](#matching-additional-recordings-28-december-hkt) and [remaining checks](#remaining-checks). Earlier sections document the builds that produced each result.

27 December 2026, HKT. This follows [the seven sleep refreshes](2026-12-27-sleep-refresh.md). The [redacted counts](2026-12-27-offline-media.json) contain no music, pictures, lyric text, device serials or signing material.

## Initial physical checks on Remote 14

**Verified on both devices.** The pre-update installation, trusted original development signer and replacement were compared before each in-place update. The following SHA-256 values identify the installed APKs. The Companion version code alone does not identify a build.

| Device | Software | SHA-256 |
| --- | --- | --- |
| iBasso DX340, Android 13 | Companion 0.1.0 (1), debug | `279819a80571804e5a72608d5d8591804cdd9378e53ff5d8ed8dbf5113d86882` |
| Pixel 9a, Android 17 | Remote 0.2.0 (14), release | `72cc0552e71d42c84ca446dd6e5c35cde5f65c9a75c299255c7f45a47e580cee` |

The DX340 ran Mango Player 4.1.37 (240) and Apple Music 7.1.0 (1635). Bluetooth carried the Remote requests. USB provided power and ADB observations. The player display stayed asleep during the Remote 14 checks. Wi-Fi was enabled and Pixel data was enabled. **Strict radios-off field use is unverified.** No online lyric lookup, automatic Apple Music UI read, volume test or store upload was used. No app data reset, new pairing, permission, controller approval or storage setting change was required. Apple Music's private downloads and concert backups were left alone.

## What changed

* **Companion lyrics.** Match a Music sidecar to the correct version using the original recording identity, filename and available tags. Handle full Windows-safe filename variants and certain Unicode WAV metadata. Keep the strict artist, album, duration and ambiguity checks. Do not substitute a similarly named concert version. Read a fresh bounded copy. Accept UTF-8 and BOM-marked UTF-16.
* **Timing.** When Mango sends an unmoving playback sample, anchor the estimate to the current recording and distinguish it from measured progress. Pause, resume, seek, rollover and stale readings have separate handling. Companion now reports the estimate state to supported clients. The Watch and shared phone code label estimates and stale values. A moving estimate is not a second measurement of Mango's internal clock.
* **Queue and Music.** Preserve existing BLE paging and item IDs. Offer small verified images on request to capable remotes. Use source-exposed queue images and bounded reads of permitted local metadata. Validate an image before caching or displaying it. Ordinary shared M4A rows can show a picture while remaining unplayable. A missing image does not prevent playback or turn a folder into a track.
* **Remote.** Reuse a saved image only when the player and list identity still agree. Bind an unnumbered continuation to the overlapping end of the preceding ordered list. Restore earlier pages on Back. Reject ambiguous matches and changed keys. Cached rows cannot select a song. On a lyric miss, show a safe local filename suggestion immediately when available. The same Dart changes apply to Android and iPhone.

## Physical phone and player

| Check | Result | Scope |
| --- | --- | --- |
| Apple Music Queue | Verified 73/73 | Pixel row titles and picture crops matched the ordered Bluetooth queue images, including repeated album art. |
| Mango Queue | Verified 35/35 | Each visible row matched the current album picture. These tracks shared one cover. |
| Player picture | Verified for both sources | Before and after restarting Remote the two 270 × 270 crops matched their respective originals exactly. |
| Mango saved position | Verified for the paused sample | At 47,645 ms the Reader showed the local file and its 47,542 ms cue. Reopening after restarting Remote returned the same position and words. |
| Mango natural changes | Verified for two transitions | Lyrics stayed open for rows 21 → 22 → 23. No manual reopen. See the sampling limits below. |
| Real Apple Music lyrics | **Missing for the current single** | One local request before and one after restarting. Find in Music offered no matching file. The track did have artwork. |
| Controlled Apple Music file | Verified separately | With a temporary test file in shared Music, the same paused recording showed the expected timed marker, including after restarting Remote. The file and saved test copy were removed. |

The queues are snapshots of these lists. They do not establish coverage of every Apple Music playlist, the entire downloaded library or another queue. No Apple Music screen was opened to repair a missing image.

**Natural playback.** All 31 Pixel samples retained the connection. All 30 stable samples had matching words and zero previous-song hits. One capture crossed the second boundary and showed a reading state with no words. The middle track reused a saved copy. The next track required one fresh `GET_LYRICS`. There were nine distinct selected timestamps on the middle track and five on the last. The source's raw playback position could remain fixed while it reported playing. The moving estimate and natural song changes were observed. This does not measure subsecond audio synchronization, headphone audibility or audio quality.

**Apple Music control case.** The actual single was paused at 33,185 of 253,031 ms. No title, artist and album match with a local timed file was found for any of the 73 queue entries in the inspected inventory. Of 72 distinct queue titles, 17 also appeared in local tags. Thirteen of those had multiple local candidates by name. A longer concert recording of the current title was a different version. The media session provided no usable public lyric text. A path-like field does not authorize reading private downloads. The positive test used 64 numbered test markers in a 2,946-byte UTF-16LE file with BOM, at the previously absent filename suggested by Remote. The first load made one `GET_LYRICS` request. Marker 9 was selected before and after restarting Remote, with no new lyric request for the saved copy. Cleanup checked file identity, removed only test data and reproduced the original miss. This verifies local reuse, not lyric availability for the actual song.

**Restoration.** The playback test returned Mango to the original queue row, paused at 47,645 ms, 481 ms earlier than the initial 48,126 ms observation. Apple Music remained paused at 33,185 ms. Retain that small Mango offset in comparisons. The player screen was not used to start playback.

## Shared Music catalogue

**Separate physical Bluetooth check from Windows.** The approved PC read all 714 distinct pages with the player asleep. The first two attempts were interrupted by a Bluetooth disconnect and a write timeout. A resumed pass used a smaller known-cover list and a longer write timeout. Repeated pages were counted once. This verifies eventual coverage, not an uninterrupted transfer.

| Directories and files | Available covers | Missing covers |
| --- | ---: | ---: |
| 3,066 playable recordings, 2,311 FLAC and 755 WAV | 3,054 | 12 |
| 26 preview-only M4A files | 26 | 0 |
| 158 folder entries | 132 | 26 |

The missing recordings were WAV files without an embedded cover in four folders without direct artwork. Generic folder and music icons were excluded. A parent with no direct file can show a folder icon even if a deeper album has a picture. Companion supplied all 3,080 expected file images and all 132 expected folder images, with no unexpected assignments. Independently extracted reference crops matched the 122 source image groups. The smallest coarse correlation was 0.9473. Reused images are counted by row for coverage and by group for comparison.

**Pixel folder pass on Remote 14.** The Pixel read the same tree through its own Bluetooth link. The player remained asleep. There were 505 UI captures across 159 directories with 3,250 different rows. Only directory navigation and scrolling were used. All 3,054 expected playable pictures, 26 M4A pictures and 132 direct folder covers matched. There were 38 glyphs, covering the 12 unpictured WAVs, 21 top-level folders and five other folders. All 1,481 visible lyric hints agreed with the inventory. This verifies the phone list, not 3,066 separate song selections.

Compare the ordered row labels against the fresh catalogue. For each whole 94-pixel tile, mask the badge and check the crop against the expected image at native phone scale. For one low-contrast folder, the first score was 0.9131, below the 0.93 regional threshold. Two new screenshots compared the same region across all 119 distinct Bluetooth JPEGs at three sizes. In each, the expected reference ranked first with a mean absolute channel difference of 0.96 versus 30.891 for the runner-up. The comparison did not assign the image by title or count generic icons.

## File availability and replay

**Read-only inventory.** Of the 3,066 playable recordings, 1,481 had a corresponding LRC on the DX340. The same number of hints was received over Bluetooth. The indicators describe file presence. They do not prove that a source exposes sufficient metadata to select the file automatically.

**Local code checks using the inventory.** All 1,481 device files passed decoding, timed parsing and saved-copy round trips. Matching with recorded metadata for both source types accepted 1,470 cases, up from 1,440 for Mango and 1,412 for Apple Music in the earlier replay. Nine untagged WAVs and two conflicting names remained unresolved. Replay is not 1,481 physical playbacks.

**PC matches.** 607 additional timed files were paired with previously uncovered recordings using recording fingerprints and format details. All 607 passed local parsing and saved-copy checks. Of those, 601 passed metadata replay for both source types. Six need review. A further 978 playable recordings had no matching LRC in the inspected locations. The PC files changed during development. Recheck current hashes, tags, destination names and existing files before any authorized transfer. None of the 607 has been installed by this check. Personal filenames and per-record results remain only in the ignored local inventory at `artifacts/dec27-media/offline-lyric-transfer.html`.

## Local builds and regression checks

* Flutter 3.41.4, offline locked packages, clean `flutter analyze`, 1,785 selected passing tests and a release Android APK. Focused reruns passed 455 cases and `scripts/test-phone-lyrics.ps1` passed 437 plus four presentation cases. These runs overlap.
* Offline Android Gradle tests passed 169 core protocol, 27 controller, 250 host, 362 adapter and seven library cache cases. Three additional targeted state change tests passed. The Companion assembled and debug lint completed without errors. The final debug build matched the installed hash. Volume-related cases were excluded.
* Swift 6.4.4 on Windows passed 47 portable protocol and lyric tests. Parsing 28 Swift files checked syntax only. No Apple SDK build, signing, Watch transfer or iPhone device result is inferred from these checks.
* No GitHub Actions run or remote deployment is part of this local check.

## Follow-up on Remote 15 and 16

The same Companion stayed installed. Both in-place Pixel replacements passed signer and installed APK checks. Remote 0.2.0 (15) had SHA-256 `1ec158683b7625c10f8232889ad190976c5f6d30da36d90452b28d9f1947b371` and (16) had SHA-256 `238af6a18be884923ed2d01e81112a5c836d22b38894d02e99827cf5b291d292`. The phone reconnected in about 1.8 seconds after each update.

**Verified on each build with the DX340 asleep.** On the Pixel the Apple Music queue showed the expected picture on 73 of 73 distinct rows across 16 reference images. Each picture was the closest of those 16 and the gap to the next best match exceeded 14 intensity levels. Mango showed the shared album cover on 35 of 35 queue rows. For each source, the 270 by 270 Player cover crop matched exactly across a Remote restart. This covers the current queues and two Player images. Apple Music library-wide artwork remains unverified.

The paused Apple single at 33,185 of 253,031 ms still had no matching personal lyrics, before and after restart. The phone requested lyrics once per opening and cleared the old words. On both builds Mango's paused row 21 showed at least two matching lines and no neighbouring track text on both openings. On build 16 the selected labels were 32,522 and 44,542 ms at position 47,485 ms. The labels indicate the timed lines on screen and are separate from the playback position.

**Build 15, natural change.** During Mango rows 21 → 22 → 23 the phone stayed linked for 31 of 31 samples. All 30 stable samples showed the correct words without a tap. The other sample showed loading. No previous song text appeared. At least nine distinct highlighted times appeared on row 22 and five on row 23. Running positions included estimates. Playback was paused again on row 21 at 47,485 ms, 641 ms earlier than the original position. An earlier ADB preflight timed out and a separate USB transport change interrupted setup. Both are excluded from this successful run.

**Build 15, synthetic Apple control.** A temporary 64-marker UTF-16LE sidecar for the paused Apple track loaded at marker 9. A Remote restart returned to the same marker without another player lyric request. After removing only the test data, the original missing state returned. The shared tree inventory and hashes of the 1,481 pre-existing lyric files were unchanged. The single still has no verified personal lyric file.

**Artist folders.** Build 15 retained more image references, up to 1,024 distinct scoped JPEGs and 2,048 references. At the Music root, zero of 21 folders initially had previews. After visiting first pages, 20 showed previews on return and again after restart, with one root browse request and no background child requests. Build 16 also records the verified path to each nested folder. In a stricter two-tile check, both expected images ranked first of 119. One tile failed the secondary threshold at mean difference 9.205 against a limit of 9. Its runner-up was 52.126. That failure remains recorded separately.

**Windows only.** The selected Flutter suites passed 1,803 cases on build 15 and 1,805 on build 16. A simulated mixed-library restart retained all 648 distinct pictures after the image budget change. Previously 136 were lost. This simulation says nothing about which Apple Music library rows expose artwork.

### Pixel library, Remote 16

The Pixel displayed **3,250 distinct rows** across all 159 directories. There were 506 accepted screen captures, including overlaps as the phone scrolled. Every row matched the corresponding position, name and type in the separate Bluetooth catalogue. The checks compared visible images to 119 reference previews and inspected the presence of lyric indicators. They did not play every track.

| Music on the Pixel | Rows with pictures | Missing |
| --- | ---: | ---: |
| Playable tracks | 3,054 of 3,066 | 12 WAVs |
| Preview-only M4A | 26 of 26 | 0 |
| Folders after visits | 154 of 158 | 4 |
| All rows | 3,234 of 3,250 | 16 |

All 1,481 expected local lyric indicators were present. Of the 3,234 image rows, one was below the initial correlation threshold and was checked again. Its expected picture ranked first among 119 in two new captures with a mean pixel difference of 0.960 and the next best at 30.891. Four additional controls ranked first twice. The earlier secondary threshold failure on a nested folder remains as recorded above.

**Power and interruptions.** For 677 rows in 30 directories the player was asleep. A USB power event woke the display and interrupted the original run. Two recovery attempts did not establish continuous sleep. In the remaining 129 directories, 2,573 rows were checked with the DX340 locked and the display awake. The five repeat comparisons also used that locked state. The Pixel retained the Bluetooth connection at the final sample. After confirming the power wake in the system log, the display was put back to sleep. Neither playback session changed. These combined counts cannot be used as one continuous sleep run.

## Remote 17 on Pixel 9a

**Installed in place.** The original signing certificate and installed SHA-256 `73ffd62dab048ba636a28b626457d254cec7a5496e195ea4a0794eca90238d50` were verified on Android 17. The phone subscribed again after 1.9 seconds with the same DX340 Companion and both sources paused. The player display stayed asleep for the queue, Player and lyric checks below.

* **Pictures.** The Pixel showed the expected image on all 73 Apple Music queue rows and 35 Mango rows. The Apple comparison used 16 different previews, with every expected image ranked first and the nearest alternative at least 14.211 intensity levels farther away. Mango had one shared album picture. Each 270 by 270 Player image was pixel-identical across a Remote restart.
* **Mango, personal lyrics.** At 47,485 ms on row 21 the phone displayed 0:47 of 0:59 with four matching lines both times. With Lyrics open, Mango advanced to row 22 and then 23. All 31 Bluetooth samples were linked. All 29 stable samples matched the current recording. The two boundary samples showed the next saved copy and a loading message respectively. No previous-song text or reopen prompt appeared. After the first change there were nine distinct highlighted times, and after the second there were five. There was one new player file request during playback.
* **Time.** The raw Mango position held at 160 ms on row 22 while the phone explicitly showed an estimate and moved the highlight. When paused on row 23 at 37,549 ms the phone showed 0:37 and the 37,061 ms cue. The test restored the original paused row 21 at 47,357 ms. This was 128 ms earlier than before the build 17 playback check and 769 ms earlier than the original 48,126 ms. Apple Music remained at 33,185 ms.
* **Apple Music, personal lyrics.** The paused single had no verified personal file before or after reopening. This remains a genuine miss. Its 73 queue entries have no exact local title, artist and album match. Of 72 distinct titles, 17 occur locally and 13 have multiple possible title matches. A title alone cannot identify an edit or performance.
* **Apple Music, synthetic control.** On that same paused recording, a temporary 64-marker UTF-16LE file loaded at marker 9. Saving and restarting returned the same marker with zero additional lyric reads on that opening. Removing both test copies restored the original miss. The check used the shared Music directory. It did not open the Apple Music panel or read private files.

### Offline collection on Remote 17

**Five physical tests with synthetic files.** The Pixel imported each new collection through Android Files into an empty test slot. Each case was opened before and after restarting the app. Both real source sessions stayed paused, the player stayed asleep, and only the selected source's temporary test data was removed. The original Apple Music miss returned. The 4,585 shared Music files were still listed and all 1,481 original lyric hashes matched.

| Test | Pixel result |
| --- | --- |
| Apple Music, whole-second length | The single 253,000 ms candidate matched the 253,031 ms recording. Both openings highlighted marker 9. |
| Apple Music, 2,048 entries in 7,141,586 bytes | Accepted 2,045. Rejected a conflicting header and both members of a duplicate. The last recording loaded at marker 9 twice. |
| Different album | No automatic substitution. The explicitly chosen album displayed its own marker 9 twice. |
| Different artist | The explicit artist search found the other credit. Marker 9 appeared only on selecting it. |
| Mango | The real file in Music took precedence over the synthetic collection. Four correct lines appeared twice with no test text. |

Every opening made one local Music request before checking the collection. An individual saved copy had avoided that request in the separate 64-marker test. The initial whole-second and alternate-artist checks stopped on off-screen controls. The completed checks used the existing test imports and scrolled to those controls. They did not start new imports over existing data.

**Two nested folder samples.** Each expected reference ranked first of 119 twice. The secondary threshold still failed on one folder at 9.205 against a limit of 9. Its runner-up was 52.126. It met the ordinary screen comparison with 0.952 correlation and 10.44 mean channel difference. Preserve the strict failure separately.

**Windows checks.** The selected Flutter suite passed 1,850 tests. The overlapping lyric script passed 473 reader checks and four iPhone presentation checks. The longer simulated Apple Music Songs and playlist trial exposed lost early pictures after a restart. The fix retains a bounded history of ordered pages, accepts delayed image payloads only for the same view, and keeps row identities out of playback commands. A signed iPhone and a complete physical Apple Music library remain separate checks.

### Complete local Music pass on Remote 17

**Pixel display with the DX340 asleep.** The 506 screen captures covered 3,250 entries in 159 directories. There were 3,054 pictures for 3,066 playable files, 26 for 26 preview-only M4As and 154 for 158 folders. The 16 icons were excluded. The same 1,481 local file hints were present. A low-confidence match and four controls were each recaptured twice. Each expected picture ranked first against 119 references, passing the repeat criteria. The USB-powered player was dozing at the end. All 4,585 original file paths remained and all 1,481 original LRC hashes matched. No embedded lyric tag was found in the FLAC and WAV headers checked.

## Remote 18 on Pixel 9a

**Installed and reconnected.** The in-place release SHA-256 was `4ba9be2e6a5dbb450c6f11dec210cc85ca47666647036a54e924fbfbbecaa198`. The signing certificate matched both the installed app and original. The Pixel subscribed again in 2.0 seconds. The DX340 ran the same Companion, asleep on USB power. No radio settings changed. The first ADB window check timed out after reopening Remote. The complete repeat started with both sessions still paused.

**Apple Music.** The current single showed the same 270 by 270 Player crop after restarting and the same missing personal lyrics. All 73 queue pictures ranked first against 16 references. The smallest separation was 14.263. Row 60 exceeded the separate mean channel error threshold of 8 at 10.146. With the row centered, it measured 2.123 twice and its two neighbors also passed twice. Keep the original threshold miss. These checks read Remote and the public playback session, not Apple's library screen.

**Mango.** All 35 queue rows matched the embedded album picture. The Player crop was identical after restarting, and four lines matched on both openings at 0:47 of 0:59. With Lyrics left open there were 31 linked samples through two natural transitions. Of 29 samples stable across the observation, 28 showed matching text and one was loading. There were nine and five different highlighted times on rows 22 and 23 respectively, with one automatic local file request. The phone explicitly marked the clock as estimated while the raw reading held at 168 ms on row 22. At pause it showed 0:36 against 36,557 ms. Row 21 was restored paused at 47,325 ms, 32 ms before the starting reading. Apple Music remained paused at 33,185 ms.

**Failed boundary check, kept separately.** One capture spanned the transition from row 22 to 23. The Pixel still showed the previous title, unavailable timer and row 22 words. The later player sample was already row 23. This does not establish the old words appeared under a new title. The next phone capture showed row 23 and a loading message, followed by the correct lyrics without a tap. No stable sample contained lyrics from another track. Remote 19 addresses the interval after the outgoing estimate ends.

**Offline test data.** Using the paused Apple Music session, a temporary UTF-16LE file selected marker 9 of 64. A saved phone copy restored that marker after a restart without a second player file read. The temporary file and saved copy were removed. Six synthetic collections were also imported privately on the Pixel, checked again after restart and removed. None contained the owner's files.

* A whole-second Apple Music duration matched a unique precise duration. In a 7,141,585-byte test, the last recording was found among 2,048 entries. The importer accepted 2,045, rejecting a conflicting header and both duplicates.
* An alternate album, a changed artist spelling and an explicit title-only search with two artist credits each required a choice. Before and after restarting, only the chosen test recording displayed marker 9. Each test returned to the original miss after removal.
* Mango preferred the real Music file over the collection. It displayed four matching personal lines before and after restart and no synthetic lines.

**Removing a local image.** The Pixel used the Android file picker to add a generated JPEG to an actual blank Music folder. Initially the picker showed a file size and time alongside the name, so the check stopped before selecting anything. The repeat rechecked the unique name, digest, size and stable bounds. The option to cover other blank songs was initially off. After opting in and removing the original test JPEG, the folder preview was identical across a restart and all four previously blank song tiles matched the test pattern (minimum correlation 0.9604). After removal, the folder and four original icon hashes all matched. This test did not supply authentic cover images. The DX340 stayed asleep. All 4,585 original paths and 1,481 LRC hashes were rechecked.

**Windows checks.** The selected 46-file Flutter suite passed 1,920 tests. The overlapping script passed 481 lyric checks and four iPhone presentation checks. The larger shared-image test retained all 6,400 display associations for 120 pictures after restarting. A delayed collection header can now fill only the same open page. One private image can optionally cover blank songs in a Music folder. The [guide](../connection-guide.md) distinguishes these previews from a Player or queue image.

## Remote 19 on Pixel 9a, 28 December HKT

**Verified in place.** The installed Remote SHA-256 was `b5d120b5d5a3f5466f4b4d1ebf74d5b9c5b43d14b4756e81a8e780ac7c1a5552`. The original signer was verified and the Pixel subscribed again after 1.9 seconds. The same DX340 Companion remained installed. These checks used Bluetooth, USB observation and the same paused sessions. Wi-Fi and cellular settings were left alone.

**Playback and lyrics with the DX340 display off.** When the clock of a playing song reaches a credible end before new metadata arrives, the reader now clears the outgoing title, picture and lines and checks the current song. This check requests player state only. A pause, correction or a new confirmed title can end the wait. The estimated position is still distinguished from an observed sample. The timing change was applied to the shared phone interface and Watch.

* At 47,325 ms on Mango item 21 the phone showed 0:47 of 0:59. Four visible lines matched the real local file before and after restarting Remote.
* With Lyrics left open, Mango changed from item 21 to 22 and then 23. The connection was present in all 31 samples. In the 30 stable samples, two or more lines corresponded to the current recording. The capture spanning the second change showed **Checking current song…**, with neither the previous words nor the previous title. No manual reopen action appeared. There was one automatic local lyric request and 9 then 6 distinct highlighted timestamps on the two new tracks.
* On item 22 the raw position could stay at 139 ms. Remote moved an explicitly estimated clock. Pausing item 23 gave 37,518 ms and 0:37 on Remote. The test returned Mango to item 21 paused at 47,197 ms, 128 ms earlier than this run's start and 929 ms before the original 48,126 ms. Headphone audibility and exact sync to the audio were not measured.
* Apple Music stayed paused at 33,185 of 253,031 ms. The current single had no verified matching personal lyric file before or after restart. No Apple Music panel or library was read.

**Queue and Player pictures.** All 73 Apple Music queue rows ranked first among 16 references. The smallest gap to second place was 14.211. Row 60 initially exceeded the absolute mean difference limit of 8 with 8.842. Two centered checks gave 1.608 and correlation 0.9575. Their controls at rows 59 and 61 also passed twice. Mango's 35 rows matched the shared album preview. Both 270 by 270 Player crops were unchanged after restarting the phone app. These comparisons cover the current queues, not all Apple Music downloads.

**Synthetic files on physical devices.** The temporary 2,946-byte UTF-16LE control reproduced marker 9 of 64 after restart with no new read for the saved lyrics. The individual test copy was removed and the real miss returned. The six collection cases covered a whole-second Apple duration, 2,048 entries in 7,141,585 bytes with three rejections, deliberate album, artist and title-only choices, and Mango's real file taking priority. The test image on a previously blank folder survived restart and appeared on four direct songs. The lowest song correlation was 0.9604. Removing only the test picture restored all five original icons. Checks preserved the 4,585 original Music paths and all 1,481 existing LRC hashes.

**Local software checks.** Flutter 3.41.4 analysis passed. All 1,936 selected tests in 46 files passed, including 16 focused end-of-track tests. A separate overlapping script passed 497 reader checks and four presentation checks. Windows Swift ran 48 tests and parsed 28 files. Apple SDK builds and physical iPhone and Watch checks require a Mac.

**Music folders, Remote 19.** In 503 captures of all 159 directories the Pixel showed 3,234 verified pictures on 3,250 entries. There were 3,054 on 3,066 FLAC and WAV rows, 26 on 26 preview-only rows, and 154 on 158 folders. The 16 placeholders belonged to the same 12 WAV files with no embedded image and their four folders. All 1,481 adjacent lyrics were indicated. One borderline comparison and four controls were repeated twice with the pictures centered. The expected reference ranked first on both passes. The DX340 display remained off at each observation, including all 76 repeat observations.

The first pass paused after 56 directories and 1,262 rows because the test reader opened a diagnostic file during a write. It retried the empty read and resumed at the next directory after validating the screen and saved counts. The final inventory and content checks found all 4,585 original files and 1,481 original LRCs unchanged.

## Initial preparation of extra lyrics for both sources

[Collection guide](../offline-lyric-collection.md) · [Music, Queue and personal covers](../connection-guide.md#browse-once-reuse-covers-offline)

**Local dry run.** Of 1,691 PC files, 1,640 recordings passed the default checks. Another 84 entries preserve reversible spellings of older WAV tags. All 1,724 records parsed in the phone importer. These are alternate names for the same files. The 43 short files, five names inconsistent with metadata and three incomplete records were excluded. Individual review can allow a short file. The tool rechecks the matching audio, lyric contents and sibling names before finishing. Later file changes still require a fresh check.

Of the 607 verified PC audio matches for recordings missing a player LRC, **552** had an exact phone key when compared with the inventory tags and duration. The other 55 comprised 25 short files, 23 retitled recordings, three with missing tags, three filename conflicts and one duration difference of one millisecond. Separately, 1,033 records matched recordings that already had a player LRC. These counts measure available files and identity rules. They exclude any claim that every recording has full, correctly timed words. The separate Companion replay matched 601 of 607 using the player's own tags, so these figures should not be added together.

**Apple Music.** Of 72 distinct queue titles, 17 matched 55 entries in the proposed PC collection by title alone. Of these, 15 titles matched 38 entries for local recordings lacking a player LRC with a ready PC file. These are subsets, and the same recording can have two names. None was confirmed to be the required Apple Music recording. An alternate-language credit can be found through **Search offline collection → Search by title only** after a Remote 18 import. The listener must choose a recording to see its words. Never assign concert lyrics to an album on the strength of the title alone.

**No personal transfer.** The private, searchable report under `artifacts/dec27-media/offline-lyric-transfer.html` includes filenames. Keep it local. The owner confirmed files are available. Their destination has not been selected. Do not write the personal collection or change the player's Music folder without that decision. Recheck the current files against the recordings before any approved transfer.

## Remote 20 and 21 changes, 28 December HKT

* The Songs cache now recognizes a verified top-level list after the search field scrolls away. With no row numbers it needs an unfiltered opening and the same ordered pages with overlap. Search responses do not teach it an unfiltered order. A restored preview has no authority to play a row.
* When a local lookup finds no exact recording, **Review title matches** can offer entries from other artists in a phone collection. A tap reveals artists, albums and durations. A second deliberate choice previews the file. Only a saved individual choice or matching recording can supply words automatically.
* Remote 21 adds **Use phone first** under **Setup → Offline lyrics → Lyric collection** after import. The setting is local to the selected player and source. A verified exact recording can open without a Bluetooth file read. Individual saves still come first. A whole-second Apple Music difference cannot override a player file. A damaged or missing exact entry leaves the player lookup available. **Use player first** restores the default.
* The Apple Music single remains a separate test from the user's concert files. The 73-row queue and combined inventory had 17 distinct exact title overlaps. Just three of those titles appeared next to an LRC on the DX340. One common title alone occurred on 41 recordings across different artists. The current single had no verified local LRC, and a similarly named live performance was about 14 seconds longer.

**Comparison of existing files.** Read-only checks matched 1,050 PC and DX340 lyric pairs on recording labels and duration. Of those, 809 PC copies contained more lines with text, including 215 that retained the existing main lines. Another 138 had the same words with timing changes, 62 had different text at the same count, 27 differed in formatting or empty pauses, and 14 were identical. There were 50,194 timed nonblank lines on the player and 57,221 on the PC in this subset. More lines can represent translations or editing. No comparison established complete words or acoustic alignment. The private HTML report separates these cases from missing files.

**Automated checks.** Remote 20 built locally. It was superseded before physical installation. For Remote 21, Flutter 3.41.4 resolved the locked dependencies offline and found no analysis issues. All 1,966 selected tests in 46 files passed. The 54 focused collection cases and the 509 reader and four presentation cases in the PowerShell runner overlap that suite. The Windows Swift checks ran 48 tests and parsed 28 files. No Apple device was exercised.

## Updated recording comparison, 28 December HKT

**Read-only, physical DX340 and Windows.** With the DX340 display off, the comparison inspected 851 eligible public FLAC headers twice, with 300 bounded follow-up reads of metadata. The first run stopped on a USB read error. A fresh run completed both passes and verified the unchanged player and phone state. No private downloads were used. The read-only comparison identified 24 alternate labels for matching audio, including 23 renamed tracks and one extra FLAC copy of a recording already accounted for. Four other titles failed the cross-check. The repeated copy changes the number of rows without evidence of a local file from 978 to **977**. It does not create an additional personal LRC.

**PC-only validation.** The new check for a complete quoted artist and title brought the base count to 1,641 of 1,691 LRCs. The remaining 50 had too little timed text (43), incomplete tags (3) or a filename mismatch (4). With 84 reversible tag spellings and the 24 extra names, all 1,749 entries passed the app importer in both source formats without installing the collection. The 607 distinct new files divide as follows.

| Phone import result for missing files | Count |
| --- | ---: |
| Matching recording with default preparation | 553 |
| Additional matching recording after public FLAC comparison | 23 |
| Short file requiring review | 25 |
| Incomplete tags | 3 |
| Filename conflict | 2 |
| Different precise duration | 1 |

All 576 automatic candidates and the extra copy depend on the source exposing matching metadata. The broader 601 figure above tests adjacent-file matching, which uses a different set of identifiers. The change does not put words on any device by itself.

**Simulated restart.** With synthetic text markers in place of the personal collection, the app matched 1,610 of the 3,066 inventory entries automatically using Mango-format fields and 1,616 using rounded Apple-format durations. The latter checks fallback after a player miss. Deliberate choices worked for all 17 test title overlaps in each format. This exercise used the shared Music inventory. No Apple Music download was examined or confirmed by this simulation.

## Offline emulators, Remote 21

Two Android 15 emulators ran with Bluetooth on and no default network. Remote used the release APK `4005b1313eaf621c306b51627d74c696dcd9d85869b8cdae84b2f1c09a1c4e66`. A separate emulator-only app generated the metadata, images and timed markers. Its first configuration incorrectly disabled the test library in the absence of a real listening service. After correcting only that fixture, the results below passed. No device permissions were changed. The test app was never installed on a physical device.

| View | Initial reference matches | After Remote restarted with no image, key or row position sent |
| --- | --- | --- |
| Playlists | 4 / 4 | 4 / 4 |
| Songs inside one playlist | 106 / 106 | 106 / 106 |
| Songs section | 106 / 106 | 106 / 106 |

The two lists used the same 106 artificial pictures in opposite order across 13 overlapping pages each. The lowest correlation with the expected picture was 0.95226. After swapping the first two rows in an unnumbered list, all four fully visible playlist songs and eight fully visible Songs rows showed placeholders. A newly supplied first-song image replaced the saved image. All eight visible rows then ranked first against their own reference.

With Lyrics held open, each simulated source advanced through five tracks. Track three had no file. In 32 Apple-format and 31 Mango-format screen samples, no current title appeared with another track's words or required an **Open current lyrics** tap. The third track displayed no markers, and highlighting resumed on the fourth and fifth. These are silent synthetic tests, separate from DX340 behavior, Apple Music library browsing, audio synchronization and iPhone verification.

## Remote 21 on Pixel 9a, 28 December HKT

The installed Remote 0.2.0 (21) SHA-256 was `4005b1313eaf621c306b51627d74c696dcd9d85869b8cdae84b2f1c09a1c4e66`. The pre-update bytes and original signer matched. The in-place upgrade from 19 subscribed to the same Companion after 1.9 seconds with no new pairing. The phone and player were USB powered. All requests were offline over Bluetooth. Internet radios remained enabled. Apple Music stayed paused at 33,185 of 253,031 ms throughout.

### Queues and the current song

* **Apple Music.** All 73 Pixel rows matched the ordered queue. Each expected image ranked first among 16 references, with a maximum mean absolute difference of 7.45 and a minimum gap of 14.305 to the next image. This tests every row in this queue. It does not test the full Apple Music Library.
* **Mango.** All 35 rows matched the shared album picture. For both apps the Player picture was the same in the two 270 × 270 crops before and after a Remote restart.
* **Existing personal file.** At 47,197 ms on Mango row 21 the phone showed 0:47 of 0:59. Four lines matched the local timed text before and after restart. With Lyrics open, Mango advanced to rows 22 and 23. All 31 checks were connected. All 29 stable captures matched the correct file. One transition capture showed the new title and five correct lines. The other showed **Checking current song…** with the old words and title cleared. There was no **Open current lyrics** prompt. One new song used a saved copy and the other issued one file request. The highlight advanced through nine and six distinct timestamps respectively.
* **Clock limitations.** During row 22 the raw position could stay at 261 ms. The phone showed an estimate. Pausing row 23 reported 36,205 ms, 0:36 on the Pixel, with the 33,577 ms cue highlighted. Mango returned to row 21 paused at 47,037 ms. That was 160 ms before this run's start and 1,089 ms before the original pause. Headphone audibility and actual cue alignment were not measured.
* **Unresolved personal file.** The current Apple Music single had no matching local lyrics before or after the restart. Find in Music was empty. No Apple Music screen or private storage was read. No internet lyric lookup was used.

### Controlled files on physical devices

With the same paused Apple Music song, a temporary 2,946-byte UTF-16LE test file showed marker 9 of 64. After saving it, the on-phone copy worked on restart without a second request to the DX340. Removing the test data restored the real miss. These were artificial time markers.

All six temporary collection tests passed through the Pixel file chooser, including restart and removal. Each test began without a collection for that source.

| Test | Observed result |
| --- | --- |
| Whole-second Apple Music duration | The player file was checked first even after choosing **Use phone first**. The phone used the unique rounded match only on a miss. |
| 2,048 entries, 7,141,585 bytes | The importer skipped three deliberate errors or duplicates. The final entry matched. **Use phone first** showed marker 9 before and after restart without requesting a lyric file from the DX340. |
| Other album, alternate artist spelling and title-only list | Each required an explicit recording choice. The title-only list showed two credits without revealing either text until selection. All three showed the chosen marker after an explicit selection again after restart. |
| Mango local file and phone collection for the same song | The default order returned four lines from the real local file. With phone priority, marker 12 was highlighted without a file request on both openings. Restoring player priority returned the real lines. |

**Missing artwork.** A test JPEG chosen on the Pixel appeared on one previously blank folder. The folder preview survived restart and all four directly contained WAVs showed that image. Two comparisons per image agreed. After removing the image, all five original icons returned. A second inventory check found all 4,585 original file paths and all 1,481 LRC digests unchanged. No personal lyric files were installed.

**Additional Windows checks.** All 53 Apple preparation and checkpoint tests passed locally. These check preparation scripts and sample data. They do not run Apple SDKs or verify physical Apple devices.

## Recording identity check, 28 December HKT

**Physical and read-only.** All 1,657 candidate recordings on the PC matched the sample rate, channels, bits per sample, frame count and audio signature for 1,658 public files on the DX340. The PC set contained 955 FLACs and 702 WAVs. The DX340 set contained 979 FLACs and 679 WAVs. FLAC checks used the checksum in STREAMINFO. PCM checks used the data chunk. File attributes were rechecked. The display stayed off and the paused sessions were unchanged. This checks recording identity, not lyrical accuracy, audio quality or actual playback of those files.

* 1,050 pairs already have an LRC on both devices. The 809 PC versions with more timed text remain separate. No existing file was replaced.
* 607 additional PC files cover 608 player entries, including one repeat recording. **977** of 3,066 FLAC or WAV rows still have no verified LRC in this inventory. No personal files were sent to either device.
* The additional search of public lyric locations outside shared Music on the DX340, including the mounted card, found no more matching files. Neither Apple Music private storage nor backups were searched. A local tag check on 1,834 PC audio files and nine CD rips found no standard embedded lyric field. None of the corresponding PC copies of the twelve blank WAVs had a picture tag.

## Remote 22 on Pixel 9a, 28 December HKT

**Installed in place.** Version 0.2.0 (22), APK SHA-256 `17a1eb678ef3981d1d0a87b739a090495a7437c675166ffd3c00ad94188c7118`. The old APK, original signer and candidate signer matched the expected records. The Bluetooth subscription returned after 1.9 seconds. Companion stayed on `279819a8`. Bluetooth carried all media requests, both devices were USB powered and internet radios stayed in their original state.

**Personal cover fix.** The test first reproduced missing pictures after a list regained its positions in Songs, Playlists, Albums and Artists. A second test caught an absent conflict record after restarting with only a personal file. Remote now keeps those checks and uses the original picture only for the verified view. Playlist headers and tracks are checked independently. A conflicting position, changed neighbor, new provider reference or different player cannot claim the previous file. The editor can replace or remove the original choice without creating a second copy.

**Local checks.** Flutter 3.41.4 resolved locked dependencies offline and reported no analysis issues. The 46 selected test files passed 1,997 checks including 141 focused cover cases. Volume tests were excluded. These cover cases use recorded data shapes and private test directories.

**Pixel and sleeping DX340.** Both Player images matched after restarting Remote. All 73 Apple Music rows matched the expected artwork from 16 distinct references. Each ranked first with a maximum mean absolute difference of 7.45 and a gap of at least 14.258 to the next reference. Mango showed all 35 rows with the album image. The Apple result covers the current queue, not the full Library. No Apple Music screen or private download was read.

**Mango lyrics.** The existing file matched four displayed lines at 0:47 / 0:59 before and after restarting. With Lyrics open, the app stayed connected in all 30 samples across rows 21 → 22 → 23. All 28 stable captures matched at least two lines for the current file. One boundary capture showed the new song with five matching lines. The second showed the new title while reading the next file. No prior words or manual reopen action appeared. One file was saved and the other came over Bluetooth. The two new songs showed nine and five distinct highlighted timestamps. The moving position was labeled estimated while Mango's raw value could stay at 233 or 231 ms. After pausing, Mango reported 36,429 ms and the Pixel showed 0:36 with the 33,577 ms cue. Playback returned to row 21 paused at 47,005 ms, 32 ms before this run's start and 1,121 ms before the initial pause. No audibility or acoustic sync claim.

**Apple Music lyrics.** The current single was paused at 33,185 ms. The real file was still absent before and after restart. Find in Music offered no matching recording. In a separate test Remote accepted 2,045 synthetic entries and skipped three deliberate errors or duplicates. The last valid entry selected marker 9. The default order issued one file check on each opening. Phone priority showed the same marker twice including after a restart without requesting a player file. USB debugging disconnected while restoring the previous priority. After reconnecting, the first scripted check stopped because the dialog obscured the Setup tab. A second check verified the same test collection and player priority, repeated the file check, removed the fixture and confirmed the original miss. No user collection was replaced.

### Remote 22 Music folders with the player asleep

**Verified, physical devices.** In 506 Pixel captures, all 159 directories and 3,250 rows were observed while the player was asleep. One borderline score and four controls were repeated twice against 119 reference pictures. Each repeat ranked the expected image first. The Pixel showed 3,054 pictures among 3,066 playable recordings, 26 for 26 preview-only M4As, and 154 for 158 folders. The 12 blank WAVs and four folders showed icons. All 1,481 lyric badges were present. The link was active at the end. The original 4,585 public Music paths and 1,481 lyric file digests were unchanged. This was a USB-powered check with network radios left as found.

### Remote 22 on two offline Android 15 emulators

The same release APK connected to a synthetic Bluetooth host with no network on either emulator. The host supplied generated song labels and no images or references. A manually selected three-color JPEG stayed on the first playlist tile and the first Songs row when positions returned after restarting Remote. The neighboring row never showed the test colors. Changing another row’s credit hid the picture. Returning to the original view restored it. Conflicting numbered visits blocked reuse from an unnumbered view even after the original positions returned.

One earlier Songs check initially appeared to lose an image. The host log showed that the list had already received conflicting positions during the playlist test. The new numbered choice worked only for that position. The unnumbered row could neither show nor edit it. Repeating the test from a fresh emulator snapshot, starting with no positions, verified the intended sequence. This was a simulation of missing Apple Music list images. The DX340’s Apple Music interface stayed closed.

## Remote 23 preparation and offline queue tests, 28 December HKT

**Phone updates.** A verified current Queue row can keep its Player picture on this phone. Other blank playable queue rows accept a local file. Real row thumbnails and references take priority. The same explicit save is available for a confirmed temporary song image in an Apple Music playlist or Songs. A similar title alone never identifies the row.

[Update a lyric collection](../offline-lyric-collection.md#add-songs-or-improve-the-timing-later) without removing it. Review additions separately from modified entries. The initial file and a combined collection must meet size and count limits. A cancelled or stale review leaves the original in place. Missing entries in the incoming file are retained. Individual saved versions and the chosen file priority stay separate.

**Windows checks.** Flutter 3.41.4 resolved locked dependencies offline. The first selected regression run had two failures in the setup help. After the text and expectations were brought into agreement, analysis was clean and all 2,005 selected tests in 46 files passed. No physical volume control was tested. The release APK built with `flutter build apk --release --no-pub`.

**Focused reruns.** The Windows helper `scripts/test-phone-lyrics.ps1` passed 521 reader, timing and collection checks plus four presentation checks. These overlap the selected suite. Python ran 87 checks comprising 53 for Apple test preparation and checkpoints, 17 for collection preparation and 17 for comparing public FLAC metadata. Apple SDKs and physical Apple equipment were outside these checks.

**Local marker test.** Since the earlier comparison, 39 PC files with a corresponding player LRC and 14 with no existing player LRC changed. A Windows rehearsal used local recording labels with artificial words. For each source format, the test imported 1,725 entries, added 24 aliases, kept 55 changed entries initially and then updated them separately. Alternate labels can identify the same recording. Two fresh reads of all 1,749 entries in both source formats produced 6,996 correct marker lookups. Stale updates were rejected. The selected priority survived. No personal collection was copied to a device.

**Offline simulation.** Two Android 15 emulators used Bluetooth and had no default network. At first, the test host omitted the queue cover capability. The app correctly hid editing until the fixture advertised support. The production phone APK then displayed six synthetic queue rows for each source. On each source a temporary Player picture was explicitly saved for one row and a generated JPEG was selected for another. The positions of these choices differed across the two queues. In 11 frames covering 66 row observations, the expected pictures remained on their own rows after a track change and phone restart. A return to Mango kept the Mango choices. Removing them restored the original placeholders. All four choices and the generated file were removed. No real Apple Music screen, iPhone, Watch or audio output was used for this check.

**Offline lyric transitions.** The release APK followed the artificial Mango and Apple Music queues through five tracks each. The third had no file. In 32 Mango samples and 31 Apple samples, no screen had another track's marker or a reopen prompt, and highlighting resumed on the fourth recording. The phone emulator disappeared twice before recording the first Apple sample. Both attempts are separate from the completed test. After restarting that emulator with Vulkan disabled and 2 GiB of RAM, the Apple sequence completed. The physical Pixel and DX340 remained connected during those emulator interruptions.

**Apple Music list simulation.** With Bluetooth on and no default network, the same release APK displayed four playlist tiles, 106 rows of one playlist and 106 Songs rows. The two lists shared songs. These were 216 positions, not 216 different songs. A fresh phone process then repeated all three views. In the second pass the synthetic player supplied no image data or cover keys. All 216 positions matched the intended reference on each pass. The lowest image correlation after restart was 0.95933 against a bank of 111 generated references. The two long views each covered pages 0 through 12. Both emulators were shut down afterward. Real Apple Music library coverage remains unmeasured.

### Personal files checked again, 28 December HKT

**Windows and DX340, read-only.** The player still had 1,481 files with their original digests. Comparing the 1,050 pairs after PC edits found 50,194 nonblank timed lines on the player and 57,228 on this PC. Of those pairs, 809 had more lines on the PC, 138 differed only in timing, 66 differed in words at the same line count, 25 had formatting or rest differences and 12 matched byte for byte. More lines alone cannot establish the correct version. These results supersede the previous PC line counts.

**Local checks.** All 607 additional PC files passed a fresh Kotlin decode, Dart timed parse and saved-copy round trip. The largest was 25,822 bytes. The simulation with the latest local labels reproduced the 1,610 Mango-format and 1,616 Apple-format automatic marker matches for the 3,066 public entries. It does not count actual Apple Music songs. The checked personal files remain on their original devices.

## Remote 23 on Pixel 9a, 28 December HKT

**In-place update.** Remote 0.2.0 (23), release APK SHA-256 `6eb10ec64b756b45943a0f1f4838a78cd0a2c253ee266d87545f4feb9872eaf5`. The installed, original and replacement signers matched. The installed APK digest was verified. The subscription returned after 1.9 seconds with no observed change to the paused media sessions, controller state or screen sleep. The DX340 Companion remained on `279819a8`. A separate obsolete test helper tried to read debug asset counts after the installation checks. The installed Companion does not implement that diagnostic. It returned no counts. A fresh check of both devices confirmed the same installation and one active subscription. No second installation was made.

**Covers and current lyrics.** The first queue script stopped before sampling because its Windows Bluetooth module was outside the active Python environment. Including the project’s local Bluetooth packages resolved the import. Over Bluetooth the Pixel showed 73 Apple Music rows in ten captures. All 73 matched the correct image from 16 references, with a maximum mean absolute difference of 7.45 and a minimum gap of 14.23 to the next picture. All 35 Mango rows in five captures matched their one album picture, with minimum correlation 0.8005. In both queues one row was marked current and every row was enabled. No row with a supplied image offered personal editing. Both 270-pixel Player images matched before and after restart.

The paused Apple Music single still had no matching file at 33,185 ms. Each opening requested a local file once. Find in Music offered no matching recording. The paused Mango song showed four matching lines and 0:47 / 0:59 before and after restart. No Apple Music library view was opened for these tests.

**Natural Mango changes.** The Pixel stayed connected in 31 of 31 samples through queue rows 21 → 22 → 23. All 29 stable captures had at least two matching lines. Both transition samples had the new title. The first already showed five new lines and the second was waiting for its file. There were no previous lyrics on either boundary and no request to reopen the reader. One new file request was sent across the two changes. The phone showed nine and five distinct highlighted times in the two new recordings.

The elapsed time was marked as estimated. The last reported positions available to the reader stayed at 176 ms and 145 ms while its estimates advanced from 3 through 113 seconds and 3 through 36 seconds respectively. After pausing on row 23, the player reported 37,454 ms, and the phone showed 0:37 with a 37,061 ms cue. Playback returned to row 21 at 46,845 ms, paused 160 ms before this run's start and 1,281 ms before the original pause. Apple Music stayed paused at 33,185 ms. The player display stayed off. This verifies displayed progress and timed highlights. It does not establish exact synchronization to the audio.

### Updating offline files on the Pixel

**Physical Bluetooth link, synthetic lyrics.** An initial test script stopped at import due to a local variable name collision before opening a collection. After correcting the test helper, each source began with no collection on the Pixel. Temporary files went through the Android document picker. No personal lyrics were copied. Both source sessions stayed paused and the DX340 display stayed off.

| Check | Apple Music | Mango |
| --- | --- | --- |
| Initial import | 2,045 of 2,048 entries, 7,141,585 bytes | 3 of 6 entries, 1,811 bytes |
| Default priority, including restart | One file check per opening, then marker 9 | One file check per opening, four matching lines from the player |
| Phone priority, including restart | Marker 9 without requesting a player file | Marker 12 without requesting a player file |
| Additions and changes | **Add new only** kept marker 9 and added one recording. **Update changed** replaced the marker. The revised marker 9 returned after restart. | **Add and update** added one, replaced one and returned the revised marker 12 after restart. |
| Restore player priority | One file check followed by the revised marker | The original player lyrics returned |
| Cleanup | Removed test data and verified the original miss | Removed test data and verified the original session |

The three deliberate errors or duplicate entries were skipped in every import and update. No online service was used. The test covers the same paused source recordings on the two devices. It does not establish availability of actual Apple Music lyrics.

**Personal cover on the Pixel.** The test started with one real folder missing a cover and four WAV songs with no images. A generated JPEG selected in the document picker appeared on the folder with correlation 0.9779 to the reference. The same picture remained after a phone process restart. All four children inherited the image with minimum correlation 0.9604. The picture was removed and the five original icons returned. No synthetic picture is counted as a supplied album cover. The test file was removed. All 4,585 original Music paths and all 1,481 LRC contents still matched.

**Individual offline version on the Pixel.** For a controlled check of the paused Apple Music track, the original local lookup had no match. The phone imported two test entries with different artist credits under the same title. It offered both without displaying either set of words until the test chose one. Marker 9 was highlighted among 13 displayed lines. After **Save offline**, the same exact marker returned after a phone process restart. Removing the test collection and restarting the phone app again left the individual choice intact. Each restart showed only `HELLO` and `AUTHORIZE` with no file request. Removing the specific individual test copy restored the original missing result. Both media sessions were unchanged and the player stayed asleep. This checks persistence and deliberate selection, not the real song's words.

### Remote 23 Music folders

**Verified on the Pixel with the DX340 asleep.** The complete pass used 503 screen captures in 159 directories. Every row in the observed Music tree was inspected on the Pixel. There were 1,481 lyric availability hints on the 3,066 playable rows. A hint is separate from opening and verifying the file.

| Pixel Music rows | Actual pictures | Blank icons |
| --- | ---: | ---: |
| Playable local files | 3,054 | 12 |
| Preview-only M4A files | 26 | 0 |
| Folders | 154 | 4 |
| Total | 3,234 | 16 |

One folder picture in the first pass was borderline at correlation 0.9131. Two fresh captures ranked the intended picture first among 119 distinct images. Its mean absolute channel difference was 0.96 on a 0–255 scale. The next closest was 30.891. Four nearby controls also passed in both captures. All 76 power samples in the repeat showed the screen asleep. The scan covered **Music** on Remote 23, separately from both source queues and the Apple Music library.

## Matching additional recordings, 28 December HKT

**Windows and physical DX340, read-only.** A second pass over 851 eligible public FLAC headers used 1,702 header reads and 556 follow-up metadata reads. The scan rechecked listings and file attributes. The display stayed off and both sessions stayed paused. The comparison found eight more PC recordings with existing lyrics on the player. Six lengths differed only in rounding and two names conflicted. This brings the ordinary comparison to 1,665 PC recordings for 1,666 player rows. Of the 1,058 pairs that already have two files, 816 had more timed lines on the PC, 139 differed only in timing, 66 differed in text at the same line count, 25 had formatting or rest differences and 12 were identical. The PC had 57,728 nonempty lines in these pairs and the player had 50,650. A longer file is not necessarily more accurate. No files were replaced.

**Concert boundaries.** The optional [concert check](../offline-lyric-collection.md#optional-check-for-small-differences-between-concert-tracks) compared another 26 PC recordings. For 25 it reproduced the entire public FLAC audio checksum with bounded reads of neighboring tracks at 48 kHz. Nineteen started at the same frame, five started 48 frames later and one started 96 frames earlier. The remaining recording failed to match despite a similar length and name. Its text was excluded. One matched file had only two timed lines and requires individual review.

| Availability for the 3,066 local playable rows | Rows |
| --- | ---: |
| LRC already on the DX340 | 1,481 |
| Additional PC files with an automatic phone match against the observed local labels | 600 |
| Additional PC files that need review before phone use | 33 |
| No verified matching LRC in the inspected locations | 952 |

The 633 additional rows represent 632 different PC files and one repeated recording. Of the 600 candidates, 552 match directly, 24 need verified alternate FLAC labels and 24 need the optional concert check. The 33 other rows have short files (26), a repeated phrase (1), incomplete labels (3), filename conflicts (2) or a millisecond discrepancy (1). The repeated phrase originally passed the line-count test because it had 18 timestamps. Repeated text now requires individual review. Every candidate passed local Kotlin decoding, a timed Dart parse and a saved-copy round trip. The largest input was 25,822 bytes.

**Unresolved local files.** The other 952 recordings include 891 FLAC and 61 WAV files without a standard lyrics tag. A separate bounded check of the 61 WAVs and seven FLACs with additional metadata found no timed text in their comment fields. None of the nine JPEGs next to music on this PC belongs to the 12 unpictured WAVs. None of these observations establishes what Apple Music keeps in its private downloads.

**Local preparation and simulation.** A dry run of `scripts/prepare_offline_lyrics.py` accepted 1,640 of 1,691 LRC files with 84 additional WAV spellings, 24 verified FLAC labels and 24 concert labels. The app's parser accepted all 1,772 entries in 6,125,588 bytes in both source formats. No personal collection was written. Replaying artificial timed markers for the local inventory found 1,633 automatic matches using Mango rules and 1,639 using Apple rules. These overlap the 1,481 existing files. The difference comes from the Apple whole-second rule. This is a simulation against the **local** library. It does not measure Apple Music's downloads.

* A separate Kotlin replay of adjacent files returned 1,470 of the 1,481 existing files for either source. Given the 600 candidates, it matched 599 for either source. With all 633 rows, including files that need review, it matched 627. Neither run returned another recording. No candidate was copied to a device.
* The collection update rehearsal started from 1,724 entries, added 48, retained 55 changed entries and then updated those 55 explicitly. Each format passed 3,544 marker comparisons, retained its priority and rejected a stale update.
* The paused Apple Music single still had no matching personal lyrics. A concert take ran 14,069 ms longer. The queue's 72 distinct titles overlapped 84 local rows at 17 titles. Thirteen of the titles had multiple possibilities. The app does not open any of them by name alone.

## Remote 24, 28 December HKT

**Phone changes.** In a missing-file view check the album and exact duration, then use **Import lyric collection** or **Add to collection**. The current recording can load locally after confirmation without a second request to the player. [Preparing an LRC folder](../offline-lyric-collection.md#prepare-lyrics-without-a-matching-audio-file) supports files with explicit artist, title, album and length even without companion audio files. [Keep cover](../connection-guide.md#browse-once-reuse-covers-offline) and local images now work directly in Player. The personal thumbnail stays with that recording and music app on one phone. It cannot supply a queue or library row.

**Local verification.** Flutter 3.41.4 analysis passed. The release run passed 2,045 selected tests in 47 files. `scripts/test-phone-lyrics.ps1` repeated 541 related tests and four iPhone presentation checks. The Windows Python run passed 137 checks covering local preparation, comparison, checkpoint and Apple testing tools. Volume tests were excluded. The first new Flutter cover test stalled when it waited for file writes without pumping widget frames. After correcting the test, both platforms completed. The first emulator run also exposed a genuine issue. A valid file binding could arrive without a live position. After two failing regression tests, the app accepts that binding for pictures when no clock is provided. A malformed clock or unrelated panel identifier still fails. The release was rebuilt and its signer checked again before use.

### Offline Android 15 emulators

**Verified simulation.** Two headless emulators used Bluetooth with Wi-Fi off and no active default network. The phone used release APK `7ab0ab93` and the other emulator ran a test-only Companion with generated tracks and images. The first picker automation also matched the Preview button. Restricting it to the exact filename allowed selection. Another test expected the enlarged provider picture to close after saving. It remains open on the same image, so the corrected test verified **Manage cover** and closed it before comparing crops.

For both sources, generated JPEGs chosen for the same title stayed separate through a phone process restart. Changing songs cleared the image, returning restored it and the reader header matched. Removing the test copies restored the blank sleeve. Saving a provider picture and subsequently withholding it from the test source restored the small preview on that recording only. The mean absolute channel difference on the inner crop was below 1 on the 0–255 scale. The original returned unchanged when available. Both generated files and test choices were removed.

| Five-song automatic reader test | Apple format | Mango format |
| --- | ---: | ---: |
| Visible samples | 29 | 31 |
| Correct recording markers visible | 20 | 24 |
| Timed marker selected | 18 | 22 |
| Missing-file song with preceding words cleared | 9 | 7 |
| Wrong recording or manual reopen prompt | 0 | 0 |

Each run traversed four transitions without a reopen tap. In each run, two captures spanning a projected track end had words but no selected line. The 12,432 ms paused check highlighted the 12,000 ms cue, and moving to the empty third track removed the previous track's markers. Results cover sampled UI states, not continuous observation or physical Apple hardware.

### Pixel 9a and sleeping DX340

**Verified on the devices.** The three signer checks agreed before the Pixel update. The installed Remote 0.2.0 (24) matched release APK SHA-256 `7ab0ab93ba2678c8b5fb43cc0f1d9e43f7b52546bea3d21c014a487e32728300`. The Pixel subscription returned 1.9 seconds after launch. Companion remained `279819a8`. Wi-Fi and mobile data settings were unchanged. The player stayed asleep. No online lyric lookup, automatic Apple Music screen read or volume command was used. USB provided power and test access.

| Check on Remote 24 | Observed on the Pixel |
| --- | --- |
| Apple Music queue | 73/73 images in ten captures. Each matched its expected image best among 16 distinct references. The largest mean absolute channel difference was 7.45 and the smallest gap to the next reference was 14.263. |
| Mango queue | 35/35 images across five captures matched their shared album cover. Lowest correlation 0.8005. |
| Player images | Both 270 × 270 crops were identical before and after Remote restarted. |
| Keep cover | Each source had no earlier personal choice on the tested recording. The Pixel saved a preview from Player, showed **Your cover** after a restart and still displayed the provider picture. Removing the test choice restored **Keep this cover?**. No commands were queued by saving or removing. |
| Music folder | A generated JPEG was selected for an actual blank folder, with sharing enabled for uncovered songs inside. After restart, the folder and all four WAVs matched the test image in two captures apiece. Lowest child correlation 0.9604. Removing it restored five ordinary icons. |
| Personal lyric files | The current Apple Music single had no match at 33,185 ms. The paused Mango recording had four matching visible lines at 46,845 ms. Both results survived a process restart. |

A queue test guard still expected the prior test's identifier and stopped before sampling. Updating the guard to require this run's identifier allowed the observations above. These are current queues. The earlier full Music survey is separately labeled Remote 23. Neither is an inspection of the full Apple Music library.

**Natural Mango playback with Lyrics left open.** All 31 link checks were connected. Of 29 stable observations, 28 had at least two correct lines and one was still loading. Neither of the two transition samples had the previous words. The first showed five matching new lines and the second cleared the reader while checking the song. No tap to reopen was needed. The middle song used its existing saved copy. The last song needed one new local file request. At the sampled 0:05 it still showed **Reading**. At 0:10 it showed ten matching lines. This is an observation window and does not measure the completion instant.

On rows 22 and 23 the raw times stayed at 141 and 181 ms in the stable samples. The displayed estimates advanced from 8 to 113 seconds and from 5 to 35 seconds. The reader showed nine and five distinct matching highlights. At pause the player reported 36,397 ms, the Pixel showed 0:36 and the 33,577 ms line was selected. Playback returned to row 21 paused at 46,717 ms, 128 ms earlier than at the start of this run. Apple Music stayed paused. This verifies the display and source states. Actual headphone output and exact acoustic timing were not measured.

**Controlled standalone imports.** Each test used six generated LRC files. Two conflicting entries and one missing duration were excluded. The phone accepted the three remaining entries including an alternate album and another artist. For Apple Music, importing from the empty Lyrics screen showed cue 9 for the 4:13.031 recording immediately with zero additional lyric requests. For Mango the default order kept the real file in Music and four matching lines. After restart both outcomes repeated. **Use phone first** then showed the intended cue 9 for Apple Music and 12 for Mango, with zero lyric requests before or after another restart. Restoring **Use player first** recovered the previous results. After removing both test collections the real Apple Music miss returned. Generated inputs and temporary choices were removed. No personal collection was transferred.

The final comparisons checked 4,585 public Music files, including 1,481 unchanged lyric hashes. The Android thumbnail database identifier was excluded. Both media sessions, link and sampled app settings matched their restored state.

## Remote 25, 28 December HKT

**Installed and verified on Android.** Pixel 9a, Android 17, Remote 0.2.0 (25) release SHA-256 `49b0ce7669322fbcf15252e033bd114304ef61dc3508eaa8c85e1993d45e5a11`. The trusted original, installed and replacement signers matched before the in-place update. The installed APK matched the build. The DX340, Android 13, kept Companion `279819a8` from the first table, Mango Player 4.1.37 and Apple Music 7.1.0. The Remote subscribed again in 1.9 seconds. Both devices had an active default network. Bluetooth carried control and lyric requests. USB supplied power and ADB observations. No volume test, change to connectivity, online lyric lookup, automatic Apple Music UI read or change to storage, approval or pairing was used.

### What the Pixel showed

| Test | Observed result |
| --- | --- |
| Apple Music queue | 73 of 73 pictures matched across 10 captures. Each crop was closest to its expected image among 16 references. |
| Mango queue | 35 of 35 matched across five captures. All 35 use one album cover. |
| Player view | Both sources had identical 270 × 270 picture crops before and after restarting the Remote. |
| Paused Mango | Four lines matched the real local file at 46,717 ms, including after restart. |
| Paused Apple Music | No matching personal lyrics for the single at 33,185 of 253,031 ms. The concert version is 14,069 ms longer and was excluded. |

Each queue had one current row. All rows were enabled. The checks compared rendered images and source identity on the phone. These counts apply to the current queues. The [full Music survey](#remote-23-on-pixel-9a-28-december-hkt) used Remote 23. It verified 3,054 of 3,066 playable pictures and 154 of 158 folder pictures. The 12 unpictured WAVs in four folders still need a source image. A personal picture can be [applied to the blank songs in a folder](../connection-guide.md#browse-once-reuse-covers-offline). The complete Apple Music library and every Apple download remain unverified.

**Natural playback.** With Lyrics open, Mango progressed from row 21 to 22 to 23. All 31 link observations were connected. All 30 stable samples contained the matching title, artist and at least two matching lines. No sample contained words from another track. No tap was needed. The first sample on the middle recording showed five correct saved lines at 0:04. At the next boundary the phone showed **Reading** at 0:03 with the previous words cleared. By the sample at 0:08 it showed ten correct lines. There was one automatic lyric request. These samples bound the wait and do not measure the exact load time.

Mango’s raw reports stayed at 102 and 134 ms on the two new recordings. The Pixel labeled its times as estimates. The stable samples advanced from 0:04 to 1:54 and 0:08 to 0:37, with nine and five distinct highlighted times. At pause Mango reported 38,446 ms and the Pixel showed 0:38 with the 37,061 ms line selected. Playback was restored to row 21 paused at 46,685 ms (-32 ms from the start of this test). Apple Music stayed paused. The Remote returned to Apple Music. The DX340 display stayed off. No independent listening or acoustic timing measurement was made.

### Comparing lyric copies

The [comparison control](../offline-lyric-collection.md#compare-two-copies-of-one-song) previews an exact imported recording beside the current Music file or a matching personal save. It shows timed line counts, timing and translation details. **Original** returns to the previous copy. Saving or replacing a choice is separate from previewing. Ambiguous titles, incomplete identity, old sessions, other recordings and unsupported sources cannot silently replace the active lyrics.

**Controlled physical imports.** Only generated test cues were imported. For each source the Windows tool screened six inputs, excluded two conflicts and one missing duration, and the Pixel accepted three. Under the default order the existing Mango file remained first. Apple Music opened the exact generated cue 9 from the empty reader without a further lyric request. With **Use phone first**, Mango opened cue 12 and Apple Music cue 9. The same results held after restarting. Both tests restored the original preference and results and removed the test files.

* Mango showed 13 timed player lines versus 15 generated phone lines. All three previews selected cue 12. Returning to the original showed four matching lines every time with zero other matches and no Bluetooth requests during comparison.
* Apple Music presented two test choices for manual review. A saved choice survived restart. The comparison then showed 78 saved lines and 64 lines from a new exact import. Previewing cue 9 and returning to the saved choice took no Bluetooth requests. The saved copy remained after removing the collection and restarting, with 13 visible test lines and no wrong cues. Removing the saved test choice restored the original missing-file state. This proves local handling of supplied text. The single still needs a matching file.

**File integrity and availability.** The final inventory matched all 4,585 shared Music files and the checksums of all 1,481 existing LRCs. The device and session comparison found only the reported position difference. No personal lyric files were transferred. A read-only recheck of 1,009 FLAC, 799 WAV and 26 M4A files on the PC found no standard embedded lyrics or timed lyrics in 328 comment values. The [recording comparison](#matching-additional-recordings-28-december-hkt) remains a dry run. Of the 1,481 existing files, local replay matched 1,470 for either source. The other 11 need review for absent or conflicting details. All 3,066 report rows were reconciled by filename, file presence, cover and matching status. The private report passed 41 checks at each of two rendered widths (1,284 and 484 CSS pixels), including all 32 filters, six shortcuts, search and clearing no results. No filenames or media from that report are in the repository.

### WAV files with missing tags

**Software replay on Windows, 14:16 HKT.** The 11 existing files missed by the unbound lookup break down as follows.

* Nine have an untagged WAV beside the LRC. Using the recorded paths, lengths and neighboring names, the compiled Kotlin matcher resolved 27 of 27 simulated, confirmed Mango selections. The three possible player title formats were the filename, stem and stem without a track number. The shared Android and iPhone widget tests also followed a fresh, confirmed Mango file without an artist tag. They rejected reused handles and did not make a permanent save for that incomplete identity.
* The other two names conflict with their embedded titles. The simulation refused both direct bindings. Inspect the actual recording and timing before choosing a version. A title alone must never decide between them.

Three additional untagged WAVs have a candidate on the PC but no corresponding file on the DX340. All six simulated title variants failed the final neighbor check as expected. Across these 12 WAVs the 33 title cases rejected 165 separate controls covering a changed file, absent LRC, different duration, unrelated song and expired selection. This does not establish which titles Mango will actually report during playback.

**On the phone**, go to **Player → Music folders**, choose the exact WAV and open **Lyrics**. [Reading untagged files](../connection-guide.md#read-lyrics-on-the-phone) depends on Mango confirming that file while it plays. This route applies only to Mango. The physical queue was left intact during this replay. The nine WAVs remain separate from the 1,470 matches by metadata and the 600 potential PC imports.

### Local checks and interrupted attempts

* Flutter 3.41.4 passed analysis, 2,057 selected tests across 47 files and a release APK build. The 98 collection checks include both phone layouts, competing sources and late replies. The Windows script `scripts/test-phone-lyrics.ps1` repeated 553 related checks and four iPhone presentation checks. These overlap the larger run. Volume tests were excluded. There was no new signed Apple device run, store upload or CI result.
* The first comparison cases failed before implementation. A missing icon reference and an analyzer issue were corrected. The focused tests, analysis and wider suite then passed.
* A retired diagnostics counter expected a JSON response after the successful update and failed. A later installed-APK hash observation exceeded a 16-second ADB timeout. A separate read with a longer timeout verified the installed hash and the cold-start checks. Neither interruption required another installation.
* A previous file-list transport stopped before its content checks finished. Computing the file digests on the DX340 passed independently before and after the test. An import guard saw a different selected source left by queue inspection and stopped before import. Restoring the original source on the phone cleared the difference and both import tests then passed.

## Remaining checks

* Keep a true missing file distinct from a wrong match or failed transport. Add only owner-approved matching files. Recheck both sources after restarting and leave existing files untouched.
* On a Mac, sign and test the shared iPhone build 25 and Watch build 13 with the paired devices. Verify natural rollover, exact saved version after restarting, Send to Apple Watch, stale timing and artwork with radios offline. The older installed Apple builds have not verified these changes.
* Strict offline field work, accessory changes, walking and range, battery, calls and unplugged sleep remain separate. Keep earlier evidence and interruptions. No permission or network change was made to turn these desk results into field results.
