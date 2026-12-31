# Remote 42 on the Pixel 9a · offline Apple Music artwork

31 December 2026 · Windows · Hong Kong time · [Previous physical scan](2026-12-31-remote41-artwork.md) · [Previous playlist index](2026-12-31-remote41-index.csv)

## Update and preservation

The Pixel 9a on Android 17 started on Remote 0.2.0 build 41. Its installed APK matched the verified 41 archive byte for byte. Remote 42 matched the original signing certificate, package, launcher, required features and permissions. The project’s release manifest check passed. The DX340 on Android 13 still had the original-signed Companion 0.1.0 debug build 1.

| Package | Verified SHA-256 |
| --- | --- |
| Remote 41 before update | `c15dcd6bd6b4d9d46118ce638011e558344f1095ce20f6d936ad58e1d4b0befd` |
| Remote 42 installed | `497f07ee45ee09fa35b14ae3ab5deebfff6750ac94c3ef40c7f78a499ab6bee2` |
| Companion, left installed | `6c5a1a99d933e998cf5047d7a68c66befe572a8b360495ba9810d7a232070d80` |

At 08:33 the authorized Pixel update succeeded with `adb install --no-incremental -r`. The installed package hash matched the checked APK. The first-install and data-directory markers, runtime permission flags and Bluetooth bond count matched before and after. Remote reconnected to the DX340 without another approval. Setup showed **6,074 saved previews** immediately before and after the update. There was no uninstall, app data reset or cover clear. This checks retention through the app and installation markers. It does not compare every private JPEG byte.

## Fresh check

At 08:34 both devices had Wi-Fi off and Bluetooth on. The Pixel mobile data setting was temporarily off, with no active SIM subscription. Neither device reported a default route or a validated network. Before starting over, Remote 42 displayed the old scan result with 12,565 checked, 1,567 missing and 11 skipped. The deferred sheet matched **37, 40, 47, 57, 65, 67, 78, 84, 86, 90 and 91**.

At 08:35:32 the owner-authorized **Sync all artwork** started with **Retry a playlist once** checked. The Pixel showed zero checked and zero missing. This is a fresh foreground browse of downloaded Apple Music content over Bluetooth. It can wake the DX340. The first 108 playlist headings reported zero missing. Songs inside those playlists are counted separately.

**Finished with gaps at 11:05:58 HKT** after 2 h 30 min 26 s, without a manual pause, resume or skip. Both music sessions reported paused before the app restart. There were no cache warnings in the sampled progress. The table counts rows in the scan, including repeated songs or pictures. The five deferred playlist interiors contribute no rows.

| Section | Checked | Pictured | Missing |
| --- | ---: | ---: | ---: |
| Playlist headings | 108 | 108 | 0 |
| Songs | 4,329 | 4,329 | 0 |
| Songs inside completed playlists | 7,164 | 6,222 | 942 |
| Albums | 1,274 | 633 | 641 |
| Artists | 169 | 116 | 53 |
| **Total** | **13,044** | **11,408** | **1,636** |

**Offline restart verified at 11:08.** The app showed **6,092 saved previews** twice before restarting and once after, up 18 from the update. The new Pixel process reconnected automatically. The completion receipt and list of five deferred numbers agreed before and after the restart. The change in saved previews is a net count. It cannot identify which song rows gained an image.

## The 11 playlists deferred by Remote 41

**Observed on the Pixel by 10:37.** Six completed on their first pass with 410 pictured rows out of 476. The phone checked the playlist order twice for each of the other five, retried it once and continued automatically. Their provisional totals dropped out of the counters. There was no manual skip. Each completed list's totals come from the difference between adjacent playlist openings. A picture count includes repeated images and cannot establish the identity of every cover.

| Playlist in player order | Scan on Remote 42 | Pictured | Missing | Last sampled progress on failed attempts |
| ---: | --- | ---: | ---: | --- |
| 37 | Deferred | — | — | Page 21 both times |
| 40 | Completed | 46/55 | 9 | — |
| 47 | Completed | 161/187 | 26 | — |
| 57 | Deferred | — | — | Returning to page 1 both times |
| 65 | Deferred | — | — | Page 3 both times |
| 67 | Completed | 42/43 | 1 | — |
| 78 | Completed | 29/40 | 11 | — |
| 84 | Completed | 65/80 | 15 | — |
| 86 | Completed | 67/71 | 4 | — |
| 90 | Deferred | — | — | Pages 9 and 8 |
| 91 | Deferred | — | — | Page 5 both times |

