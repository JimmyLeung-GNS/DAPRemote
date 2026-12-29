# Apple Music artwork and timed lyrics on Remote 32 through 35

30 December 2026, HKT. Windows 11, Pixel 9a on Android 17 and iBasso DX340 on Android 13. Continue the [29 December Windows record](2026-12-29-windows-artwork-sync.md#remote-32-on-the-pixel). Times below are local to the test desk. All raw library observations stay in ignored local files.

## Verified on the Pixel with the installed Companion

The owner authorized an in-place update from Remote 31 to 32 and Resume after two 12-second pauses. Remote 32 was read back with the expected SHA-256 `ee95c38b550975d61dbf41323565ffca68487be9e02f0c7669468f241bc376ec`. The previous report records the signer, permission, data and pairing checks and the manual Stop at 291 rows. The DX340 kept Companion 0.1.0 (1) `30d028ed249e091caf8074b3271eaed6bd3e4539edb930432257a4fc655fd222`. The phone used Bluetooth with existing network connections available. This does not establish behavior with internet access disabled on the two devices.

| HKT | Pixel Remote 32 observation | Rows checked | Missing |
| --- | --- | ---: | ---: |
| 29 Dec 22:54 | Reopened the saved 31 checkpoint before resuming | 3,468 | 1,176 |
| 29 Dec 23:29:56 | Reached the end of Songs, looking back at page 448 | 4,436 | 1,523 |
| 29 Dec 23:42:13 | Looking back at page 268, then paused | 4,446 | 906 |
| 29 Dec 23:44 | Confirmed Resume, retained 108 playlist headers and restarted Songs | 108 | 0 |
| 30 Dec 00:05:17 | Songs page 305 on the retry | 3,045 | 906 |
| 30 Dec 00:14:24 | Retry reached the same forward end, looking back at page 448 | 4,436 | 906 |
| 30 Dec 00:18:18 | Retry paused while looking back at page 400 | 4,436 | 906 |

The first turnaround includes 108 playlist headers and 4,328 song positions. Subtracting the headers, 2,805 song rows had previews available at that point. The reverse pass identified ten more numbered positions, bringing the subtotal to 3,432 rows with previews out of 4,338 at the pause. A row with bytes might still show a generic music note. These counts do not measure distinct saved files or confirm that every image matches the right recording. The retry reached the same 4,328 forward positions with 617 fewer gaps than the first turnaround. The ten positions seen only on the way back were outside that count. Progress on an unfinished list is provisional and is recounted after Resume if the original live page is gone.

**Failed.** Remote 32 passed both earlier stopping points, then paused on the return through Songs. The Pixel showed “This page took too long” at page 268. The interval from the last BROWSE submission to GET_STATE was 20.015 seconds. The two preceding submission intervals were 4.649 and 8.639 seconds. On the second attempt, the return reached page 400 before another timeout. The Pixel showed “Artwork sync paused” and offered Resume. The final BROWSE to GET_STATE interval was 20.010 seconds, preceded by a 19.811-second interval between BROWSE submissions. These observations are consistent with the native wait. They do not establish whether the player had begun sending a reply, what the radio did or whether the collection changed. Local evidence is in `artifacts/dec29-sync/return-check/`, including the timestamped progress, cropped pause screen and filtered timings.

## Remote 33 changes

- The shared phone screen shows the current stage, list progress and provisional cover count. Stop stays reachable on small landscape displays with enlarged text. A failed checkpoint write now has its own warning. Recent previews are drawn from actual returned bytes.
- Previously a long playlist with numbered rows only at the beginning could lose some covers on the way back after row 350. The verified prefix can now span up to the existing 2,048-row limit. Conflicting identities, reordered entries and unverifiable pictures stay unlinked. The synthetic 401-row regression left one gap at row 367 before the change. With the fix it had zero gaps, including after reopening the cache.
- Android and iPhone still stop waiting at 20 seconds for a silent artwork page. A visible, confirmed sync can wait up to 45 seconds for a matching, in-progress result. This requires the current link, source, epoch, request, matching Apple result prefix, at least two ordered fragments and less than ten seconds of inactivity. No incomplete reply supplies an image, row or action. The Flutter guard is 47 seconds. A normal browse has its previous budget. No new Bluetooth fields or Companion update.
- Android requests [high connection priority](https://developer.android.com/reference/android/bluetooth/BluetoothGatt#CONNECTION_PRIORITY_HIGH) once when an eligible page starts and requests balanced priority again at the end if accepted. The radio can decline this hint. It has no bearing on approval or phone pairing.
- [Offline lyric collections](../offline-lyric-collection.md) can contain up to 4,096 entries within the existing 8 MiB bound. On both phones an exact miss can offer common capitalization variants through **Review similar titles** or **Search by title only**. Different credits, albums and timings still require review. A short, untimed Apple Music excerpt stays static. Auto-follow needs an appropriate timed document and a current playback clock.

## Local lyrics evidence

Shared Music still had 2,081 LRC files (6,263,938 bytes). No recopy, import or file change. [All 600 additions](2026-12-29-dap-remote.md) had already been checked as library indicators. That result is separate from matching Apple Music and following a live clock.

An aggregate comparison of the earlier 4,328 Apple Music song positions with 2,072 labeled local files found 194 positions with one title and artist candidate, 218 with multiple candidates, 78 with the same title but different artist, 3,821 without a matching title and 17 with incomplete source credits. The comparison trimmed labels and normalized Unicode and case. Of the 412 title and artist candidates, 310 had identical spelling, 86 were common title capitalization variants with the same exact artist, one had the same title with different artist capitalization and 15 required other spellings. Those figures describe potential matches only. They do not verify albums, recording length, timed content, translated lines or that a file is on either phone. No online search or automatic Apple Music lyrics read.

## Checks on Windows

- Flutter 3.41.4, Dart 3.11.1, JDK 21.0.7, Android SDK 36. `flutter analyze --no-pub --fatal-infos` passed. `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m` passed 2,463 tests, including the simulated artwork waits and Android and iOS widget checks.
- Two additional local replays used synthetic labels and generated pictures, never music or customer images. With the prior 449 forward page shapes, 2,800 forward and 1,539 simulated return pictures (including 11 additional positions) linked correctly to 4,339 of 4,339 positions after a cold cache read. The test first stopped on page index 180, then resumed in a new instance. The second replay stopped inside playlist 53 and resumed with the saved order. It restored 108 folder covers and 432 track pictures. Neither replay leaked an image to the second player. These fixtures supply all the missing previews and cannot predict actual device coverage.
- Offline Gradle unit tests rerun for core-protocol, controller-core, host-app and source-adapters passed 182, 31, 260 and 447 tests respectively, 920 total. Core BLE had no unit test sources. The Swift Windows protocol runner passed 116 portable tests. Parsing 28 Swift files on Windows is a syntax check. iOS platform compilation and omitted tests require Apple tooling.
- The 21 offline collection preparation tests include 2,081 and 4,096 synthetic entries. They are also in the expanded macOS preparation step. Its Python block passed all 86 tests on Windows.
- `flutter build apk --release --no-pub` produced Remote 0.2.0 (33), SHA-256 `6202cf233810ab75e71b01538443307fbce39631f6df69bb34337ddb8f116e2c`. Identity, signing certificate, declared permissions and features matched the earlier release. This build check did not update the phone.

## Hosted verification of Remote 32

At 00:23 HKT on 30 December, both remote tips matched [2418adcf1a051d5613b35c66fb7a9886b0e0b1cd](https://github.com/JimmyLeung-GNS/DAPRemote/commit/2418adcf1a051d5613b35c66fb7a9886b0e0b1cd). The following jobs and their evidence digests passed on that exact revision.

| Branch | Native Apple | Apple preparation | Shared phone |
| --- | --- | --- | --- |
| `codex/source-recovery-checkpoint` | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52546928419) | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52546928542) | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52546928392) |
| `main` | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52554622466) | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52554622676) | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52554622462) |

