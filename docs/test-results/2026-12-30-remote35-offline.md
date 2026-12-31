# Remote 35 and 36 offline artwork checks on Pixel and DX340

30 December 2026, Windows. All times below use Hong Kong time. This run follows the [previous Windows scan](2026-12-30-windows-artwork-retry.md) and the [row-by-row audit](2026-12-29-apple-cover-audit.md).

## Physical update and conditions

**Verified.** Pixel 9a on Android 17 started on Remote 33 with a paused run at 5,515 rows, 293 missing and 2,841 saved previews. The owner approved Remote 35, a fresh sync retaining pictures and temporary network isolation. The local 35 release at [fdeae648](https://github.com/JimmyLeung-GNS/DAPRemote/commit/fdeae64867619e0a3b0352b9d1281d4165b0e213) matched the installed package, original signer, launcher, features and declared permissions. At 15:31 an in-place ADB update succeeded. The installed readback matched `02a96665bc4c6812d2169ae220e8738bcf0f812daa6d6a6988ca4e6acc4a67f9`. The first-install and app-data markers, grants and Bluetooth bond count were unchanged. The DX340 on Android 13 kept Companion `30d028ed249e…`.

Both devices initially had internet. At 15:33 ADB confirmed Wi-Fi off, Pixel mobile data off, Bluetooth on, no active default network and no internet-capable transport on either. The Pixel had no active data subscription. Remote reconnected to the DX340 and still displayed **2,841 previews saved on this phone**. At 15:34 the confirmed **Start over** action replaced the paused progress marker. No pictures were cleared. The phone requested Apple Music Downloads over Bluetooth. This foreground operation can wake and scroll the DX340. No playback, volume, lyric search or music storage operation was requested.

## Scan observations on Remote 35

The counter measures rows when checked. Repeated titles in several lists contribute several rows. Storage in Setup counts distinct saved JPEGs. An available image can be a generic source graphic. It takes a separate visit after a restart to check visible covers.

- At 15:35 the app was already on Songs with 116 rows checked and no missing artwork, including the 108 playlist headers and eight song rows.
- At 16:03 the first return sample showed 4,437 checked, one missing. At 16:13 the return showed 4,447 checked, one missing. At 16:22:00, after the page 143 return, the first playlist opened with **4,447 checked and zero missing**, matching the earlier 33 count of 108 headers and 4,339 Songs positions. Playlist 2 opened with 4,454 and zero missing, so playlist 1 added seven rows with pictures.

- At the next exact list boundaries the counts were 5,445 checked with 265 missing, then 5,515 with 269 missing and 5,524 with 269 missing. The contributions were **726/991** for playlist 2, **66/70** for playlist 3 and **9/9** for playlist 4. The earlier Remote 33 run had 710/991 and 58/70 in playlists 2 and 3.
- **Failed twice.** At 16:32:41 and 16:34:36 playlist 5 paused on the same return, with 5,582 checked and 282 missing. Its 58 additional rows had 13 gaps. The second attempt verified the 108 headings before restarting the current list. The 58 rows were not added to the counter twice. The message was “Couldn’t match the earlier rows. Resume to verify the list again.” Companion’s existing diagnostic counters on both attempts reported a stable ten-row return page numbered 1 through 10. It supplied seven references and zero new thumbnails. The observed position change can trigger the failure in the old code. The counters alone cannot establish every row’s identity.

## Offline phone display after restarting 35

**Verified.** Setup showed **2,877 saved previews** before and after stopping just the Pixel app and starting it again at 16:37. A new app process reconnected to the DX340 by 16:37:21. Wi-Fi and the Pixel data setting remained off and Bluetooth remained on. This tests offline reuse with the player connected. Bluetooth may still supply images and references. No network lookup or playback was used.

| Surface | Observed on the Pixel | Limits |
| --- | --- | --- |
| Playlists | **108/108** had pictures, including all 35 distinct blanks across two earlier samples | 26 overlapping frames, same ordered list, confirmed end. All 70 available previous player references matched the comparison threshold. The other 38 are image-presence checks. |
| Playlist 5 | **42 pictures, 16 placeholders** across 58 rows | 13 earlier gaps and three additional note icons in the disabled final rows. The Pixel showed “List changed”. The final nine-row reply reported eight references. |
| Playlist 3 | Four definite placeholders across 70 displayed rows | The first row had a picture on two frames and an inconclusive later capture. The last frame also showed “List changed”. |
| Playlist 2 | **616 pictures, 225 placeholders** in the first 841 rows | The list expired while more rows remained. The final 150 were not checked here. Of the 225 missing rows, 137 shared a visible label with another observed row. Identical labels alone cannot establish edition or artwork. |
| Playlist 82 | **Failed to open twice** | Both taps targeted the previously verified title. The Pixel returned to Open Playlists. The second browse was followed by a state refresh 12 seconds later. The last stored player counters do not prove which playlist opened. Keep the earlier 31 gaps in 116 rows separate. |
| Songs | First 645 fully visible rows had 631 clear images and 14 low-detail review cases. No standard missing icon | 215 originally blank rows within this sample now had 209 clear pictures and six review cases. Excluded partial row 646. Of 418 available player comparisons, 407 met the matching threshold and 11 need review. The scan counter alone does not prove all 4,339 displayed correctly. |

The private ordered row evidence, comparisons, timestamps and transient diagnostic counters stay under ignored `artifacts/dec30-fresh/`. The checks used overlapping Pixel screenshots, app accessibility labels and the Companion’s last-request metadata. Comparisons use 12 by 12 RGB samples, correlation above 0.85 and mean absolute error below 27. A match is supporting evidence, not proof of the recording’s identity. ADB did not inspect the player’s Apple Music screen. Setup still showed 2,877 previews after browsing at 17:35.

## Earlier shared phone candidate, superseded locally

**Reproduced in a Flutter test on the build 35 source.** A new scan can display an exact, previously saved picture in Songs, yet fail to supply the same picture to a matching blank playlist row. The current Songs response can omit the image key when a row is clipped. The full-scan index accepted only fresh or explicitly repaired keys. A two-pass test with a fresh app instance failed with one gap remaining. This explains a possible failure path and does not identify the cause for every missing physical picture.

**Fixed locally in the Remote 36 candidate.** During a confirmed scan the shared Android and iPhone code can use an already verified provider image for that exact player, numbered Songs position and row key. The scan still checks the full list for duplicates, the source and destination layouts and the playlist slot. Fresh references take priority. Malformed payloads, changed identity, missing bytes, other players, personal choices, headers and hints cannot supply this fallback. There are no extra Bluetooth reads, changes to ordinary control or new permissions.

- Flutter 3.41.4 with Dart 3.11.1 passed the locked offline dependency check, format check, `flutter analyze --no-pub`, 339 focused cases and all **2,545 tests** with `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m`. The focused run is a subset of the full run.
- A separate local replay used synthetic covers and labels, the historical 449 forward page shapes, 1,531 seeded previews and a 116-row playlist. With identical inputs and a cold reopen without new pictures, 35 returned 114 expected pictures and two blanks. The candidate returned 115 and one blank. Both produced zero wrong synthetic images. The unmatched row had no verified picture. This is a simulation, separate from the physical test.
- The first local 36 build used the default PC identity. It failed the signer comparison and was set aside without installation. The project-specific signing override produced `04a0b8a64685327e4f30af16b74b3e0b8ada0e7247cfbba299d0c799620e6508`. Signer, package, launcher, features and requested permissions were verified against the installed Remote 35 readback. This intermediate build stayed on the PC. The hardware results above belong to 35.
- No iPhone or Watch results from this Windows test. The last physical Apple reports are Recover.Me and LyricsLive 30, Watch and launcher 15. Signing and physical Apple tests need a Mac. Hosted checks are separate from these local results.

## Remote 36 on the Pixel

**Local checks.** The installed release was built separately from `fdeae648` and the artwork changes here. It excludes concurrent privacy and authentication edits in the working tree. For playlist returns with restored row numbers, the full ordered window must have a single overlapping match, contiguous numbering and at least two agreeing positions from the forward pass. A short final scroll can reveal covers on already counted rows. It invalidates old gestures and cannot issue playback. Foreground playlist reads get the existing longer native reply window. No extra request is sent to the player.

The position and final-scroll regressions failed on the earlier logic. The fixes passed 411 focused Flutter cases. A full run exposed an outdated expected request in `reopen_section_test.dart`. After checking that only playlist reads opt into the longer timeout, `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m` passed **2,571 tests** with Flutter 3.41.4. Analysis and format checks passed. The synthetic 116-row replay again returned 115 correct pictures, one blank and zero wrong pictures.

**Verified on hardware.** The owner approved the update and offline Resume. At 17:46 the release APK matched Remote 35's package, signer, launcher, features and permissions. The Pixel accepted an in-place install. Readback matched `861ff417b30a08c75ae338bb223db6dc98a72a4bc179e2e0368da93466b8d9f0` and the original signer. Installation and data markers, permission state and bond count stayed unchanged. Setup reconnected to the DX340 and showed all **2,877 saved previews** before Resume.

At 17:47 the Pixel confirmed Resume at playlist 5, rechecked folder order and restarted that list from 5,524 checked and 269 missing. The forward pass reached 5,582 checked and 285 missing. After the short final window it showed 282 missing. At 17:48:34 it advanced past the previous failure into playlist 6 with 280 missing. The net result was **47/58** rows with artwork for playlist 5, including two more than at the previous pause. Playlist 6 added **61/79** before playlist 7 opened. These are scan counts. A visual check after restart is separate. Resume did not rerun Songs or playlists 1–4.

### Resume beyond playlist 5

The following changes in the Pixel progress counters were measured between playlist boundaries. These are row counts, not counts of distinct pictures. They include covers from earlier visits.

| Playlist (one-based) | Rows checked | With artwork | Missing |
| --- | ---: | ---: | ---: |
| 5 | 58 | 47 | 11 |
| 6 | 79 | 61 | 18 |
| 7 | 1,022 | 731 | 291 |
| 8 | 79 | 61 | 18 |
| 9 | 10 | 10 | 0 |
| 10 | 17 | 16 | 1 |

**Paused at playlist 11.** At 17:56:47 the Pixel had 6,789 checked, 608 missing. At 17:57:07 it stopped with “Couldn’t verify the last playlist page” at 6,790 checked and 608 missing. The last row is provisional. A separate normal open at 18:02 reproduced “List changed” with one disabled row and a picture. Companion diagnostic counters twice recorded page 1, one numbered row at position 1, one image reference, no new bytes, no next page and no explicit end flag. The layout and label checks were stable. The outer list count of four includes other controls and cannot establish how many songs are present. No playlist was skipped. Playlists 11–108 have no completed full pass here. Albums and Artists were not reached.

### Offline visual checks after Remote 36 restart

At 17:57:34 Setup showed **3,209 saved previews**. A force-stop of Remote only and a cold launch at 17:58 reconnected over Bluetooth, showed the same 3,209 previews at 17:58:06 and retained the paused playlist 11 checkpoint. The following counts come from the Pixel UI with both devices still offline. The player could still supply images over Bluetooth. The counts do not establish that every picture came from phone storage alone.

| Playlist | Rows | Clear images | Blank | Review | Comparison |
| --- | ---: | ---: | ---: | ---: | --- |
| 5 | 58 | 47 | 11 | 0 | Remote 35 had 16 blanks. Images now appeared at rows 4, 6, 56, 57 and 58. |
| 3 | 70 | 66 | 4 | 0 | Same gaps at 29, 30, 46 and 56. |
| 82 | 116 | 81 | 31 | 4 | Opened on the first attempt. Same 31 blanks as the earlier audit. Low-detail images at 60–63 need review. |
| 2 | 991 | 725 | 265 | 1 | All 841 earlier rows matched in order with the same 225 gaps. Reached 150 more. Row 1 gave mixed readings. |
| **Total** | **1,235** | **919** | **311** | **5** | One count per row within each list. |

- Playlist 5 still lacked pictures at **17–19, 29–32 and 43–46**. Seven blanks share displayed labels with other rows. Of 42 previously pictured rows, 35 met the original strict image comparison. The other seven (49–55) had correlation above 0.99 but were darker in the earlier disabled state. That does not prove recording identity.
- Across the 311 definite blanks, 171 shared a label with another track in that playlist, 121 appeared once in both the playlist and the earlier 4,328-row Songs capture, and 19 had no identical label in that older capture. Those 19 were in playlist 82. This label comparison identifies test cases only. It does not establish that a song has a particular image or that the current Songs list is unchanged. Local rows are in `audit/blank-rows-36.csv`.
- In playlist 2, 161 of 265 blanks share a display label. The other 104 and all 31 gaps in playlist 82 cannot be explained by repeated labels alone. The Pixel was able to return from these deep lists. Reopening Playlists was sometimes necessary to regain the top of the list.
- The 24-frame header pass through 18:37 showed artwork at **108/108** ordered playlist titles, including the earlier blank titles. Toolbar movement affected one screenshot. For rows 3–4 the overlapping first frame resolves the disagreement. The earlier Pixel reference agrees at 105 positions. Recheck 5–7 in a stable frame. With that first-frame substitution, 69 of 70 available historical player references passed the image comparison. Image presence and picture identity are separate checks.
- At 18:37:34 Setup reported **3,219** saved previews. At 18:37:50–18:37:58 both devices regained their original Wi-Fi settings and validated networks, the Pixel mobile data setting was restored and Bluetooth stayed on. The DX340 Companion was not replaced. No playback, volume, download, permission, approval, lyric-file or pairing change was requested.

For reproducibility the local, ignored `artifacts/dec30-fresh/` captures include the counter log, `new5`, `new3`, `new82`, `new2` and `titles36`. They contain private library data and stay off GitHub. No physical iPhone or Watch result is inferred from these checks.
