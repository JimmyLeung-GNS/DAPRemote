# Apple Music cover audit on the Pixel and DX340

29 December 2026, Windows 11 build 26300. This follows the [earlier Windows results](2026-12-29-dap-remote.md). The owner requested a row-by-row check and chose to keep the existing permissions, Bluetooth browsing and repair controls.

**Confirmed problem.** More than a third of the exposed Songs list lacked a proper picture. The earlier 29/29 result covered a short repaired sample. It cannot establish coverage elsewhere. The prior queue sample was a different view.

**Partial physical verification.** The owner unplugged the player during the second build's playlist overview. The in-place updates had already finished. No transfer was running. Stop the current pass at the last fully measured row. No further device interaction until the player is available for testing again.

## What was actually shown

| Device and surface | Measured | Missing icon | Repeated music-note image | Other images | Coverage |
| --- | ---: | ---: | ---: | ---: | --- |
| Pixel 9a Remote 28, Downloaded → Songs | 4,328 | 1,516 | 14 | 2,798 | Start to observed end |
| Pixel 9a Remote 28, Playlists | 96 | 29 | 0 | 67 | Partial, two matching passes |
| Pixel 9a Remote 28, playlist 82 in that order | 116 | 31 | 0 | 85 | This playlist only |
| Pixel 9a Remote 29, Playlists | 74 | 27 | 0 | 47 | Partial, row 75 clipped |

Rows are observations, not counts of unique recordings. The two playlist passes overlap. Do not add the table rows to estimate library size. The adapter exposed 108 distinct playlist titles. **107 playlist interiors still need direct inspection.** The images above include low-detail and uncertain matches. A nonblank tile does not establish the right release artwork.

The phone pass used Android UI labels, row bounds and the interior of each visible thumbnail. A missing tile had over 65% of the placeholder background and fewer than 260 distinct colors. The long-press affordance and placeholder classification agreed for all 4,614 measured observations. The same repeated dark music-note graphic accounted for 14 of 17 Songs rows without credits. The remaining three showed the missing icon. The note graphic is an image supplied by the source, but does not count as real artwork.

The full Songs pass on Remote 28 used 706 stable overlapping views across the resumed run. Each join required at least two ordered matching labels with consistent geometry. Repeated observations showed no status changes. The pass reached the same end twice without a continuation. There were 3,595 distinct display labels. Of these, 474 appeared on multiple rows covering 1,207 positions. Do not fill by title alone.

## Independent player comparison

The normal Pixel control path used Bluetooth. Separately, an Android debug adapter check over USB recorded the returned order, available previews and crop counts. This was a second pass, not a capture of the original Bluetooth traffic. It used the existing permitted Downloaded surface in Apple Music 7.1.0 (1635) and did not read private downloads.

| DX340 adapter | Pages | Exposed rows | Rows with a preview | Rows without one | Planned crops returned including overlaps |
| --- | ---: | ---: | ---: | ---: | ---: |
| Songs | 449 | 4,328 | 2,800 | 1,528 | 2,801 of 2,801 |
| Playlists | 15 | 108 | 70 | 38 | 73 of 73 |

* **Songs.** All 4,328 exposed positions matched the Pixel order including repeated labels. All 1,516 phone blanks were among the 1,528 positions outside the safe crop plan. The Pixel already had pictures for the other 12. There is no evidence in these comparisons of a preview being supplied but dropped on the way to a blank row. This cannot exclude a Bluetooth fault in some other pass.
* **Playlists.** All 29 earlier missing icons and all 27 later missing icons were on rows for which the DX340 pass supplied no preview. The later run lacked six images previously present on tiles 6–8 and 14–16. This is a real difference between passes. The old cache could evict earlier entries, but there is no per-image eviction trace to prove why those six disappeared.
* **One playlist interior.** Rows 3–6, 16–19, 29–32, 43–45, 56–59, 69–72, 82–85 and 96–99 showed the missing icon. Four of the other 85 images merit review. There is no independent source comparison for this interior yet.

### Why some pictures are skipped