Each branch passed 127 Swift tests, 2,454 shared tests and 65 preparation tests. Verified unsigned iOS Remote and LyricsLive build 32 and Watch build 15. These were hosted checks, including simulations. They do not establish physical device performance or validate the later 33 changes.

## Authorized in-place Remote 33 check on the Pixel

Pixel 9a on Android 17 and DX340 on Android 13, 30 December 2026 HKT. The owner authorized updating the Pixel after the second 20-second pause. Before installing, rechecked the paused screen and card showing 4,436 checked and 906 missing. The installed Remote 32 and the candidate both matched the original Pixel signer, package, launch activity, declared permissions and device features. In-place installation with `adb install --no-incremental -r` succeeded. The installed APK read back as Remote 0.2.0 (33), SHA-256 `6202cf233810ab75e71b01538443307fbce39631f6df69bb34337ddb8f116e2c`. First-install and data markers, all seven recorded permission flags, bond count and radio settings were unchanged. The DX340 kept Companion `30d028ed249e…`.

At 00:27 the Pixel showed **Connected to DX340** and **2,279 previews saved on this phone** in Setup, 637 more than after the update to 32. This count covers distinct files across the phone. It is separate from the number of rows. Entering Library for Resume opened the Playlists landing page. The restored card still showed 4,436 checked and 906 missing. Sync stayed paused until Resume and its separate confirmation at 00:28:22. The first screen kept the 108 playlist headers with zero gaps and rechecked the unfinished Songs list from the beginning. At 00:29:15, Stage 3 of 6, page 16 showed 252 checked, 46 missing and 206 rows with artwork, with Stop visible. Network settings stayed as found. No playback or volume requests, player installation, online lyric lookups, or lyrics panel reads.

