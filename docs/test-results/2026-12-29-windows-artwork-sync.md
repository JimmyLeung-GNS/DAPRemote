# Remote 31 on the Pixel and cross-host handoff

29 December 2026 · Windows · Follow-up to the [Mac artwork measurements](2026-12-29-artwork-sync.md). The DX340 was away for installation and returned for the first Bluetooth measurements.

## Verified in Windows

The checkout started clean at `62c4fb91a69c108fa6bae36aec2c5d757c0eddf2`. It fast-forwarded to the [Mac checkpoint](https://github.com/JimmyLeung-GNS/DAPRemote/commit/c045434d682cbf946f7fd9bdf6be3c97e1bee755). The two corrected constructors in `phone/lib/artwork_sync.dart` matched [the newer checkpoint](https://github.com/JimmyLeung-GNS/DAPRemote/commit/f9eb7e7e28d12060877e3ae1e5201a6fb6564f3e) byte for byte. Windows fast-forwarded to that commit without duplicating the fix. All 100 files in the private `artifacts/dec29-library/` inventory retained their original sizes and SHA-256 hashes. Keep that directory local.

- Flutter 3.41.4 (`ff37bef603469fb030f2b72995ab929ccfc227f0`), Dart 3.11.1, Java 21.0.7, Android SDK 36, Build Tools 36.1.0 and ADB 1.0.41. Windows 11, build 26300.
- In `phone/`, `flutter analyze --no-pub --fatal-infos` initially reproduced two `use_super_parameters` findings. It passed after the correction. Both revisions passed 593/593 cases across the same 11 suites using `flutter test --no-pub --reporter expanded --concurrency 1 --timeout 4m`. Suites covered Apple Library, artwork sync, continuous browsing, cover pages, restart, storage, earlier covers, library artwork, stability, playlist covers and song covers.
- Both `flutter build apk --release --no-pub` builds succeeded. Only the corrected APK below was installed.
- In `android/`, Gradle offline `testDebugUnitTest --tests '*Apple*' --rerun` passed 133 host and 109 adapter cases with no skips, failures or errors. No hardware playback test.
- The [handoff procedure](../device-switch-handoff.md) now applies to an announced unplug or host switch. The preparation workflow's Python test block passed 63/63 locally, including ten handoff tests using fake Actions data and disposable local Git repositories. These tests send no Teams message.

## Simulations with build 31 code

After adding the regression test, strict analysis was clean and an expanded run of 19 Library and cover suites passed **717/717** with `--concurrency 2 --timeout 5m`. This overlaps the earlier runs. The installed app code was unchanged.

- **Tracked regression.** The [artwork tests](../../phone/test/artwork_sync_test.dart) use measured page boundaries with synthetic labels and images. The new case stops in the 53rd of 108 folders. A fresh remote makes no request until confirmation, rechecks the overview and retries the unfinished folder. Another disk read found an image for each folder and the exact bytes for all 432 test tracks, including identical track names across different folders. No track image appeared under the second player.
- **Local replay.** A separate test used only the earlier 449 forward page shapes, synthetic names, generated JPEGs and simulated return pages. An initial test assertion expected 183 requests at Stop. The correct count was 182, one playlist request and Songs pages 0 through 180 inclusive. After correcting the fixture, confirmed Resume and a fresh cache read matched 2,800 forward and 767 additional simulated return images to 3,567 of 4,328 positions. The other 761 stayed empty as expected. No mismatch or cross-player link was observed. These counts cannot predict device coverage.

## Physical Pixel 9a · Android 17

**Verified.** The owner authorized an in-place update. The pulled build 29, the known original Remote signing identity and the corrected APK matched in the signer check. Package `org.dx340.remote.controller`, SDK requirements, declared features and permissions matched. Installation with `adb install --no-incremental -r` succeeded without uninstalling or clearing data. The pulled replacement matched the candidate by signer, package, version and full SHA-256.

| Remote | Installed APK SHA-256 |
| --- | --- |
| Previous 29 | `970bf46198202642f5b5b51f79a34a7f3d456fc2b4304f7ab3514a66dfcd4912` |
| Intermediate 0.2.0 (31) | `37ecdaeff4ad1b22fe238cf1e784f438b079ab70c673ea851f2e06b0279d7815` |
| 0.2.0 (32) | `ee95c38b550975d61dbf41323565ffca68487be9e02f0c7669468f241bc376ec` |

App identity, first installation time, both data directory identifiers, seven permission records and Bluetooth bond count were unchanged. This comparison cannot prove the contents of every saved record. Cold launch showed the DX340 entry connecting, Library and Setup, with no sync under way. Network settings stayed as found. This was not an offline Bluetooth acceptance run. No playback, volume, source screen, download, pairing or lyric changes were made.

## Hosted checks

**Original checkpoint.** [Native Apple](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52526078262) passed 127 Swift tests and the unsigned Watch check. [Shared phone](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52526078249) and [staged Mac](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52526886918) failed with the same two analyzer findings at lines 183 and 249. Retain those failures with their original revision. Recheck the published commit's branch-specific Actions runs separately. Only the simulator paths count, never a private device-transfer run. Hosted builds cannot confirm a physical installation.

**Corrected checkpoint.** On `f9eb7e7e28d12060877e3ae1e5201a6fb6564f3e`, [native Apple](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52528804549), [shared phone](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52527424241) and [staged Mac](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52528793903) passed on the recovery branch. Hosted results include 127 Swift tests, 2,424 Flutter tests and 53 preparation checks before the new handoff tests. The phone and extension checks are unsigned.

## Physical return · 29 December · Pixel 9a and DX340

- Rechecked the installed APKs and signing identities. DX340 on Android 13 still has Companion 0.1.0 (1), SHA-256 `30d028ed249e091caf8074b3271eaed6bd3e4539edb930432257a4fc655fd222`. No Companion install. Counts were eight player bonds and one phone bond. The Pixel showed a connected Remote with 1,077 saved previews across the library before Sync. Existing network connections stayed enabled. This measures phone behavior over Bluetooth with network access available.
- The owner confirmed Sync on the Pixel. The phone first reported 101 positions checked with 38 missing, then 108 positions with 14 still missing after returning through the list. Opening 14 playlist headers brought the total to **108 checked, 0 missing** at 22:07 HKT. Songs began next. These are the phone’s counters for overview artwork. They do not verify each picture’s content, list interiors, or disk readback. Five complete tiles were visible in the earlier first-page check.
- **Stop verified.** At 22:09 the Pixel displayed Songs page 20, 291 checked including the playlist overview and 60 missing. Stop returned to Songs. The Resume button remained available at the next check 23 seconds later. Opening it showed a separate confirmation with Cancel, Start over and Resume. The missing count is provisional for this partial pass.
- Shared storage still contained 2,081 LRC files. The previously paused Apple Music song showed no offline lyrics on the Pixel. A filename check of the existing collections did not establish a matching recording for that title. No files copied, changed or guessed from the artist alone. No playback or volume test, online lyrics lookup, automatic panel read or device setting change.

## Remote 32 on the Pixel

### Physical Bluetooth observations, 29 December HKT

- **Verified manual Resume on 31.** After the owner's confirmation at 22:12, Resume moved from Songs page 20 to page 21, 300 checked and 62 missing including the 108 playlist headers. No song was selected.
- **Failed uninterrupted run on 31, twice.** The Pixel showed List changed and Artwork sync paused at 1,026 checked with 320 missing. A confirmed retry rechecked Songs from the beginning and passed that point. It paused again at 3,468 checked with 1,176 missing. The intervals between the final BROWSE submission and GET_STATE were 12.015 and 12.016 seconds. The last two completed page intervals before the second pause were 8.966 and 10.927 seconds. This fits the earlier 12-second controller timer. Timing alone does not establish why the reply was late or whether the underlying list changed.
- **Verified upgrade to 32.** The owner approved the update while paused. The installed 31 and release 32 APKs both matched the original Pixel signer. Package, activity, requested permissions and features agreed. An in-place ADB install succeeded. Pulling the installed APK confirmed the expected version, digest and signer. First-install and data directory markers, permission flags, bond count and radio settings matched. Companion was left installed.
- **Verified restoration on 32.** The Pixel reconnected to DX340, showed 1,642 saved previews in Setup and restored 3,468 checked with 1,176 missing in Library. After tapping Resume and confirming, the phone kept the 108 completed headers and began the unfinished Songs list again at 22:54. At 22:56 the Pixel showed page 16, 252 checked and 46 missing. These intermediate counts can change in either direction. Radios were left as found. A complete pass, each visible picture, a strict offline restart and a physical timed lyric change remain separate checks.

### Local checks for 32

- **Shared UI, simulated.** With Flutter 3.41.4, `flutter analyze --no-pub --fatal-infos` reported no issues. `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m` passed 2,454 tests. `flutter build apk --release --no-pub` succeeded. Android and iOS widget cases cover one-time untimed Apple Music lines, local timed alternatives, saved choices, clock movement, translations and guards against reading the panel again. No online search or automatic panel scraping.
- **Cover tests, simulated.** Two passes over 449 synthetic pages survive a cold restart. Staged snapshots preserve an older complete index after a write failure. Filtered images require verified JPEGs and player scope. Of 4,328 prior source positions, 474 artist/title pairs repeated and 291 of those supplied different preview keys. One position also supplied conflicting keys across overlapping pages. The first pass had 48 adjacent pairs with unique neighbours and one picture each. These counts motivate the guard, without implying any actual recovery. Tests reject reversed or changed keys, partial results, absent bytes and blind guesses. The 207 cover and 216 song-repair test runs overlap the full suite.
- **Android unit tests.** Offline Gradle rerun of core-protocol, controller-core, host-app and source-adapters passed 178, 31, 260 and 447 cases respectively, 916 total. Core BLE had no unit test sources. Both native clients use a local 20-second wait for explicitly confirmed, eligible artwork requests. No change to the Bluetooth message, player lease, playback or volume. Simulations cover an 18-second reply, Stop, timeout and late replies.
- **Hosted checks kept separate.** At the earlier handoff revision `d770c7e8f2b4c9c1dddc42300b110f8138f533aa`, [native Apple](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52538233783) and [shared phone](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52538199892) passed. The [first staged run](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52538199996/attempts/1) failed when the large dark native simulator showed only a status bar across both launches. The [second staged run](https://github.com/JimmyLeung-GNS/DAPRemote/actions/runs/52538199996/attempts/2) passed on the same revision with 127 Swift tests, 2,425 Flutter tests and 63 preparation checks. The new capture code waits for the system text-size transition and verifies the exact process on success and before a single retry. The screenshot matcher and 12-frame limit are unchanged. The preparation workflow's Python block passed 65 local tests. Run all three workflows again on the new commit.

## Remaining device checks

1. Verify matched saved and rendered rows after an offline restart with the original approvals. Record row positions, source previews, distinct saved images, music-note placeholders, unresolved rows and actual images separately.
2. Keep the current Companion, Bluetooth approvals, permissions, bonds, Mango, volume, SD downloads, concert backups and all 2,081 lyrics. Do not recopy. No playback or volume tests, online lyric searches, automatic Apple Music screen reads or store uploads.
3. Prior source checks found a preview for each of 108 playlist headers across multiple passes. That does not establish phone coverage. Revisit the measured playlist at ordinal 82 by identity and check the other 107 interiors. Compare the same previously blank rows, including Songs, playlists and Player, without supplying substitute pictures or selecting a track.
4. **Mac only.** Recover.Me and LyricsLive were last verified at 30 with saved artwork for 82 of 108 playlist slots. Verify personal identities before an authorized in-place update to 32. Compare the iPhone's own saved and displayed rows after restart. Watch and launcher 15 remain unchanged.