The last sampled progress can lag the actual request. Playlist 86 dropped from 22 provisional gaps to four by completion. On 47 the count fell from 55 to 26. The phone passed 81 without the interruption seen on 41. Playlist numbers 87, 88 and 89 were individually observable this time, with 14, 39 and 20 rows respectively and no gaps. Their prior combined count was 73.

## All playlist interiors

The Pixel started the first playlist at 09:06:32 and opened Albums at 10:52:13. It showed all 108 playlist openings in order, including the five second attempts. The scan completed **103 out of 108 playlists**. Of those, 61 had no reported gaps and 42 had one or more. The 103 completed lists contained **6,222 pictured rows out of 7,164**, leaving **942 blank**. The other five lists are excluded from both numbers. The same recording showed 4,329 of 4,329 pictured in the top-level Songs list. A song can occur in several playlists.

| Comparison with Remote 41 | Rows on 42 | Missing on 41 | Missing on 42 |
| --- | ---: | ---: | ---: |
| 93 individually comparable playlists, same row counts | 5,593 | 592 | 592 |
| Playlist 7, previously 1,019 rows | 1,022 | 281 | 284 |
| Playlists 87–89 combined | 73 | 0 | 0 |
| Six newly completed playlists | 476 | Excluded | 66 |

Every one of those 93 lists had the same gap count on the two builds. This comparison does not prove identical row order or that the same positions stayed blank. Playlist 7 still had 738 pictured. The three largest gap counts were on 7, 2 and 38 with 284, 265 and 92 respectively. They account for 641 of 942 blanks. Playlists 5 and 31 reported 58/58 and 84/84 pictured. Playlists 33, 76 and 77 reported four, ten and two blanks.

## Album diagnosis on the physical player

Albums finished at 11:04:53 with **633 pictured and 641 missing out of 1,274**, the same totals as on 41. The two scans agreed at all 95 common sampled row counts. The first 42 sample at 633 pictured was page 220 with 1,059 rows counted. The next 215 counted rows added no pictures. On 41 the first such sample was at 1,049 rows. Different observation intervals make the exact cutover uncertain.

The existing Companion debug counters covered only pages the phone was already requesting. The samples contain integer counts, layout flags and row positions. There was no second library request or separate read of the Apple Music screen. A phone progress label can lag the service by a page. These page numbers use the service index plus one.

- On service pages 7, 94, 143, 175, 196, 205, 211 and 216, the player returned all 22 planned references across the eight samples. Page 44 was still pending and is excluded.
- On service pages **221, 223, 226, 236, 244, 250 and 258** the player listed 36 row occurrences, requested previews and **planned zero crops**. These were nonterminal pages with navigation taking 845–1,383 ms. The service marked them skipped. No image was available to send from these plans.
- In Artists, service page 4 then returned all seven planned references including six JPEGs.

This places the failure for those sampled album pages before image transfer. The counters do not identify which layout, safety or readiness check rejected them. Keep the existing window, identity and clipping guards. The next useful player diagnostic is a count of reasons for empty plans, tested on synthetic geometry first. A longer Bluetooth wait alone cannot recover images the player never prepared.

## Ordinary browsing on the Pixel after restart

The Pixel and DX340 remained offline with Bluetooth on. The phone reopened Apple Music through the Remote library. Browsing can wake the player and receive fresh previews. It tests what a user sees with an offline player connected. It cannot isolate the phone cache from new Bluetooth responses.

### All 108 headings and all 11 target interiors

From 11:08 to 11:11, **108/108 headings** on the Pixel showed pictures in 24 ordered samples. All matched their earlier Remote 41 samples visually. This included the 29 blanks from the older 96-heading sample and 27 blanks from the separate 74-heading sample. Those sets overlap.