### Remote 33 live artwork sync over Bluetooth

| HKT | Pixel observation | Rows checked | Missing |
| --- | --- | ---: | ---: |
| 00:51:19 | Songs, page 449 | 4,433 | 906 |
| 00:51:21 | First return, page 448 | 4,436 | 906 |
| 00:53:59 | Return reached page 400 and continued through 399 | 4,436 | 906 |
| 01:02:40 | Return passed page 268 and reached 267 | 4,446 | 903 |
| 01:22:00 | Return, page 2 | 4,447 | 2 |
| 01:22:05 | Finished Songs | 4,447 | 0 |
| 01:22:55 | Playlist 1 of 108 after confirming order | 4,447 | 0 |
| 01:23:06 | Playlist 2 of 108 | 4,454 | 0 |
| 01:28:27 | Playlist 3 of 108 | 5,445 | 281 |
| 01:28:58 | Paused after page 6 and a request for page 7 | 5,515 | 293 |
| 01:30:05 | Resume confirmed, playlist 3 reopened after checking order | 5,445 | 281 |
| 01:30:31 | Paused at the same place again | 5,515 | 293 |

**Verified on the Pixel.** The return passed both places where Remote 32 stopped. Of the initial 4,328 Songs positions, 3,422 showed pictures at the turn. The return added 11 more positions. The final zero-gap count comprises the prior 108 playlist headers and 4,339 song positions with an available image at scan time. A sample of the three recent thumbnails on the Pixel matched three consecutive images from the earlier player inventory on one page. A later sample was inconclusive. The count cannot prove correct artwork on every row, unique JPEGs, or cold offline retention. The Pixel recorded 449 intervals between browse submissions up to the turn, with a median of 3.029 seconds and a maximum of 4.449 seconds. These are submission intervals, not isolated transfer timings.

**Defects retained.** Checking playlist order briefly increased the total to 4,555, then restored 4,447. Playlist 1 had 7 of 7 rows with pictures. Playlist 2 exposed 991 rows over 76 pages and finished with 710 images and 281 gaps. The first 70 rows of playlist 3 accounted for 58 available pictures and 12 gaps on both visits. Neither visit completed. The Pixel displayed “List changed” and “Couldn’t verify this page.” The existing Companion’s last-request counters showed nine unnumbered rows on zero-based page 6, no more pages, stable layout and labels, and eight references to known pictures without new JPEG bytes. This is consistent with a small final scroll that reveals no new row. The counters alone do not prove exact row identity. No automatic retry. Playlists 4–108, Albums and Artists were not reached on this run.

