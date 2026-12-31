# Remote 38 on Pixel 9a and DX340

30–31 December 2026 · Windows · Hong Kong time. Follows [the local build and simulations](2026-12-30-remote38-artwork.md) and [the certificate installation](2026-12-30-physical-installation-certificates.md).

## In-place update and offline restart

**Verified.** Pixel 9a, Android 17, Remote 0.2.0 (37) `1520c5fc64fa…` and DX340, Android 13, Companion 0.1.0 (1) `69357cc72152…` were connected over USB. The Pixel reported 3,728 saved previews. Compared both installed APKs with the recorded digests and original signing identities. Verified the integrated Android Remote 38 APK's signature, application ID, launch activity, features and permissions. Used `adb install --no-incremental -r` only for the Pixel. The installed APK matched SHA-256 `9e5dd0971cc4c7b9d00ad64ce056598254f3cbb6d96314525275ccf715c01dad`. No difference in the app's data and first-install markers, permission flags, bond count or radio settings during the update. Companion stayed installed.

- 21:53. Both devices were offline with Bluetooth on. Wi-Fi on both and the Pixel data flag were temporarily off. The Pixel had no active subscription. Neither device had a default network or internet-capable transport. Restarted Remote into a new process. It automatically reconnected and retained the same 3,728 saved previews and the full scan's position at playlist 31.
- 21:58 and 22:05. Used the confirmed **Sync playlist artwork** action for playlists 5 and 31. Each was checked separately, with no song selection. The two dialogs reported 58/58 and 82/84. The saved full scan still showed 7,985 rows and 711 missing at playlist 31 after each. Setup showed 3,743 previews.
- 22:06. Force-stopped and relaunched the Pixel Remote again. A new process reconnected offline, still showing 3,743. Counts of distinct previews and counts of pictured song rows are different measures.

## What actually appeared on the phone

| Ordered Apple Music playlist | Before individual check | Check result | First scroll after restart | Scrolling back after the list loaded | Blank positions at end |
| --- | ---: | ---: | ---: | ---: | --- |
| 5 | 47/58 | 58/58 | 47/58 | 58/58 | None |
| 31 | 61/84 | 82/84 | 65/84 | 82/84 | 19, 58 |

**Verified.** The first scroll and return were separate visual observations. The Pixel showed all 142 ordered positions, with no disabled items. Captures used the Remote UI on the Pixel only. Each screen sample had matching row labels and geometry before and after capture. Successive views overlapped, and all six traversals matched the reference label order. No playback, volume, lyric, storage or approval commands. No source screen captures. Private local evidence stays under `artifacts/dec30-fresh/`.

- Playlist 5 retained all 47 pictured rows. Rows 17–19, 29–32 and 43–46 were blank on the first scroll and present on the return.
- Playlist 31 retained all 61 pictured rows. Rows 3–6 improved on the first scroll. Rows 16–18, 29–32, 43–45, 56–57, 59 and 69–72 appeared on return. The classifier flagged row 29 for review because the image contained only 179 sampled colors. A second stable Pixel view matched at 0.99996 correlation, with mean absolute channel difference 0.09/255. Direct inspection showed a dark picture with light central lettering. Rows 19 and 58 remained placeholders. Their visible labels repeat 1 and 33 respectively. A repeat is insufficient to assign the other row's artwork.
- In [the previous build](2026-12-30-remote37-offline.md), playlist 31 became invalid at the final scroll. In Remote 38, the final three rows appeared during normal browsing and all rows stayed enabled. The earlier dimmed rows 77–81 had much lower contrast. Treat them separately from direct enabled comparisons. Presence and agreement with an earlier Pixel image do not establish provider-level correctness for every cover.
- **Still delayed.** The app waits for a complete order before reusing some covers beyond a repeated boundary. Across both playlists 112/142 rows were pictured on the first scroll and 140/142 on the return. This difference matters when browsing from the top.

## Full scan resumed from playlist 31

**Completed with 14 deferrals.** At 22:20:29 selected **Resume** on the Pixel, preserving the existing progress and images. Stage 4 of 6 reopened Playlists and verified the saved order. The counter returned to 7,901 checked, 685 missing as it removed 84 provisional rows and 26 gaps before retrying playlist 31. The scan reached 32 at 22:21:46 with 7,985 checked and 687 missing. The new difference for playlist 31 is 82/84. The retry of playlist 31 finished without skipping it. Earlier completed lists keep their original counts in the full receipt even when individual checks have filled pictures since then.

## Playlist receipts

See the [combined 108-playlist index](2026-12-31-playlist-index.csv) for the full scan in order, including partial results, both pause times and the later visual checks.