The DX340 exposed a 1,080 × 2,160 display at 420 dpi. The measured Songs list ran from y=528 to 2,160 with 168-pixel rows. The mini-player started around y=1,724. A page move could expose 9–10 labels but only about 6–7 safe pictures. A partially hidden row can have an accessible title even though cropping it would capture controls or another picture. The permitted layout exposed full-page scrolling and no reliable small-step or direct-position action. The adapter must keep refusing unsafe crops.

The reference pass recorded 271 full-page continuations and no fractional moves. Search eligibility dropped on encountering a non-actionable row at source position 2,644. The next 177 continuations no longer reported the eligible mode. The initial view also reported none. This exposed a separate problem in how the search capability was restored.

Do not read the raw list extent of 4,367 as a song count. Two positions preceded the exposed music rows. Another 37 gaps remain in the numbering, including 26 aligned with alphabet boundaries and 11 other positions. Seven of the latter repeat every 68 positions within one letter section. None has been verified as a missing track or as a header. The two independent passes agree on the 4,328 exposed rows. Neither proves that every SD Card download was exposed or playable.

### Image checks and limits

The first 253 Songs rows had measurements but no retained 12 × 12 RGB samples. That excluded 164 supplied pictures from pairwise comparison. For 2,636 comparable rows, 2,575 had correlation above 0.85 and mean absolute error below 27. The other 61 were flagged for review. Low-detail images can be difficult to compare. These flags are not established wrong covers.

A second comparison ranked the matching image against 1,232 distinct source preview hashes using aligned samples. The same row ranked nearest for 2,429, another 206 were within two intensity levels of the nearest, and row 4,211 was 2.039 levels behind another very similar picture by the same artist. Its correlation with the expected preview was 0.9848. All 47 comparable playlist pictures on Remote 29 ranked nearest to their reference. These tests check the supplied thumbnails. They do not authenticate a release or verify that the player supplied the correct artwork.

## Physical builds and safeguards

The Pixel 9a ran Android 17 and the DX340 ran Android 13. Wi-Fi was available on both and mobile data was on for the Pixel. This is **not a strict offline trial**. No playback, listening, volume, online lyric, storage relocation, lyric copy or permission change was part of this audit. Existing approval data for five controllers and the observed eight player bonds and one phone bond were unchanged across the installs. The two source sessions remained paused in the before and after snapshots, Apple at 25,895 ms and Mango at 26,644 ms. No store uploads or Apple device installs.

Original signing identity, installed APK and candidate were checked before each in-place update. Both packages were read back and rechecked. Subscriber checks succeeded within about four seconds of readback. The earlier hashes identify the starting builds. Signing material and personal data stay outside Git.

| Scope | Version | APK SHA-256 |
| --- | --- | --- |
| DX340 before | Companion 0.1.0 (1) | `12a8e1178fbfda0df8acd4c08d405aa8c6e72fbdf04071b5dcd26604c751eb7c` |
| Pixel before | Remote 0.2.0 (28) | `863493587daaef00d46a1e217e63502a864172c36a5b2688e4b91cbb43120ad3` |
| DX340 last installed | Companion 0.1.0 (1), page counters | `ac4f63fa5b0dcb1df430a72b3c545e7d615b42756a76664614b093d99e56cd2b` |
| Pixel last installed | Remote 0.2.0 (29) | `970bf46198202642f5b5b51f79a34a7f3d456fc2b4304f7ab3514a66dfcd4912` |
| Windows only | Companion 0.1.0 (1), eligibility | `ab740fa94f7e1eddd99c8bd7e9274e62c39b03ad8fd1f14b3a64cac90c4387eb` |
| Windows only | Remote 0.2.0 (30) release | `de8acc8f5e0d078e94397bf67c2bf984b913164ad312fdf6c6ecea3b3f4f8e97` |

## Changes by build

**Installed for limited verification.** The installed Companion added passive numeric debug page counters. Remote 29 raises the phone limit from 1,024 to 4,096 distinct list previews, from 2,048 to 8,192 row slots and to 32,768 persisted hashed links. Songs alone produced 1,232 distinct images. Existing local formats are retained. A terminal numbered Playlists view that repeats the verified suffix can now finish the list without an erroneous List changed warning. The observed final view repeated zero-based positions 102–107 with no continuation, despite the end flag being false. The special pinned first label accepts the known pair of trailing nonbreaking spaces only there. Reordered pages remain invalid.