Between 11:13 and 12:31, I reopened each of the 11 playlist folders on the Pixel. All six that completed the scan also opened fully. They showed **404/476** pictures on the way down and **410/476** on the way back. Playlist 57 opened fully as well, despite failing both attempts during Sync. Four other lists became disabled with **List changed**. Their last enabled rows were counted separately from their disabled tails.

**74 of 259 known blanks now showed pictures and 185 remained blank.** This compares the same enabled positions that were blank on 41. Of the 74 recovered rows, 68 had a picture by the last observation on the first scroll and six more appeared on return. All 74 came from the six newly completed lists. The five deferred lists still had all 122 of their known blanks. Of the 592 previously pictured rows on 41, 580 could be compared on both runs and all 580 still showed visually matching pictures. The other 12 were outside the enabled samples. Each previously blank position was checked, including the extra visit described below.

| Playlist | First pictured / checked | Return pictured / checked | Earlier blanks now pictured | Earlier blanks still blank | Outcome |
| ---: | ---: | ---: | ---: | ---: | --- |
| 37 | 174/247 | — | 0 | 73 | Disabled, 257 listed |
| 40 | 41/55 | 46/55 | 7 | 9 | Five more on return |
| 47 | 161/187 | 161/187 | 29 | 26 | Three filled during first scroll |
| 57 | 20/26 | 20/26 | 0 | 6 | Scan failed, normal browsing worked |
| 65 | 2/5 | — | 0 | 4 | Disabled, 14 listed. Separate visit reached row 6 |
| 67 | 42/43 | 42/43 | 11 | 1 | Row 32 still blank |
| 78 | 29/40 | 29/40 | 1 | 9 | Two more blanks beyond the earlier sample |
| 84 | 64/80 | 65/80 | 8 | 15 | Row 29 filled on return |
| 86 | 67/71 | 67/71 | 18 | 3 | One more blank beyond the earlier sample |
| 90 | 60/87 | — | 0 | 27 | Disabled, 96 listed |
| 91 | 24/36 | — | 0 | 12 | Disabled, 45 listed |

The first visits measured 877 of 914 positions across the 11 lists. In playlist 65 the first visit reached row 5. A slower, separate visit verified that rows 3–6 were all blank before the list changed again. This adds one measured position. With that additional observation and the return passes, 690 of 878 checked positions had pictures and 188 were blank. The three blanks outside the original 259 were rows 31–32 of playlist 78 and row 71 of 86. The remaining 36 positions were clipped or disabled and have no usable visual result. The lengths and repeated-label patterns of the four disabled lists agreed with 41.

On 40 the late images were at 16, 17, 29, 30 and 43. On 47 rows 30, 83 and 96 changed from a blank icon to an image before leaving the view. A local test guard initially treated part of a song name in a nine-pixel-high clipped row as a loading notice. A verified match with row 149 of the completed forward pass let the test resume with overlapping rows. The app itself stayed on the correct playlist.

### Five repeat checks

From 12:31 to 13:01 the Pixel visited five more lists. All five opened fully. Every first-scroll blank was in the same position as on Remote 41. All pictured positions on the earlier return through 5 and 31 matched the new return visually.

| Playlist | Pictured in scan | Pictured on first scroll | Pictured on return | Rows still blank |
| ---: | ---: | ---: | ---: | --- |
| 5 | 58/58 | 47/58 | 58/58 | None |
| 31 | 84/84 | 65/84 | 84/84 | None |
| 33 | 104/108 | 104/108 | 104/108 | 19, 59, 97–98 |
| 76 | 58/68 | 58/68 | 58/68 | 4–6, 18–19, 32, 44–45, 58–59 |
| 77 | 28/30 | 28/30 | 28/30 | 6, 29 |

The 30 first-scroll placeholders on 5 and 31 filled when scrolling back. Rows 19 and 58 of playlist 31 were among them. On the way back all eight pairs of identically labelled rows on 5 showed distinct pictures. On 31, 29 of 30 such pairs showed distinct pictures and one pair looked similar. Copying artwork to another row by visible text alone would risk assigning the wrong image. The other three lists still had all 16 gaps.

