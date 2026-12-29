# Remote 32 artwork retry and Remote 33 checks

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

## Remaining evidence

- Check the actual Pixel sync and the same rows after a cold offline restart. Keep headers, tracks inside each playlist, Songs, Albums, Artists, generic music notes and stored image counts separate. Preserve `artifacts/dec29-library/`. A completed header pass cannot establish coverage of all 108 playlist interiors.
- Recover.Me and LyricsLive were last physically verified at build 30, Watch and launcher at 15. Use a Mac for personal signing, in-place installation and direct iPhone and Watch tests. Confirm identical rows, saved timed lyrics, translations, automatic rollover, elapsed time and stale readings on real screens when authorized.
- Preserve both apps, data, pairings, approvals, permissions, Mango, Apple Music SD downloads, concert backups, volume and all existing lyric files. No playback or volume tests, additional source reads outside the approved artwork pass, store uploads or online lyric searches.