Find missing covers can reach playlist pages through index 16, with a budget of four, two or one folder according to depth. The song plus parent return path is bounded at 24 pages with Stop and a 90-second limit. Of the 1,516 blanks, 1,443 were beyond page index 24. Restoring just the old repair path cannot cover this library.

**Built locally after unplugging.** The Companion now suspends search eligibility on the unsupported row, allowing it again only after another fully verified page. Remote 30 adds two deliberate actions using the existing Bluetooth controls and permissions.

1. At the verified end of a numbered list, **Look back → Check covers** revisits up to four previous pages per confirmation. It can expose a different set of visible pictures. Keep the phone position, validate the order and use fresh controls. Preserve the furthest verified forward depth so reopening a later playlist still has enough budget. A Stop action is available.
2. On an eligible blank Songs row, hold the picture and choose **Search downloads**. Use **All songs** to return. A result must identify the recording and the original unique slot. A late preview is accepted only on the same validated result page, within 30 seconds and under the same authorization. Context changes discard stale work. No automatic song searches or selections.

The captured inputs made 1,102 of 1,516 blank rows candidates for a targeted search. Repeated identities excluded 409, missing credits excluded three and unsuitable titles excluded two. **These are eligibility counts, not recovered pictures.** Neither repair can manufacture artwork when no safe view supplies one.

## Windows-only verification

* Flutter 3.41.4 formatting checked 15 changed Dart files. Analysis passed. The focused phone run passed 128 tests. The final selected run passed 2,181 tests across 50 suites using flutter test with no package resolution and concurrency two. The selection excluded volume and output change checks, presentation capture and the private replay. Do not add the focused count to the larger run.
* The Android host offline Gradle build and 132 selected Apple tests passed. The Remote release APK built. Both local candidates matched the original signing identities and the saved installed APKs in declared permissions and features. They were not installed.
* A private Flutter replay used the recorded page geometry, labels and preview availability with substitute image data. All 2,800 supplied Songs slots and 70 Playlists slots matched, with zero extra, lost or misassigned previews. A second test wrote 1,302 distinct substitute previews to disk, restarted the store and replayed both lists with zero new preview references. It restored the same slots. This is a software test, not a physical restart or picture recovery result.
* The private HTML report passed an isolated headless check of counts, filters, review canvases and four CSV exports. No GitHub Actions result applies to these local edits. No Mac, iPhone or Watch run was performed.

## Where to resume

Keep the ignored `artifacts/dec29-library/` directory private. The local report `Apple-Music-covers.html` filters 4,614 observations. `Apple-Music-rows.csv`, `Apple-Music-lists.csv`, `Apple-Music-playlists.csv` and `Apple-Music-position-gaps.csv` keep row, pass, 108-tile and 37-gap evidence separate. The original pass keys are `s1`, `p1`/`p2`, `p3` and `y1`. The separate adapter references are `hall1` and `h1`. Never publish these files or raw labels, screenshots, lyrics, keys or controller data.

1. When the owner reconnects, inventory both devices again. Verify the installed packages and signers against the originals before any justified in-place update. Preserve all settings and the 2,081 lyric files. Do not recopy. Keep the existing opt-ins, Mango, Apple Music SD Card downloads and backups intact.
2. Check a fresh full playlist overview to the verified end. Compare all 108 titles and positions with the reference before using playlist numbers. Treat any order change as a new baseline. Continue through the 107 remaining interiors and recheck playlist 82 after repair. Count only fully seen rows and report changed, ambiguous or unavailable entries separately.
3. Test Look back and targeted search on observed blanks, including a late eligible song and the six lost playlist images. Keep before and after evidence and measure recoveries after a cold restart with no network. Use only explicit owner-authorized browse and repair actions. Do not enable new permissions, perform automatic source reads or change volume.
4. On a Mac check signed iPhone Remote and LyricsLive 30 and Watch and launcher 15 separately. The last physical Apple record remains phone and LyricsLive 26 and Watch and launcher 14. Compare the same queue and library after restart. Keep timed bilingual lyrics, rollover, Mango time, unplugged sleep, accessories and outdoor checks separate from covers and CI.