### Large playlists

**Playlist 2.** At 13:53 the Pixel finished the return through all 991 positions. The same 265 rows stayed blank on both passes. All 726 pictured rows matched their previous Remote 37 samples visually. The 126 groups with the same label and more than one pictured row each contained different pictures. A total of 101 blanks shared a label with two or more images that differed.

In four sampled forward windows on this playlist the player sent references for all 39 planned positions among the 52 newly counted rows. The Pixel showed pictures at all 39. Ten of the 13 rows outside those plans stayed blank at positions 149–151, 281–284 and 945–947. The other three, 43–45, showed pictures. Neither the on-device counters nor this comparison reveal where the three extra pictures came from.

**Playlist 3 provides a comparison.** All 70 labels in this list matched the first 70 on playlist 2 in order. On both lists the Pixel showed the same 67 pictures and three blanks at rows 29, 30 and 56 on the first scroll. On the return, 56 gained a picture only in playlist 3. All five neighbouring pictures on either side of row 56 matched between lists. The two lists can give different results even with the same visible sequence. The label and surrounding pictures alone do not prove that the missing cover belongs to the same recording.

The playlist headings became unavailable while navigating to 7 after leaving 3, and again before opening 12. The Remote showed **List changed**. Reloading the playlist headings and checking the order again allowed the Pixel to open the intended folder each time. These were ordinary browsing reloads, separate from the five retries during Sync.

**Playlist 7.** Sync reported 738/1,022 pictured. Between 14:00 and 14:51 the Pixel showed 738 pictures and 279 placeholders among **1,017 labelled positions** on each pass. All 738 pictures matched on return. A check of the row boundaries in 176 forward and 181 reverse samples found four spaces between labelled buttons in both directions, equal to six song rows in height.

I revisited that section at smaller scroll increments. During the first attempt the PC lost the Pixel's USB transport after 12 samples. ADB then detected the phone again. The Remote process ID was unchanged, both players were paused, both devices were offline and the list was back at its beginning. I kept that interrupted visit separate and started the comparison at the top again. It did not interrupt or restart Sync.

Between 15:23 and 15:26, 19 observations confirmed six enabled rows with **empty accessibility labels**. The screen showed **Untitled** with the standard music-note placeholder on each. Each of the six was measured at least three times between the same neighbouring rows. The six visible positions were **183, 195, 196, 198, 200 and 201**. This brings the combined visual count to **738 pictured and 285 blank in 1,023 rows**. The first and return columns of the index retain the original labelled counts. The visible columns include the six extra positions and shift subsequent row numbers accordingly. No audio or playback controls were used to identify them.

The scan and the ordinary visit therefore differ by **one blank row**. Different earlier scans also reported different lengths. Neither number establishes the actual number of distinct recordings in the playlist. The closer check also found two places where the same suffix moved from one label to the next, at visible positions 218–219 and 238–239. The title portions were unchanged and the images at each position were very similar (correlation above 0.99). These findings warrant checking how title and artist nodes are grouped at page edges. No inferred position or title was written back to the player or the phone.

**Playlist 12.** Both passes left the same 32 positions blank. At 111 and 125 the missing pictures were near page boundaries. Rows 129–158 instead formed an uninterrupted run of 30 blanks. All 30 labels included a live performance designation. None appeared verbatim in the older, separate 4,328-row Songs sample. The current Sync counted 4,329 Songs rows and did not record their titles. This cannot establish whether those exact recordings were available under Songs or whether the source had offline art for them. Silently substituting a studio recording's cover would be unreliable.

### How the Pixel checks were counted

The phone's library labels and bounds had to match immediately before and after each image sample. Adjacent samples needed at least two matching rows in order. Each direction used the last fully visible, enabled observation of each row. To compare with the previous run, the ordered labels and their digests had to match. A matching picture required correlation above 0.85 and mean absolute channel difference below 27/255 on a 12 × 12 RGB sample. Low-colour candidates were checked separately. Blank tiles in the 11 lists also matched the two previously measured placeholder renderings exactly. No disabled or clipped cover counts as a usable picture. These checks cannot verify artwork against the original album masters.

## Where the gaps appear

