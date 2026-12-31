# Fresh offline artwork scan on Remote 41

31 December 2026 · Windows · Hong Kong time · [Prior Pixel scan](2026-12-30-remote38-pixel.md) · [Original 108-playlist index](2026-12-31-playlist-index.csv) · [Retry behavior](2026-12-31-playlist-retry.md)

## Phones, player and scope

- **Verified before starting.** Pixel 9a, Android 17, Remote 0.2.0 release build 41. DX340, Android 13, Companion 0.1.0 debug code 1. The installed APK hashes matched both [reviewed builds](2026-12-31-approval-test.md#builds-and-preservation-checks) in full. Both signers matched the originals. The Pixel was already on the latest numbered build. No package install, data reset, preview removal or controller setup was needed.
- **Fresh scan.** At 01:56, Setup on the connected Pixel showed 5,366 saved previews. Wi-Fi was turned off on both, and the Pixel mobile data setting was temporarily turned off. Bluetooth stayed on. At 01:57:38 the owner-authorized **Sync all artwork** confirmation was accepted with **Retry a playlist once** enabled. Progress started at zero. This was a new foreground read of Apple Music over Bluetooth and could wake the DX340.
- **Counting.** The Pixel showed 108 playlist headings without gaps, then 4,437 rows without gaps when it began the playlist contents at 02:29:29. The difference is 4,329 rows in Songs. Saved previews are distinct JPEGs, and one image can appear on many rows. A complete list can have missing pictures. A pictured row alone cannot establish that the artwork is correct.
- **Evidence.** Cumulative counts were sampled on the Pixel. Each playlist's final count is the difference between adjacent list openings where available. Counts in the middle of a list can be provisional. The comparison uses the earlier Remote 37 and 38 run in player order and excludes failed attempts. Prior partial rows are never scored as previous completions. Device logs under `artifacts/dec31-retry/` stay local.

## Interruptions and scope of the observations

- At 03:50 the Pixel paused at 81 with 10,215 checked, 840 missing and seven skipped. The phone went to its launcher. After reopening Remote, the **Deferred playlists** sheet matched all seven numbers seen in the scan. A first Resume at 03:53 did not progress. With browsing available, Resume at 03:55 rechecked the inventory and continued from the saved totals.
- The observer missed three playlist transitions from 04:02:48 to 04:07:25 while Remote kept running. Between the openings of 86 and 90, 73 rows were counted, zero gaps were added and one more playlist was deferred. The phone's next saved report identified 86. The 73 pictured rows are attributed to 87–89 as a group. Individual full scan counts, page traces and timestamps are left empty where unseen.
- At 04:08 the inventory check after a failed page on 90 was interrupted. The Pixel showed **Library access paused**. The paused report at 04:09 listed nine deferrals and 10,486 checked with 845 missing. Both interruptions coincided with the [separate physical Bluetooth experiment](2026-12-31-dx340-isolated-bond.md). That report records retention of eight existing bonds and the approval data, plus a new guest bond. This artwork check did not interact with the pairing dialogs.
- After the DX340 returned to Apple Music, Resume at 04:10 kept the saved totals. The retry option was checked again at each confirmation. Playlist 90 then failed with 96 partial rows twice. The interrupted order check is logged separately. Automatic retry was observed on the second visit. The earlier interrupted visit is excluded from the two-check rule.

## What the Pixel saved

**Completed with gaps at 04:45:17.** Setup showed 6,074 saved previews, 708 more than at the start. After stopping and relaunching only Remote while offline, the Pixel reconnected to the player by itself. The new process reported 6,074 saved previews. The totals and all 11 numbers in the deferred list agreed before and after the restart. No erase or replacement install was performed. This verifies the displayed counts and sampled images. It does not compare every pre-existing JPEG byte by byte.

| Apple Music section | Pictured | Counted | Missing |
| --- | ---: | ---: | ---: |
| Playlist headings | 108 | 108 | 0 |
| Songs | 4,329 | 4,329 | 0 |
| Songs in completed playlists | 5,812 | 6,685 | 873 |
| Albums | 633 | 1,274 | 641 |
| Artists | 116 | 169 | 53 |
| **Total** | **10,998** | **12,565** | **1,567** |

The earlier scan counted 10,597 pictured rows of 12,366 with 1,769 gaps. In this scan, after the sample at 04:42:42, the cumulative picture count stayed at 10,882 for the remaining 225 counted album rows. This does not establish why the pictures were missing. Playlist retry cannot fix missing album or artist images on its own.

## Full scan and automatic retry

**Verified on the Pixel.** The scan reached all 108 playlist interiors. It accepted 97, including 61 without gaps and 36 with at least one gap. The remaining 11 are excluded from both the row count and missing count. [All 108 in scan order](2026-12-31-remote41-index.csv). The order is specific to this player's library at the time of the test.

| Earlier deferral | Result for Remote 41 | Gaps or last observed progress |
| ---: | --- | --- |
| 33 | Finished on the first pass, 104 of 108 pictured | 4 gaps |
| 37 | Deferred | Page 21 twice |
| 40 | Deferred | Page 6 twice |
| 47 | Deferred | Page 16 then page 15 |
| 57 | Deferred | Returning to page 1 twice |
| 65 | Deferred | Page 3 then page 2 |
| 67 | Deferred | Page 5 twice |
| 76 | Finished on the first pass, 58 of 68 pictured | 10 gaps |
| 77 | Finished on the first pass, 28 of 30 pictured | 2 gaps |
| 78 | Deferred | Page 5 twice |
| 84 | Deferred | Page 8 twice |
| 86 | Deferred, confirmed in the phone report | Page observations unavailable |
| 90 | Deferred | Page 9 twice after Resume |
| 91 | Deferred | Page 5 twice |

Of the previous 14 deferrals, three finished and accounted for 190 pictured rows out of 206. They did not need a second attempt. For ten of the other eleven playlists the Pixel showed a second attempt, and the total advanced past them without a manual Skip. The report identifies 86 as having failed twice, though its second-attempt banner was not observed. No successful second attempt was observed. Page numbers in this table are the last sampled progress labels, which can lag a request. They do not identify a particular song as the cause.

**Comparison with the earlier scan.** For the 90 individually comparable playlists with unchanged row counts, 31 had fewer missing covers and 59 had the same number. Their combined gaps fell from 773 to 576 across 5,387 rows. This compares counts, without assuming every track or image stayed in the same order. Playlist 7 had 738 pictured rows both times. Its total fell from 1,026 to 1,019, so the difference is excluded from the improvement count. The 73 grouped rows are also outside that comparison.

**Remaining gaps.** Playlists 7, 2 and 38 accounted for 281, 265 and 92 missing rows respectively. Together they account for 638 of 873 playlist gaps. Playlist 93 went from 38 to seven gaps. The 108 pictured headings are a separate result from the songs within each playlist. In particular, an Apple Music preview can be a generic music-note graphic.

## Ordinary browsing after a cold offline restart

The follow-up used the Pixel’s normal playlist folders on the same offline Bluetooth link. No second full scan or individual playlist sync was started. A folder visit may wake the DX340 and supply new images over Bluetooth. The check demonstrates what an offline user can see with a connected player. It cannot isolate the phone’s cache from those new responses.

Each measured image came from the Pixel Remote. The button labels and coordinates had to match immediately before and after each capture. Adjacent samples had to agree on the order of at least two overlapping rows. Clipped and disabled tiles do not count as confirmed pictures. Counts use the last full observation of each row in each direction. No user library names or pictures are included in this report.

### Two previously incomplete lists

- **5** showed 47 of 58 on the way down. Rows 17–19, 29–32 and 43–46 appeared on the return, making 58 of 58. Each of eight repeated-label pairs showed different images.
- **31** returned to the header list during the first visit after 37 rows. The partial observation was kept separately. The fresh pass showed 65 of 84. Rows 16–19, 29–32, 43–45, 56–59 and 69–72 appeared on the return, making 84 of 84. Rows **19 and 58**, still blank in the earlier build, now showed distinct pictures from their namesakes at 1 and 33.
- Together these two had the same 30 blanks on first scroll as Remote 38. All 140 previously pictured rows on return matched their earlier Pixel samples. The comparison required the same ordered label and a 12 by 12 RGB sample with correlation above 0.85 and mean absolute channel difference below 27 of 255. The return count rose from 140 to 142 out of 142. The first-scroll delay remains.

### All 14 original deferrals, reopened one at a time

The Pixel displayed **List changed** before reaching the end of ten playlists. The message means the app could not verify the next view. It does not prove the owner changed a playlist. Their 888 labels were still readable after the controls went inactive. Of those, 825 full enabled tiles could be inspected before the stop. **572 had pictures and 253 were blank.** The remaining 63 were clipped or unobserved while enabled. These observations do not contribute to the 12,565 rows in the scan. No disabled row was selected.

| Playlist | Picture count on first scroll | On return | Rows listed | Pixel result |
| ---: | ---: | ---: | ---: | --- |
| 33 | 104/108 | 104/108 | 108 | Blank rows 19, 59, 97, 98 |
| 37 | 172/245 visible | — | 257 | List changed |
| 40 | 32/48 visible | — | 55 | List changed |
| 47 | 129/184 visible | — | 187 | List changed |
| 57 | 20/26 | 20/26 | 26 | Blank rows 3, 4, 5, 16, 17, 18 |
| 65 | 8/12 visible | — | 14 | List changed |
| 67 | 24/36 visible | — | 43 | List changed |
| 76 | 58/68 | 58/68 | 68 | Blank rows 4, 5, 6, 18, 19, 32, 44, 45, 58, 59 |
| 77 | 28/30 | 28/30 | 30 | Blank rows 6, 29 |
| 78 | 20/30 visible | — | 40 | List changed |
| 84 | 49/72 visible | — | 80 | List changed |
| 86 | 49/70 visible | — | 71 | List changed |
| 90 | 59/86 visible | — | 96 | List changed |
| 91 | 30/42 visible | — | 45 | List changed |

- **33, 76 and 77** all matched the previous label counts and the positions of repeated labels. They still showed 16 blanks in all, consistent with the new scan. On 76 an initially missing picture at 30 appeared before leaving the row. A brief loss of USB visibility before sampling 77 required a fresh check of the phone, open folder, radios and player state.
- **57** opened in ordinary browsing with 20 of 26 pictures. Both attempts at the automatic scan had failed on the return to earlier rows. The six missing positions remained blank on the way back. Ordinary scrolling and the app’s scan therefore gave different results for this list.
- **87, 88 and 89** were also visited because the individual scan transitions were missed. A separate forward scroll showed 14/14, 39/39 and 20/20. This corroborates 73 pictured rows across the group. It does not fill in unseen scan events.
- **All 108 headings** showed an image in 24 ordered Pixel samples at 06:29–06:33. All 29 prior blanks in the earlier 96-heading sample had images. All 27 previous blanks in a separate 74-heading sample also had images. The sets overlap. No entry matched the app's placeholder or the previously recorded generic note sample. This does not identify every image as the right cover.

### Restoration and evidence

**Verified at 06:33 HKT.** Setup still showed 6,074 saved previews and a connected player. Across the scan and follow-up there were 228 offline network samples with Bluetooth on. Sampling cannot establish uninterrupted isolation between readings. Over the 70 health samples during the scan, the Pixel ranged from 27.7 to 28.2 °C and the DX340 from 34.0 to 36.0 °C. Both were on USB power. The Pixel data switch was restored, along with Wi-Fi and validated connectivity on both devices. The Pixel had no mobile data subscription. The monitored APK hashes, Pixel installation and permission markers, and Companion accessibility selections matched the initial checks. Both media sessions reported paused at the last check.

ADB was used for the Android checks. The local audit kept the original counters, confirmations, foreground interruptions, the two final receipts, checks of the radio settings and the first and return Pixel results. The local scripts `completion41.py` and `export41.py` in `work/dec31-retry` reconcile the counts against the pre- and post-restart reports. The linked index uses blank fields when a list could not be counted, plus separate columns for partial observations. Playlist and song names, device identifiers, screenshots, signatures and owner files are excluded from the shareable index. For the ten interrupted views, `partial_blank_positions` and `unassessed_positions` separate actual blank tiles from rows that could not be inspected.

## Local changes after build 41

A repeated song that also had one repeated outer neighbour across two pages could prevent the shared phone app from checking unrelated covers later in the list. The display-only logic now keeps such a join provisional. The shared song must occur once in each adjacent view and have unique neighbouring pairs. A separate return view must span the entire five-row pattern, and the return must reach the original numbered opening. The shared row remains ineligible for a guess. No playback, permission, transport or store code changed in this fix.

**First local check, before the remaining changes below.** Flutter 3.41.4, `flutter analyze --no-pub` clean, `flutter test --no-pub --reporter expanded --concurrency=5 --timeout=5m` passed 2,877 tests, including 11 added cases. Seven new cases failed before the fix in an isolated copy. Cases include an interrupted return, changed recording, repeated pairs, late changes in order, insufficient overlap and missing opening positions.

Two anonymized page layouts based on the 991 rows of playlist 2 reproduced 265 missing covers before the fix. With generated images supplied on return, the same two simulations restored 238 and 243 of those gaps respectively after a simulated restart. The restarted simulations still had 34 and 29 blanks overall, including seven outside those original gaps. Without new pictures both recovered zero. All ten supplied, clipped, unchanged, altered and stopped simulations passed their checks. These are modelled page sizes. They do not establish the actual player viewport or explain every physical gap. The source change is separate from the installed Pixel build. No CI, iPhone, Watch, listening, playback, volume, lyric, store or background-sleep result is claimed.

### Remote 42 candidate

**Built locally, not installed.** The Pixel results above are for 41. The follow-up is shared Android and iPhone code for downloaded Apple Music playlists. The changes affect the display of covers. They give no new playback rights, change no permissions and start no reads in the background.

- A final scroll can show the same songs again, or uncover a wider view of the ending. Remote checks the complete numbered start and overlapping pages. An exact repeat of the last window needs at least five distinct rows and unique ends. It can supply a picture without adding songs. A wider version of the same ending with one changed label is rejected.
- For repeated titles at the end, the app checks the surrounding order and, in the ambiguous cases, requires distinct locally verified JPEGs in matching positions. It ignores incoming pictures for ambiguous repeated rows, including delayed bytes. A confirmed unique row can keep a picture under its original display position.
- A page boundary that ends with the same pair twice needs independent evidence across all four repeated rows and two neighbours on each side on the return. No picture is assigned to those four uncertain positions from this evidence.
- Playlist 57 failed near the opening. A final return can now land immediately before an already checked return window. This requires a complete, unique forward walk, the exact numbered opening, two different matching saved pictures and no gap between the windows. Changed labels, repeated controls, a changed source or a changed order fail the check.

### Local comparisons with generated pictures

The two code copies came from the local build directories. The 41 APK there matched the installed release SHA-256. We checked both Dart source copies against their respective build folders, used the same test bridge and generated different JPEG hashes for different positions. Neither these comparisons nor the device scan identify the provider’s intended artwork for every row.

The models used the relative order of repeated labels, observed row counts, partial views and blank positions for the 14 lists above. The ten interrupted views contributed 253 known blanks. Lists 33, 76, 77 and 57 added 22, giving **275 target positions**. The model assumes the 63 unassessed positions have pictures. It makes no claim about those physical rows. The widths, overlaps and return paths are assumptions. Two alternatives for the same library share the same 275 targets.

First, for each list we offered the simulated single-playlist check generated pictures for the missing positions on the way back. After opening a new Remote from disk, ordinary forward scrolling supplied only references for the previously pictured positions and no new JPEG bytes. The last two columns count targets visible on their first appearance and across the fully loaded lists. A rejected final view contributes no final pictures to that comparison.

| Model | Playlist checks finished | Reopened lists reaching the end | First appearance | After loading the list |
| --- | ---: | ---: | ---: | ---: |
| 41, one-row overlap | 4/14 | 5/14 | 36/275 | 41/275 |
| 42, one-row overlap | 14/14 | 14/14 | 147/275 | 248/275 |
| 41, two-row overlap | 6/14 | 7/14 | 56/275 | 75/275 |
| 42, two-row overlap | 14/14 | 14/14 | 142/275 | 262/275 |

The separate comparison for 5 and 31 still reproduced the first-scroll delay. With one-row overlaps the 30 earlier blanks were all blank on first appearance and all present after the lists loaded. With two-row overlaps, 29 of 30 were present at the end. The app cannot infer the later order of songs from the first page.

**Limits and negative tests.** When the simulated player clipped its return pictures, 42 recovered 212 or 220 of the 275. With no new pictures for missing rows it recovered zero. Without even the original picture references on reopening, the app could not confirm the last window on 37, 40, 47, 65, 67, 86 and 91. In the 288 ordinary-browsing cases for each version, every displayed hash was checked against the supplied row. Changing the target song never showed the old song’s picture. A changed return order and stopping the read added no target pictures.

**Other page sizes.** Thirteen layouts, excluding the distinct return case on 57, were each tested with three ending widths and two overlaps. With distinct matching pictures, 42 finished exactly 72/78 forward checks, up from 33/78 on 41. One ending on 78 had been counted as ten extra songs in the older model. The candidate never counted extra rows in 624 variations. Some cases were rejected or needed a separate return. Forward checks alone do not establish recovery.

**Full-library retry.** In 24 simulated runs we used 108 headings, the 14 modelled playlists and simple placeholder lists for the others. Both overlap widths were checked with and without row numbers on an earlier return. Returning numbers reduced gaps in the model. Forcing the same 11 failures twice produced exactly those 11 numbers after a restart, with all partial counts excluded. When the second try succeeded, the app counted the rows once. A mix of recoveries and failures kept just the failures. Stop or an order change during verification prevented a retry. No automatic read started on restart.

**Upgrade rehearsal.** A generated 41 store contained 6,074 distinct test pictures, 10,998 row links and a finished report with 11 deferrals. The code for build 42 loaded every association, added 111 more pictures, then reloaded 6,185 with the original hashes and report intact. A different player could not use the same associations. This used synthetic files on Windows. The Pixel’s private pictures were never copied out for this test.

### What the simulated update could recover

**Simulation only.** The upgrade and recheck columns count previously blank positions with a picture after scrolling to the end. The one-row and two-row headings describe how much the adjacent pages overlapped. The app reopened the same synthetic library from disk with the new code. An upgrade alone let it finish scrolling all 14 lists using the previously supplied picture references. It did not fill any more of the known blanks until a new read supplied more pictures.

A second rehearsal started from independently generated 41 stores. It used the phone’s actual list of known artwork references for each page. The responder sent the JPEG when a matching reference was absent. After rechecking and restarting, the result matched the fresh 42 run on each of the 14 lists. The app used only the simulated Bluetooth bridge. Physical recovery rates may differ.

| Playlist | Known blank positions | Upgrade only, one row | Recheck, one row | Upgrade only, two rows | Recheck, two rows |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 33 | 4 | 3 | 3 | 2 | 2 |
| 37 | 73 | 0 | 62 | 0 | 67 |
| 40 | 16 | 0 | 16 | 0 | 16 |
| 47 | 55 | 0 | 51 | 0 | 55 |
| 57 | 6 | 3 | 6 | 3 | 6 |
| 65 | 4 | 0 | 4 | 0 | 4 |
| 67 | 12 | 0 | 11 | 0 | 11 |
| 76 | 10 | 8 | 8 | 10 | 10 |
| 77 | 2 | 1 | 1 | 1 | 1 |
| 78 | 10 | 0 | 10 | 10 | 10 |
| 84 | 23 | 0 | 20 | 22 | 22 |
| 86 | 21 | 0 | 18 | 0 | 19 |
| 90 | 27 | 26 | 26 | 27 | 27 |
| 91 | 12 | 0 | 12 | 0 | 12 |
| **All 14** | **275** | **41** | **248** | **75** | **262** |

**Why the reference check matters.** On the model of 57, the old code rejected the return with positions 3–5 before it could store those three pictures. A test responder that assumed sending an image once made it available forever supplied only references. Three gaps remained. With the actual list of known images, all three were sent again and appeared on restart. Whether the player can supply them at those exact positions still needs a device check.

### Investigating the separate album gaps

**Recorded counters.** The prior Pixel run reached 632 pictured albums out of 1,053 at 00:29:21, page 219. The remaining 221 counted rows added no pictures. Build 41 reached 633 pictured out of 1,049 at 04:42:42, page 218. Its remaining 225 rows added no pictures. These are differences between samples. They do not identify the first failing row or prove that Apple Music lacked artwork.

**Local tests.** With pictures supplied, both builds loaded all 1,274 synthetic album rows and displayed them again from disk. Even with positions omitted late in the list, the same ordered pages restored all pictures after restart. When the model withheld pictures for the final 225, those 225 stayed blank. A separate Kotlin layout check on the JVM accepted all 1,274 positions for a fully visible example tile and rejected 3,822 clipped, obscured or mismatched cases. These checks found no limit based on the album number alone. They cannot verify the real tile layout or what Apple Music or the DX340 actually supplied.

**Next diagnostic.** During an authorized Albums check, compare the existing Companion preview counters on both sides of pages 216–221 and near the end of Albums. Match the page, row count, planned and sent row indices, capture status, image references and JPEG count to the Pixel counters. Missing planned rows, failed captures and received but unlinked references require different fixes. Do not collect song names, pixels or private Apple Music data for this comparison.

### Local build and verification

| Check | Result |
| --- | --- |
| Flutter 3.41.4 | `dart format --output=none --set-exit-if-changed` on ten files and `flutter analyze --no-pub` passed. |
| Phone tests | `flutter test --no-pub --reporter expanded --concurrency=5 --timeout=5m` passed 3,053 tests on the build snapshot. The final run passed **3,057 tests**, including four new cases for retries with more than one page of folders. Only that test file changed after the build. The 255 other inputs in the build snapshot were identical. |
| Android release | `flutter pub get --offline --enforce-lockfile` and `flutter build apk --release --no-pub` passed. Version 0.2.0 (42), SHA-256 `497f07ee45ee09fa35b14ae3ab5deebfff6750ac94c3ef40c7f78a499ab6bee2`. Package, signer, launcher, required features and permissions matched 41. Android privacy checks passed. |
| Android lint and controller | The first lint run reported two unescaped Windows drive letters in the isolated generated `local.properties`. After escaping them, offline `:app:lintRelease` passed with five warnings about resource versions, an unused icon, monochrome artwork and a Kotlin extension. All 37 `:controller-core:testReleaseUnitTest` cases passed. The app and core BLE release unit-test tasks had no source tests. The APK hash stayed the same. |
| Apple version metadata | Eleven Python checks passed. Phone and LyricsLive target 42. Watch stays at 15. No Xcode build, signing or Apple device test. |

The local APK is at `work/a42/phone/build/app/outputs/flutter-apk/app-release.apk`. Local verification records are in `artifacts/dec31-retry/`. These include `final-remote42-tests.log`, `remote42-checked-compare.json`, `normal-browse41.log`, `normal-browse42.log`, `stress42-corrected.log`, `library42-tested.log` `existing-aprobe.log`, `rehearsal-aprobe.log`, `cold-grid41.log`, `cold-grid42.log`, `GridPosition.log` and the two upgrade logs. Earlier experiments are separate. In particular the old 41 model never reached the reverse check on the two 991-row layouts. Four assertions that expected a stop or change during that return consequently failed on the old model. The equivalent 42 checks passed. In the full-library test harness the overview must finish paging before the order check. The corrected run also checks that a finished report is retained only when there are deferrals. The local interactive report `artifacts/dec31-retry/offline-playlist-audit.html` was checked at widths from 320 to 1,365 pixels. Its figures cover the physical run only.

### What still needs a device

1. With the owner’s authorization, compare the new APK to the live signer and build before any in-place update. Keep the existing preview store, approvals, permissions, player app and music intact. Check the saved count and deferred report before starting any new scan.
2. With Bluetooth on and internet off, compare the same playlist order after restarting Remote. Check first and return views of 5 and 31, the return to the opening on 57, repeated pairs on 37 and the end of 78. Record the other eight deferred lists too. Check 33, 76 and 77 for the 16 remaining gaps. On 7, 2 and 38, compare the counts against the 638 missing images observed on 41.
3. A full recheck requires a fresh confirmation and can wake the player. Record each automatic retry, then compare the finished report with the saved report after restart. Keep Albums and Artists separate. The phone changes do not establish recovery of those sections.
4. Repeat on the signed iPhone Remote using a Mac. Compare the same ordered rows. The two phones have independent artwork stores.

No change was pushed or deployed during this follow-up. No new CI or physical 42 result is claimed.