**Physical Pixel scan.** The owner requested that a playlist be deferred only after two failures. The app rechecked the order when continuing. Deferring a list kept its saved pictures and removed its unfinished rows from the counters. Each completed result below uses the difference between the app totals on entry to that playlist and the next stage or playlist. These are scan results. They include duplicates and do not prove every tile rendered correctly after a restart. See the separate visual checks above and [playlists 1–30](2026-12-30-remote37-offline.md).

Through playlist 108, 64 lists completed in this part of the scan with 2,633 of 3,022 song rows pictured and 389 missing. The 14 deferred lists are excluded.

| Playlist | Checked | Pictured | Missing |
| ---: | ---: | ---: | ---: |
| 31 | 84 | 82 | 2 |
| 32 | 31 | 31 | 0 |
| 34 | 23 | 23 | 0 |
| 35 | 33 | 33 | 0 |
| 36 | 37 | 34 | 3 |
| 38 | 358 | 255 | 103 |
| 39 | 37 | 34 | 3 |
| 41 | 54 | 41 | 13 |
| 42 | 107 | 81 | 26 |
| 43 | 68 | 49 | 19 |
| 44 | 1 | 1 | 0 |
| 45 | 73 | 73 | 0 |
| 46 | 213 | 160 | 53 |
| 48 | 180 | 179 | 1 |
| 49 | 2 | 2 | 0 |
| 50 | 11 | 10 | 1 |
| 51 | 38 | 32 | 6 |
| 52 | 14 | 10 | 4 |
| 53 | 2 | 2 | 0 |
| 54 | 14 | 10 | 4 |
| 55 | 8 | 8 | 0 |
| 56 | 48 | 47 | 1 |
| 58 | 54 | 42 | 12 |
| 59 | 20 | 16 | 4 |
| 60 | 69 | 51 | 18 |
| 61 | 38 | 32 | 6 |
| 62 | 8 | 8 | 0 |
| 63 | 2 | 2 | 0 |
| 64 | 97 | 95 | 2 |
| 66 | 43 | 40 | 3 |
| 68 | 32 | 32 | 0 |
| 69 | 2 | 2 | 0 |
| 70 | 3 | 3 | 0 |
| 71 | 75 | 73 | 2 |
| 72 | 5 | 5 | 0 |
| 73 | 21 | 21 | 0 |
| 74 | 6 | 6 | 0 |
| 75 | 15 | 12 | 3 |
| 79 | 46 | 46 | 0 |
| 80 | 143 | 134 | 9 |
| 81 | 17 | 16 | 1 |
| 82 | 116 | 114 | 2 |
| 83 | 48 | 44 | 4 |
| 85 | 17 | 16 | 1 |
| 87 | 14 | 10 | 4 |
| 88 | 39 | 30 | 9 |
| 89 | 20 | 20 | 0 |
| 92 | 32 | 32 | 0 |
| 93 | 160 | 122 | 38 |
| 94 | 4 | 4 | 0 |
| 95 | 5 | 5 | 0 |
| 96 | 38 | 32 | 6 |
| 97 | 88 | 84 | 4 |
| 98 | 90 | 84 | 6 |
| 99 | 48 | 48 | 0 |
| 100 | 2 | 2 | 0 |
| 101 | 37 | 28 | 9 |
| 102 | 23 | 22 | 1 |
| 103 | 19 | 19 | 0 |
| 104 | 19 | 19 | 0 |
| 105 | 13 | 10 | 3 |
| 106 | 15 | 12 | 3 |
| 107 | 20 | 20 | 0 |
| 108 | 23 | 23 | 0 |

### Deferred after two attempts

Both attempts stopped at the same totals for each playlist below. These are provisional counts. Times are local to Hong Kong.

| Playlist | First pause | Second pause | Rows reached | Missing | Verification that failed |
| ---: | --- | --- | ---: | ---: | --- |
| 33 | 22:23:12 | 22:26:13 | 108 | 31 | Last page |
| 37 | 22:34:41 | 22:37:11 | 257 | 76 | Last page |
| 40 | 22:43:16 | 22:44:54 | 55 | 16 | Last page |
| 47 | 22:54:21 | 22:56:39 | 187 | 55 | Last page |
| 57 | 23:04:32 | 23:06:03 | 26 | 6 | Earlier rows on return |
| 65 | 23:13:11 | 23:14:41 | 14 | 4 | Last page |
| 67 | 23:17:10 | 23:18:44 | 43 | 13 | Last page |
| 76 | 23:25:44 | 23:27:33 | 68 | 19 | Last page |
| 77 | 23:31:13 | 23:32:46 | 30 | 10 | Last page |
| 78 | 23:35:33 | 23:37:17 | 40 | 12 | Last page |
| 84 | 23:45:14 | 23:47:04 | 80 | 23 | Last page |
| 86 | 23:49:38 | 23:51:30 | 71 | 22 | Last page |
| 90 | 23:55:53 | 23:57:49 | 96 | 28 | Last page |
| 91 | 23:59:37 | 00:01:25 | 45 | 15 | Last page |