**Observation on the first 16 lists.** For each sampled forward page change, I used the cumulative number of songs in the current playlist immediately before the next request. I checked the last four positions in that prefix and the following position. I excluded the final list count. The phone's displays during Sync and an ordinary visit can divide a list differently, so this is a check of the pattern by position.

Of 1,226 measured positions, 455 fell in those five-row bands. They contained **200 of 204 persistent blanks** and **all 36 rows that filled on return**. The other four persistent blanks were row 29 of 30 on 77 and rows 69–71 of 71 on 86. This rule was chosen after seeing the initial samples. The other lists need to be evaluated separately.

**Player counters during Sync.** The 25 finished forward samples, including retries, all reported whole-page scrolling and no numbered row positions. Across those samples the DX340 selected 226 previews for 308 row occurrences. All 226 selected rows had outgoing references, 62 with JPEG bytes. References can point at saved images. In the 14 samples with 14 or 15 rows apiece, only nine or ten rows per sample were selected. Each other row would need another source of artwork, such as a previously verified saved link or a different view of that position. These samples do not establish that Apple Music itself lacked a picture.

## Separate local diagnostics

**Empty labels in playlist 7.** The physical scan showed 79 distinct forward page counters after the opening and no sampled return through this playlist. In the installed source snapshot, an empty track title cannot establish an identity for the return, even if the other titles are present. The player also requires a nonempty matching title before cropping an image.

In a separate 30-case Flutter test, the simulated player had 49 tracks. One or both of rows 9 and 33 could supply a picture only on the return. A valid row, a missing artist alone, a disabled row with valid text or a literal nonempty title of “Untitled” allowed recovery of those unrelated covers in all 12 cases. One or more empty titles in the opening or middle prevented any return request in 15 cases. Those scans still finished with the blanks. Three cases with missing row keys failed as expected. This explains how missing metadata could suppress a return on 7, without proving the contents of its actual Bluetooth replies. Keep empty titles ineligible for artwork matches and never borrow an adjacent song's picture.

**Playlist 57.** On both physical attempts the last sampled reverse page showed four unnumbered rows with one reference and no new JPEG. The forward counter had shown five rows at the opening. A separate 18-case Flutter test using generated pictures reproduced the rejection of a four-row return with one picture. The exact numbered opening with two matching distinct pictures succeeded in that model. A moved song, unexpected parent, changed picture or interruption did not pass. A code change based on the simulated five-row opening alone would miss the shorter physical return.

**Endings of 37, 65, 90 and 91.** The phone showed a group of similar images near each disabled ending. In an independent 13-case Flutter check I used repeated-label patterns, sampled page sizes and generated pictures. For models of 37 and 65, distinct known pictures could verify the last page. Giving all those positions a shared picture failed. The model of 91 failed even with distinct pictures at the estimated positions. The model of 90 accepted the shared version, leaving its physical failure unexplained. The generated pictures, unobserved page boundaries and overlap widths are assumptions. The checks cannot determine the exact cause of a live rejection.

A follow-up varied the last window from six rows to the smaller of 13 and the preceding window size in 28 tests. With shared pictures, 37 accepted widths 6, 7, 10, 12 and 13. Playlist 65 accepted none. Playlist 90 accepted widths 8–11. Playlist 91 accepted 7, 10 and 12. Changing one of the last songs was rejected in all 28 cases. This makes the size of the last two pages and the number of distinct, verified matches useful diagnostics. Only for 37 did we observe the actual last window size among these four during Sync.

**Playlist 2.** I tested whether merely receiving every missing picture would be enough. The simulated library had 991 rows, 583 distinct labels and the 265 observed gaps. The test assigned invented labels and generated JPEGs, preserving the pattern of repeated labels. It used the 75 observed forward counts, a five-row opening, one row of overlap on the intermediate pages and the observed final nine-row window. I modelled the return because the player's counters did not identify its exact song positions.

The first seven tests included controls for supplying the pictures on the forward visit, withholding them, and using unique or repeated song identities. The direct control left no gaps. When every song had a unique label, pictures from Songs also filled every gap. With the repeated labels, even offering all 265 images on the return left all 265 unused in one alignment. A further 24 variations showed that the placement of the return windows mattered.

