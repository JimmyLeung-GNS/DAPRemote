# Checking artwork in Apple Music Downloads

The owner approved a foreground sync in Library, direct updates for Recover.Me and Companion as needed, and a check of the downloaded lists on the DX340. Keep the phone’s own sync behind its confirmation, even during a device test. Do not change volume, start music, enable permissions, run online searches or send files to a store. The separate Pixel and Watch installations are outside this change.

## What the phone does

* **Library → Apple Music → Sync all artwork → Sync** begins one Bluetooth pass. The phone keeps its screen on during that foreground pass. Leaving Library, backgrounding the app, changing source, losing authorization or pressing **Stop** ends the request for more pages.
* Check Playlists forward, then use earlier numbered pages when they can expose more covers. Open missing playlist headers through fresh, unique, numbered folder matches. Check Songs, then playlist tracks, Albums and Artists. A number in **Checked** means a row in that list. Tracks can appear on multiple lists. The separate saved-picture count in Setup counts distinct files.
* In Songs the two scroll directions can expose different rows at the same edge of the screen. Check the source, session, collection, requested page, scroll control and ordered numbered identities. A newly visible row can only join the artwork index between matching positions. Keep each such viewport separate from the forward playback list. The normal controls still require a live page. Returned data never causes a song tap.
* Some playlist track lists expose positions only on the first page. For those, use the existing display slots only when the entire forward list has a numbered start, verified overlaps and unique track identities. The returning window must move toward the top, overlap the current window and match a contiguous sequence of at least two identities in the same playlist. Only fill missing slots with validated image bytes. A duplicate, an incomplete chain or a different playlist cannot authorize this recovery.
* Try the local filter under Downloaded → Songs for eligible remaining gaps. A result needs the original verified slot, a unique title and artist in the numbered songs, the matching source key, a complete unambiguous result and verified picture bytes. No global search, network artwork service or inference from a similar title.
* A pending page may finish after **Stop**. Resuming is a fresh confirmation. Reuse progress within a still-live list when verified, otherwise check the unfinished list again. For a resumed playlist pass verify the full order before using the saved index. **Start over** keeps previously saved pictures. The small progress file contains counts, hashes, phase and index. It contains no titles, search terms, identifiers usable for playback or permission to run. Clearing the cover cache clears the progress file.
* Keep the existing targeted options for a short check. The [connection guide](../connection-guide.md#sync-all-artwork-on-this-phone) describes both approaches.

## Physical baseline

The [Windows cover audit](2026-12-29-apple-cover-audit.md) measured Pixel rows on screen. These Mac measurements are separate. A player page, a saved JPEG, a phone row association and an on-screen image are different evidence.

**Verified before updates.** Recover.Me on iOS 27.4 had Remote 0.2.0 (30). The private Library directory held 129 valid JPEG files, 123 distinct images and 107 valid saved links. Its approved player matched the cached Player image. The Player directory held 21 pictures. The offline lyrics directory held one entry. Matching against the DX340’s numbered list yielded 70 matching playlist tiles, two additional larger playlist pictures and 36 gaps across 108 rows. In the numbered Songs list, five of the 4,328 positions had exact links before the sync. That last number measures stored coverage of this list only.

**Verified source on the DX340.** Android 13, Companion 0.1.0 (`ac4f63fa5b0d…`), Apple Music 7.1.0 (1635) and Mango 4.1.37. The approved USB diagnostic used Companion’s public Downloaded page reader with artwork enabled and no playback operations. It checked player state periodically and yielded for a connected remote. The Mac retained counts and hashed row and image identities in ignored artifacts. Empty slots are not proof of missing music. Neither a cover nor this test proves a downloaded recording is playable.

| Source list | First pass | Return pass | Combined |
| --- | --- | --- | --- |
| Playlists | 70 of 108 in 15 pages | 24 more in 14 pages | 94 of 108, 14 gaps |
| Songs, original positions | 2,800 of 4,328 in 449 pages | 1,528 additional original positions in 448 pages | 4,328 of 4,328 original slots with preview references |

The original 449 pages had 37 gaps in the numbering between the first and last track. The return trip exposed 11 positions between verified rows and omitted 17 of the original positions. There were 4,311 shared, 4,322 on the return trip and **4,339 distinct numbered positions** across both directions. Every repeated position agreed on the scoped row key. All 448 return pages passed the checks on page order, numbered anchors and scroll direction. The complete Songs pass took about 44 minutes over USB, including diagnostic overhead. Bluetooth timing can differ.

There were 2,129 distinct Songs preview hashes. **Artwork quality remains a separate question.** Twenty positions without an available action or artist credit shared one image, including 17 on the forward list. The previous Pixel audit identified a repeated music-note graphic in this group. Count a supplied preview separately from a verified album cover. This pass checked the digest of supplied bytes and did not inspect every image visually. It provides no inventory of private downloads.

**Later readback, still build 30.** At 20:53 HKT the phone held 158 distinct Library pictures in 164 verified JPEG files, with 168 saved associations. The repeat comparison found 82 of 108 playlist associations with available images, ten more than at the initial check. No previously matched playlist picture changed or disappeared. Five of 4,339 Songs positions had matching bytes. Use this newer baseline when measuring the update. These gains occurred before installing build 31.

## Playlist headers on the DX340

**Measured.** For the 14 playlists with no tile on either pass, reopen Playlists, follow verified pages to a matching numbered, non-playable folder and check the larger picture above its tracks. With Companion `e7ee7b00f774…`, seven supplied a valid JPEG and digest. This brought the source total to 101 of 108. Repeating the seven misses and a known success showed two layouts on the same 1,080 × 2,160 device.

| Apple Music 7.1.0 header bounds | Title bounds | Observation |
| --- | --- | --- |
| 0,210–1080,1382 | 42,977–1038,1043 | A previously supported header supplied its picture |
| 0,210–1080,1394 | 42,977–1038,1055 | All seven misses used this taller title |

The changed height was below the image. Require either exact pair, the correct package, view hierarchy and title, and an unobstructed interior at 196,243–884,931. The accepted crop has the same size on both layouts. Reject mixed bounds, shifted text, unknown sizes, blocked areas and overlapping descendants. No additional permission, crop of an account name or guessed playlist cover is needed.

**Verified with the second package on the DX340.** All seven previously rejected headers supplied a JPEG matching its digest. The diagnostic opened each folder from a fresh list using the saved position and source identity and returned to the first Playlists page afterward. The combined source checks now account for **108 of 108 distinct playlist slots** (94 list tiles, seven previously supported headers and seven taller headers). These were separate passes over the same player with the phone disconnected. A new phone does not receive any of these pictures until it reads them over Bluetooth.

## Inside a playlist

**Verified on the player.** The playlist at ordinal 82 of this Mac pass exposed 116 track identities. Only its first five tracks supplied positions. The initial diagnostic stopped on the unnumbered second page. The next pass counted JPEG payloads, which undercounted pictures when multiple rows referenced the same JPEG. Repeated the read with each reference checked against the SHA-256 digest of an actual JPEG on the same page. The result was 85 rows with pictures on the forward pass and another 29 on the return pass. **114 of 116** could receive previews. Ordinals 29 and 82 within this list had no picture on either pass. This counts one current playlist, independent of the earlier Pixel test. It does not establish coverage of the other 107 playlist interiors.

**Partial samples only.** Six forward pages and five return pages in each of Albums and Artists gave 18 of 28 and 40 of 60 numbered rows with pictures respectively. The return path exposed the same pictures on those two lists. The phone checks both lists in the forward direction. A thumbnail hidden under the mini-player or another control can remain missing.

## Checks and deployment

**Local Android checks passed.** The existing Companion search fix allows the local filter to become eligible again after a clipped Downloads row. The Mac build passed debug assembly, release vital lint and 241 selected Apple-related tests across the source adapters (108) and host (133). The candidate signed APK `e7ee7b00f774…` matched the installed package and original certificate, with identical declared permissions and features and no internet permission. An APK check is separate from installation and physical Bluetooth testing.

**Verified Android in-place update.** At 19:31 HKT the Mac rechecked the installed APK and the new signed artifact, then used `adb install -r --no-incremental` on the connected DX340. The installed APK read back as `e7ee7b00f774…` with the same original signer. Five approved controllers, eight Bluetooth bonds, five grants, the existing listener, two accessibility components and the compared preference and storage settings were unchanged. The Companion service was running. Apple Music stayed selected and paused at 25,895 ms. Mango stayed paused at 26,644 ms. That is a state check only. No playback or volume exercise was performed.

**Verified second Android update for taller headers.** Of the 302 Android build inputs, only `ApplePlaylistLayout.kt` and its test changed. Gradle 8.14 offline ran `:source-adapters:testDebugUnitTest --tests '*Apple*'`, `:host-app:testDebugUnitTest --tests '*Apple*'`, `:host-app:assembleDebug` and `:host-app:lintVitalRelease`. All 109 adapter and 133 host tests passed with none skipped, including all 12 layout tests. Reverified the current APK, the original certificate, the signed candidate, contents, package ID, features and permissions before the in-place install. At 20:05 HKT the connected DX340 read back `30d028ed249e…`, Companion 0.1.0 (1). Both positions, the selected app, existing grants, approvals, bonds and the other preservation checks matched the baseline before either update. Neither APK adds internet access.

**Verified Flutter tests.** The initial focused run passed 26 logic cases. Both small-screen widget cases left a test-only platform override active at teardown. Switched to test platform variants and added coverage for direction-dependent rows. The second run passed all 268 selected cases across artwork sync, earlier covers, playlist and song repairs and continuous Library. This includes the iOS and Android layouts at 320 × 710, confirmation and cancellation, return-page gaps, stale controls, source changes, interrupted reads, resume and offline image links. A separate synthetic Flutter test-device run showed the dark interface at 390 × 820 and passed a hot restart. The test-device session was closed.

**Verified synthetic replays with the final playlist changes.** Repeated the isolated Flutter test-device run and hot restart. The new playlist track tests reproduced 85 → 114 pictures and verified the same two empty slots and 114 correct images after reopening the store. They reject changed artist, different collection, control reuse, shifted row and partial positions, and stop before linking a late reply.

Two additional private test fixtures used the real page geometry with substituted identities and JPEGs. The Songs replay stopped after 896 of the 897 available frames because all earlier gaps were already filled. It used no filter queries, converted 1,528 initial gaps to zero and read the correct bytes back at all 4,339 positions from a fresh store. The other replay used the playlist grid and one synthetic track in each folder. All 108 playlist header images, 94 tile images and 108 test tracks matched after reopening. Both fixtures checked the requests for browse-only behavior. They do not measure real phone coverage, speed, playback or the contents of other playlists.

**Layout regression found in the broader check.** The first run passed 805 tests and failed one. At 800 × 600 the new action pushed the first album title behind the mini player. Moved the action beside Search when space and type size allow it. On narrow phones it remains above Search. Added tests of hit targets and keyboard focus on iOS and Android. A further Flutter test-device check confirmed the corrected layout at 390 × 820 and 800 × 600 and a hot restart. The test device was closed.

## Handoff to Windows

The owner needed both devices unplugged at 20:58 HKT. No update, playback operation or artwork pass was running on either device. This source change follows [838fbc9](https://github.com/JimmyLeung-GNS/DAPRemote/commit/838fbc94c1aba0c925e5cb812be8363d03a41001) on `codex/source-recovery-checkpoint`. The recovery branch contains the work. Check the live GitHub tip before continuing. Inspect local changes and preserve newer work and ignored evidence.

| Target | Last verified state | Still needed |
| --- | --- | --- |
| DX340, Android 13 | Installed Companion 0.1.0 (1), SHA-256 `30d028ed249e091caf8074b3271eaed6bd3e4539edb930432257a4fc655fd222`. Same signer and retained state. | Recheck the package on reconnect. Leave it installed. Avoid older Companion packages. |
| Recover.Me, iOS 27.4 | Remote and LyricsLive 30. The last saved Library readback above is the baseline. | Verify the signatures for 31, update in place on a Mac and check with the real phone. |
| Pixel 9a | Last [Windows audit](2026-12-29-apple-cover-audit.md) reported 29. No Pixel test in this Mac session. | Build and verify Android Remote 31. Preserve current local work, signing material and the private audit. Check installed and candidate signatures before an authorized in-place update. |
| Series 8 | [Watch and launcher 15](2026-12-29-mac-apple.md). | No Watch changes in this checkpoint. |

**Local checks at cutoff.** Flutter 3.41.4. An earlier `flutter analyze --no-pub --fatal-infos` flagged an unused argument and a null check in the test. The corrected run passed before final layout changes. The 11-file Library and artwork rerun using `flutter test --no-pub --concurrency=1` was queued at unplug. Recheck the result on the exact commit. Hosted checks, synthetic replays, USB source results and installed phone checks are separate.

**Next physical check.** Follow [the connection guide](../connection-guide.md#sync-all-artwork-on-this-phone). Measure previously blank playlist tiles and song rows before starting. Use only the explicit confirmation on the phone. Verify that the counter continues beyond the small **Find covers** batch and that **Stop** ends new reads. Confirm **Resume** and compare actual images on the same rows after an offline app restart. Check order before reusing any ordinal. Only one playlist interior was sampled in depth, leaving 107. Record missing and repeated placeholder pictures separately. Do not claim that a saved reference is a visible or correct picture.

Keep approvals, Bluetooth pairing, permissions, Mango, all 2,081 lyric files, concert backups and Apple Music’s SD Card downloads intact. Do not recopy files, test volume, start playback, run online lyric searches, read Apple Music automatically, upload builds or share signing material. Ignored logs, signed packages and private inventories stay on their original machines.