**Playlist 33 detail.** Scrolled all 108 disabled rows on the paused Pixel after its second failure. Overlapping views agreed. The last two displayed labels were identical. This pattern can trigger the final-page rejection in tests. The Pixel observation alone cannot identify which individual check failed inside Remote. No song was selected.

**Playlists 76 and 77.** Also inspected all 68 and 30 disabled rows respectively on the paused Pixel after each second failure. The last nine labels in 76 corresponded to the labels first seen at positions 1, 7, 10, 36, 8, 11, 5, 67 and 68. In 77 they corresponded to 9, 23, 7, 6, 5, 4, 3, 2 and 30. Both had repeated opening labels and a unique last row. These are label comparisons. They cannot identify an unseen recording or supply an image. No titles, artwork or player UI captures are included in this report.

## Final scan and release

**Verified on the Pixel.** Resume ran from 22:20:29 on 30 December to the first observed idle screen at 00:31:52 on 31 December, including retries and review. All 78 ordinals from 31 through 108 were observed. Each of the 14 deferred lists paused twice at the same count before the operator used **Skip playlist**. No other playlist was skipped. The two pauses at 91 straddled midnight. The 1,120 provisional rows and 330 provisional gaps from the deferred lists are excluded from all completed counts below.

At **00:18:05** the Pixel opened Albums with 10,923 checked and 1,074 missing. At **00:30:51** it opened Artists with 12,197 checked and 1,716 missing. The last in-progress read was 12,348 and 1,766. The finished **Artwork checked** panel on the Pixel showed **12,366 checked · 1,769 missing · 14 playlists skipped**. This final receipt was read directly from the visible panel because the Android accessibility tree exposed the button but omitted the totals.

| Completed part of the same scan | Rows | Pictured | Missing |
| --- | ---: | ---: | ---: |
| Playlist headings, carried forward | 108 | 108 | 0 |
| Songs, carried forward | 4,329 | 4,329 | 0 |
| Playlists 1–30, carried forward | 3,464 | 2,779 | 685 |
| Playlists 31–108, 64 completed | 3,022 | 2,633 | 389 |
| Albums | 1,274 | 632 | 642 |
| Artists | 169 | 116 | 53 |
| **Final** | **12,366** | **10,597** | **1,769** |

The 94 completed playlist interiors contributed 5,412 pictured song rows out of 6,486. The full receipt combines the [earlier Remote 37 stages](2026-12-30-remote37-offline.md) with the Remote 38 resume. It can count one cover on many rows, and earlier counts can remain out of date after a targeted repair. At 00:33:20, **Setup** on the connected Pixel showed **5,366 previews saved**. This was 1,638 more than before the in-place upgrade and 1,623 more than at the second offline restart. The count does not establish that each picture was correct or that every newly saved picture survives a later restart.

**Verified settings.** All 108 samples between the offline switch at 21:53:19 and the pre-restore reading at 00:33:27 showed Bluetooth on, both Wi-Fi settings off, no internet route and the Pixel data flag off. These are individual samples. Both devices were awake and USB-powered in all 50 full-scan health readings. At 00:33:43, Wi-Fi on both devices had reconnected with validated default networks. The Pixel mobile data setting was back on, still with no active subscription. Bluetooth stayed on and airplane mode off. At 00:33:45 the recorded install/data markers, grants, bond count, device and radio checks matched the baseline. Both media sessions reported paused. Devices released.

**Local evidence.** `artifacts/dec30-fresh/` contains the cropped final Pixel receipt `offline38-receipt.png`, `finished38.jsonl`, the per-stage `events.jsonl`, `deferred38.jsonl`, `disabled38.jsonl`, `health.jsonl` and the `upgrade38/` recorded baseline, network observations, restoration and after-scan checks. These files stay local. No source playback, volume, lyrics, background sleep, offline audio, iPhone, Watch or CI result is inferred here.

**Follow-up.** The [separate Remote 39 update](2026-12-30-direct-approval.md#physical-results-on-31-december-2026) verified 5,366 saved previews again after a cold start. The [local build 40 report](2026-12-31-playlist-retry.md) covers automatic playlist retries and tests with generated images. Both are separate from the manual retries documented above.