For a narrower check, each of 24 modelled returns used 14- or 15-row intermediate windows, matching the three sampled return sizes of 14 where observed. The same number of wider windows fell earlier, later or more evenly along the list. All the successful returns ended at the numbered opening.

| Modelled result | 16 alignments | Other 8 alignments |
| --- | ---: | ---: |
| Missing after offering all 265 pictures | 265 | 31 |
| Missing with fewer pictures near the edges | 265 | 41–56 |
| Visits rejected after changing a song during the return | 16/16 | 8/8 |

I added diagnostic prints to an isolated copy for eight of the cases and compared the results with the unmodified runs. All eight agreed. The model held five joins for confirmation at positions 72, 85, 536, 549 and 974. In one case **one unconfirmed join at 85 prevented 198 pending pictures from being saved** even after reaching the numbered opening. In another case all five joins were independently confirmed and 234 of the 265 pictures were accepted. The eight most successful alignments above placed each of these five positions in a return window with at least two neighbours on either side.

This gives a possible explanation for a successful scan with many blanks. It does not establish which windows or images the live player supplied. A useful next diagnostic would count unconfirmed joins, unmatched positions and pending images discarded during the return, without storing song names or changing the matching rules.

All 72 checks of these 24 returns passed after correcting the test's own expectation. The return revisits positions 1–983. The final eight were already seen on the way down. The initial 24 full-picture cases had incorrectly expected the return itself to revisit all 991 positions. The corrected test checks that all 265 blanks are included and that the combined pass sees all 991 pictures. No app source changed for this correction.

These local checks used the Remote 42 Dart source snapshot and a simulated Bluetooth bridge. They made no device requests and are separate from the phone results and GitHub Actions.

## Stopped for handoff at 15:38 HKT

**Verified offline.** The scan finished before the unplug request. Local checks reconciled 2,258 progress samples and 313 paired offline observations with the [108-playlist index](2026-12-31-remote42-index.csv). Use the scan columns for Sync. The separate `visible_*` columns describe the last usable observations in ordinary browsing after restart. The two sets overlap and must not be added together.

| After restart | Direct observation |
| --- | --- |
| 22 playlists revisited | 18 complete in both directions and four changed before the end |
| 3,642 usable rows in these visits | 2,834 pictured, 808 blank. Includes the six extra unlabelled placeholders observed in playlist 7. |
| 13 and 15 | 105/120 and 29/34 pictured on return |
| 17, interrupted | The first scroll from 15:33:16 to 15:37:54 showed 130/172 pictured. The 42 blanks are recorded in the separate interrupted columns. Only rows 148–172 were revisited in reverse, with 18 pictures and seven blanks. |

**Incomplete.** The owner requested unplugging during the return through 17. Its four reverse samples end at 15:38:28. This partial check is excluded from the 22 visits. Of 42 completed playlists with scan gaps, 15 have full post-restart checks. Recheck 17 in both directions, then 20, 38, 39, 42, 43, 46, 48, 50, 51, 56, 58, 59, 60, 61, 64, 71, 80, 82, 83, 93, 96, 97, 98, 101, 102 and 106. The five Sync deferrals remain a separate issue. Confirm the same playlist order and row identities before comparing a later session. Do not clear previews or restart Sync to resume these visual checks.

**Device release.** Stopped scrolling. The Pixel's Wi-Fi and mobile-data settings were restored to their starting values and verified with Bluetooth on. The DX340 disconnected before its Wi-Fi could be restored. Its initial setting was on and its last verified setting was off. Check the owner's current preference on reconnect and restore the initial setting if still pending. The last paired offline sample was at 15:37:56. A final two-device audit was not possible. No playback or volume commands were sent. No Apple device was checked in this run.

**Local evidence.** The two local reports and the exported index passed the installation, scan, row, search and filter checks with the interrupted visit kept separate. The private reports, screenshots and device logs stay under ignored `artifacts/dec31-pixel42/`. Only ordinal evidence is shared. The Windows test data, simulated returns and GitHub checks are separate from physical observations.