Ignored records are in `artifacts/dec29-sync/return-check/`. Preserve the earlier independent `artifacts/dec29-library/` inventory. No player screenshot, song name, raw library listing, lyric text or signing material belongs in this report.

## Hosted verification of Remote 33

At 02:07 HKT GitHub returned both branch tips at [f7b91937b934caea4f77783e5e760ef95b9eff26](https://github.com/JimmyLeung-GNS/DAPRemote/commit/f7b91937b934caea4f77783e5e760ef95b9eff26). Verified the jobs and artifact digests for that revision.

| Branch | Native Apple | Apple preparation | Shared phone |
| --- | --- | --- | --- |
| `codex/source-recovery-checkpoint` | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52563085793) | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52563085765) | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52563085775) |
| `main` | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52569535281) | [Passed on retry](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52569535128/attempts/2) | [Passed](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52569535292) |

The [first preparation attempt](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52569535128/attempts/1) on main showed a status bar with a blank simulator body despite a live process on both launches. The failed capture was retained. The retry passed the same checks on the same commit. The hosted suites passed 128 Swift, 86 preparation and 2,463 shared tests. Unsigned Remote and LyricsLive 33 and Watch 15 were checked on hosted Apple tools. The signed Apple devices were not updated.

## Remote 34 on Windows

- Added a read-only final-window check for the confirmed playlist artwork pass. An exact, shorter suffix with unique matching row identities and fresh controls can add missing images without counting the rows twice. A changed collection, source or order, missing proof or reused control blocks this match. Ordinary library navigation has no such exception.
- The same active scan can use a verified picture from the Songs pass when exactly one song in each list has the same full-label hash, title and artist, with a trusted destination. No name-only matching, personal pictures, playback IDs, new reads or persistent song directory. Duplicates in a playlist no longer prevent unrelated verified rows from recovering an image on return. The temporary index survives a same-session Resume for that player and source. A cold Resume or Start over cannot reuse the old index.
- Paused playlist sync has a separate **Skip playlist** confirmation. Resume remains the default. It verifies the entire saved order before continuing, excludes incomplete rows from totals, counts skipped playlists, keeps existing images and never remembers permission to skip. Rechecking order no longer reports a second copy of the playlist headings.
- Increased distinct JPEG capacity from 4,096 to 8,192 inside the previous 16 MiB picture-data budget, separate from 32,768 scoped links. Up to 12,288 row files preserve older cache layouts. The UI warns at capacity. The save result for a chosen personal cover now waits for its associated view index to finish writing.

### Local verification of Remote 34

- The new cold-reopen test initially lost all eight newly revealed pictures on a synthetic nine-row final page. After the fix the same test finds all eight from the prior visit before the terminal page is supplied again. Changed rows, stale controls, duplicated identities and reordered frames are rejected. The 103 sync tests include small-screen iOS and Android confirmation and cancellation, Resume, changed order, and fresh versus cold matching.
- A stricter simulation assigned **different** synthetic JPEGs to all 4,339 rows using the earlier 449-page geometry. The previous fixture above reused pictures. With one distinct image per row, Remote 33 showed 158 gaps at completion and the cold cache lacked 243 images. Remote 34 completed the 900-request simulated run including a Stop, a cold Resume and 448 return pages, then restored 4,339 correct images, 0 missing, 0 mismatched and 0 shared with the second player. This test supplies pictures the source may not show in reality.
- The first full run exposed two failures when reopening and clearing personal covers during the preceding view write, for Playlists and Albums. Fixed the save sequence and added an immediate-restart test. The focused personal-cover and storage suites passed all 66 checks. The full-size cache test keeps the complete row count and now has an eight-minute budget for file I/O including cleanup.
- Flutter 3.41.4 on Windows. `flutter analyze --no-pub` reported no issues. `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m` passed all **2,496** tests after the fixes. Offline Gradle with `--rerun-tasks` passed 920 tests (182 protocol, 31 controller, 260 host, 447 adapters), no failures, errors or skips. The portable Swift runner passed 116 tests. The Apple preparation workflow’s Python block passed all 86 checks.
- `flutter build apk --release --no-pub` produced Remote 0.2.0 (34), SHA-256 `529662989e1be56ac9b15da784eae399846af1e94afb2c11d83f506d42652308`. Both the installed 33 and the candidate matched the original Pixel signer. Verified package, launch activity, device features and declared permissions. The original data markers, grants and bond count for 33 were unchanged. At 02:24 HKT the phone was still on 33, paused at 5,515 rows and 293 gaps. No 34 install or physical 34 results at this checkpoint.

## Hosted verification of Remote 34 on the checkpoint

The checkpoint [6c194972f189605d4be7966c5e08d7f21d688374](https://github.com/JimmyLeung-GNS/DAPRemote/commit/6c194972f189605d4be7966c5e08d7f21d688374) passed [native Apple](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52585375304), [shared phone](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52585375432) and [Mac preparation on retry](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52585434968/attempts/2). The jobs, source commits and downloaded artifact digests were verified. The hosted phone checks passed 2,496 Flutter tests. The signed iPhone device job was skipped as expected.

The [first preparation attempt](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52585434968/attempts/1) completed the Flutter tests and simulator build but both launches produced a blank body under the status bar. The failed evidence is retained separately. The successful retry used the same source and checks. Remote 35 separates the native and shared apps on two hosted simulators to remove a possible source of interference. The earlier results prove neither the cause nor a permanent fix.

## Remote 35 on Windows

### Covers on the shared phone app

The Companion hashes the source cell and its class along with the displayed text. Apple Music uses different cells for tracks under Songs and in playlists. In the stored 449-page Songs sample, 4,309 of 4,328 observed positions had eligible untruncated credits and a playable row. All 4,309 matched the Songs layout and none matched the playlist layout. This explains why identical visible labels could miss the identity check in build 34. The correspondence between particular recordings on the live player still needs verification.

- During a confirmed full pass only, Remote can use the Songs picture for an otherwise empty playlist row. It checks exact credits, uniqueness in both lists, player scope, both known layouts or an identical row identity, and a verified display slot. The full Songs list remains the duplicate check even when a filtered repair supplies the picture. A fresh picture from the player takes priority. No personal image, guessed playback target, extra source command or persistent song directory is involved. The display hint cannot distinguish editions the source itself labels identically.
- A disabled track or missing artist can occupy a place in an otherwise verified prefix. It cannot supply a cover, receive a recovered one or identify the next page. A playlist without positions must have an ordered sequence from the beginning with an identifiable overlap at every transition. Verified final rows that add no new tracks keep their original slots.
- The new cross-language fixtures check key generation against the Android adapter, including a non-BMP character. Keep the two layouts synchronized if the adapter changes. The DX340 still runs the previous Companion.

### Local replays with synthetic tracks and pictures

No live Apple Music screen was read for these checks. The fixtures reuse earlier page sizes, counts or visibility patterns. They do not establish real cover accuracy or an offline device restart.

| Check | Observed result |
| --- | --- |
| Songs and a 116-track playlist using the older phone gap pattern | 4,339 synthetic Songs rows, 449 forward and 448 return windows. After a fresh Remote opened the cache with no incoming pictures, 85 original and 12 eligible recovered pictures matched. The other 19 stayed blank. No incorrect, cross-player or wrong-song image. |
| Same size with recorded forward and return visibility patterns | 4,456 entries including the header. After restart 115 of 116 playlist pictures matched the synthetic expectations. One unproven row stayed blank. No incorrect image. |
| Larger playlist model | 70 observed progress points, missing page counts interpolated, 991 synthetic tracks over 76 pages with 281 gaps at the turn. When the return supplied the missing pictures, both a numbered opening and an entirely unnumbered list retained all 991 on a fresh visit with no new pictures. |
| Short last page model | Six progress points, 70 tracks and a nine-row final suffix. The first unnumbered run ended at 61 of 70 with no earlier reads. The new regression test also failed before the correction. Both variants then made four return reads and recovered all 70 with synthetic replies. Both retained them on restart. A changed last row still stops verification. |

The two 116-track replays use hypothetical associations generated from exact labels and deterministic test identifiers. The two larger page models use simulated overlaps and picture placement. Keep the live figures of 710/991 and 58/70 unchanged until a physical retest. Ignored local logs include `offline35-final.log`, `profile35.log`, `prefix-red35.log` and `prefix-green35.log` in `artifacts/dec29-sync/`.

### Lyrics in the Android and iPhone layouts

An untimed Apple Music excerpt cannot become a timed lyric by scrolling it. The shared reader offers a saved timed file for the same recording where available. It never polls Apple Music for the next lines. When a timed cue and its supplied translation are taller than the viewport, the reader shows overlapping sections within that cue’s actual time range. It respects playback speed, pause, manual reading, **Follow**, rotation, motion settings and stale readings. Individual word emphasis still requires supplied word timestamps.

The reader tests use synthetic data for both phone layouts and both music sources. The additional local replay covered a short static excerpt, rollover to timed lines with a translation and subsequent missing lyrics. No listening, playback command, new lyric lookup on the internet, Apple screen request, physical iPhone or Watch check was made for these results.

### Windows verification of build 35

- The locked Flutter 3.41.4 dependency check, Dart formatting and `flutter analyze --no-pub` passed after correcting six style findings in the new tests. The final run of `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m` passed all 2,537 tests. Both larger synthetic variants and the two 116-row replays passed separately. Local replay files are ignored.
- The offline Android tests passed all 921 cases across the protocol, controller, host and source adapters. The portable Windows Swift run passed 116 tests. It excludes the zlib fixture and Apple SDK checks. All 89 Mac preparation and handoff tests passed locally. Replaying the hosted inventory selected two different shut-down simulators on the same runtime. The staged simulator run still requires macOS.
- `flutter build apk --release --no-pub` produced Remote 0.2.0 (35), SHA-256 `02a96665bc4c6812d2169ae220e8738bcf0f812daa6d6a6988ca4e6acc4a67f9`. The final APK and installed 33 both matched the original Pixel signer. Package, launch activity, features and declared permissions matched. ADB still showed the expected data markers, permission flags and bond count. The separate unsigned hosted builds cannot update these devices.
- At 03:21 HKT the foreground Pixel 9a still showed the pause at 5,515 checked and 293 missing. At 03:31 HKT the installed APK readback still matched Remote 33. Neither 34 nor 35 was installed. Recover.Me, LyricsLive, Watch, the DX340 Companion, user media and settings were untouched.

## Remaining evidence

- If the owner authorizes the next Pixel update, verify the paused state and signer again before an in-place install. Confirm the requested action on the phone. A new full pass can revisit the 281 gaps in playlist 2 and build a fresh Songs index. A cold Resume starts at playlist 3. Check the same rows after a cold offline restart. Keep headers, tracks inside each playlist, Songs, Albums, Artists, generic music notes and stored image counts separate. Preserve `artifacts/dec29-library/`. A completed header pass cannot establish coverage of all 108 playlist interiors.
- Recover.Me and LyricsLive were last physically verified at build 30, Watch and launcher at 15. Use a Mac for personal signing, in-place installation and direct iPhone and Watch tests. Confirm identical rows, saved timed lyrics, translations, automatic rollover, elapsed time and stale readings on real screens when authorized.
- Preserve both apps, data, pairings, approvals, permissions, Mango, Apple Music SD downloads, concert backups, volume and all existing lyric files. No playback or volume tests, additional source reads outside the approved artwork pass, store uploads or online lyric searches.
