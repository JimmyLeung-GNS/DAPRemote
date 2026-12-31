# Remote 37 offline artwork scan

30 December 2026 · Windows · Hong Kong times. Follows the [Remote 35 and 36 device checks](2026-12-30-remote35-offline.md). This report separates the phone build, simulated Bluetooth results, live scan counters and visible offline pictures.

## Scope and controls

- **Pixel 9a, Android 17.** The owner approved Remote 37 in place and a fresh offline scan keeping the saved images. This is the artwork-only variant based on `fdeae648` and the 36 artwork fixes. Its Bluetooth protocol is compatible with the existing Companion. The separate checkout changes to app authentication, privacy and certificate setup are not in this APK. Do not install a checkout build over either member of this pair without checking compatibility and original signing identities.
- **DX340, Android 13.** Companion `30d028ed249e…` stayed installed throughout this check. The confirmed foreground artwork scan can wake the player, browse Apple Music Downloads and scroll. No additional permissions, automatic source reads outside that interaction, playback, volume, online lyric lookups, downloads or music file changes were requested. No new iPhone or Watch device results.
- **Before updating** the Pixel showed Connected and 3,219 saved previews. Both devices had working Wi-Fi and Bluetooth on. The Pixel mobile data setting was on without an active subscription. At 19:09 both had Wi-Fi off, the Pixel mobile data setting off, Bluetooth on, no internet-capable transport and no active default network.

## What changed

- For a short playlist whose header scrolls but whose entire numbered song list stays the same, verify the exact ordered rows and new controls. Treat this as display only. A later tap first needs a fresh matching opening page. An incorrect position, an altered track, a changed parent or a reused control invalidates the read. This targets the Remote 36 stop at playlist 11.
- For unnumbered rows, use a numbered opening and a verified sequence of overlaps. A repeated page boundary needs more than one matching label. When a repeated song is otherwise ambiguous, only a distinct surrounding sequence can identify its picture. The return proves the entire window. A live picture wins. No display proof can supply a press, a lyric target or a search term.
- Remember eligible matches from the complete, unfiltered Songs pass through a restart of Remote. One bounded, temporary file stores opaque hashes and layout flags in the existing private cover store. A matching progress record, same player and Apple Music session, confirmed Resume, verified playlist order, source slot and JPEG are required. Ambiguous credits, changed pictures and damaged state are left out. Older progress records still work but lack the new matches. **Start over** creates a new inventory while keeping pictures. Completion or **Clear covers** retires the associated matches.

## Local verification

The in-place APK was built and tested in the isolated `work/dec30-fresh/r37/phone` tree using Flutter 3.41.4. Generated APKs, raw captures, labels and private per-row diagnostics stay outside Git.

| Check | Result |
| --- | --- |
| Focused Flutter artwork, paging, cache, reopen and playlist cases | **815 passed**. Includes 24 restart, replacement and duplicate cases. The pre-fix restart reproduction failed. |
| `flutter analyze --no-pub` | **Passed** after fixing 30 brace lint findings. |
| `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m` | **2,631 passed**. These include synthetic Android and iOS interface tests. |
| 449 forward Songs page shapes, 1,531 seeded previews, synthetic data, a 116-row playlist and no new images on the cold visit | **115 correct, one blank, zero wrong**. The source data deliberately leaves one row without enough evidence. |
| 58-row synthetic playlist with the observed repeat pattern and distinct images per occurrence | **11/11 target pictures** when supplied in the return windows. Reordering, stale IDs, missing positions and ambiguous matches were rejected in negative cases. No physical recovery count is inferred. |
| `flutter build apk --release --no-pub` | **Passed**. SHA-256 `2d21f58ac5767ee11b260b718330f50c4bca942342eb0eed8e98a5cf1b69dbc8`. |

The working checkout, including the separate authentication changes, also passed analysis and **2,643 Flutter tests** in the initial check. That checkout was not used to update either device.

## Hardware timeline

**Installed and reconnected.** The live Remote 36 APK matched the original signer and its previous readback. Remote 37 matched the package, original signer, launcher, features and permissions. At 19:10 ADB reported success for the in-place update. The installed APK matched the SHA-256 above and the original signer. First-install and data markers, grants, bond count and radio settings matched before and after. Setup reconnected to the DX340 and showed **3,219 saved previews**. The previous checkpoint still offered Resume at playlist 11.

At 19:11:17 the Pixel confirmed **Start over** in the existing Resume dialog. The scan began at zero, retaining saved pictures. It reported all 108 playlist headings with artwork and entered the Songs pass. Headings, interior rows and distinct stored images measure different things. A run still in progress cannot prove complete coverage.

## Fresh scan on the Pixel

**Verified through playlist 30.** The Pixel showed 4,437 checked with no missing rows at 19:37:33, when it began playlist 1. This includes 108 headings and 4,329 rows reported by Songs. The earlier 4,328-row capture is a different visit. At 20:03:35 it reached playlist 31 with 7,901 checked and 685 missing, including 3,464 rows inside the first 30 playlists. Of those interior rows 2,779 had artwork. The measurements below use differences between successive start counts observed on the Pixel. Rows may refer to the same track or image in several lists.

| Playlist | Rows | With artwork | Missing |
| ---: | ---: | ---: | ---: |
| 1 | 7 | 7 | 0 |
| 2 | 991 | 726 | 265 |
| 3 | 70 | 67 | 3 |
| 4 | 9 | 9 | 0 |
| 5 | 58 | 47 | 11 |
| 6 | 79 | 79 | 0 |
| 7 | 1,026 | 738 | 288 |
| 8 | 79 | 79 | 0 |
| 9 | 10 | 10 | 0 |
| 10 | 17 | 17 | 0 |
| 11 | 1 | 1 | 0 |
| 12 | 178 | 131 | 47 |
| 13 | 120 | 105 | 15 |
| 14 | 9 | 9 | 0 |
| 15 | 34 | 27 | 7 |
| 16 | 54 | 54 | 0 |
| 17 | 172 | 130 | 42 |
| 18 | 24 | 24 | 0 |
| 19 | 3 | 3 | 0 |
| 20 | 33 | 32 | 1 |
| 21 | 10 | 10 | 0 |
| 22 | 5 | 5 | 0 |
| 23 | 1 | 1 | 0 |
| 24 | 7 | 7 | 0 |
| 25 | 22 | 22 | 0 |
| 26 | 33 | 27 | 6 |
| 27 | 364 | 364 | 0 |
| 28 | 20 | 20 | 0 |
| 29 | 12 | 12 | 0 |
| 30 | 16 | 16 | 0 |

- Playlist 11 advanced at 19:50:06 with one row and zero gaps. Remote 36 had stopped there. Lists 6 and 8 went from 18 missing each to zero and list 3 went from four to three. List 7 reported 1,026 rows this time and 1,022 earlier. Treat those totals separately.
- The 265 gaps in playlist 2 and 11 in playlist 5 remained in the counters. No backward pass appeared in the samples of these two lists. On playlist 27, the count fell from 82 gaps at the first observed backward page to zero by the next playlist. The Pixel's scan counters alone cannot explain the differences.
- **Paused, playlist 31.** At 20:04:19 the phone reported “Couldn’t verify the last playlist page” with 7,985 checked and 711 missing. That includes 84 provisional rows and 26 gaps from the unfinished list. The last Companion counters showed page 7, nine unnumbered rows, stable layout and labels, eight image references, no new JPEGs and no next page. Those counts alone do not identify the songs. No playlist was skipped. Playlists 31–108, Albums and Artists are unfinished in this run.
- **Cold restart verified.** At 20:05:03 Setup showed **3,727** distinct saved previews, 508 more than at the start. Only Remote was force-stopped, then launched into a new process. It reconnected to the DX340 and showed the same **3,727** at 20:05:25 with both devices offline. The owner’s music and the Companion installation stayed in place. A stable preview count cannot prove that every association is correct.

## Pixel Library after a cold restart

Both devices stayed offline. Remote reopened Apple Music through the existing Bluetooth library controls. These explicit folder visits can wake the player. The counts below refer to the Pixel’s visible song and playlist tiles. They are separate from the Companion’s page counters, the number of files saved in Setup and audio tests.

The audit compared ordered row labels and stable row bounds on both sides of each Pixel screen capture. Neighbouring views had to agree at the overlap. Clipped tiles were measured again when fully visible. The final frame was repeated twice for an end check on valid lists. Historical picture comparisons used a 12 × 12 RGB sample, correlation above 0.85 and mean absolute channel difference below 27. A match to an older Pixel tile verifies continuity. The owner’s playlist names, private screenshots, row hashes and player diagnostics stay outside Git.

| Pixel list | Frames | Visible covers | Remaining or comparison |
| --- | ---: | ---: | --- |
| Playlist headings | 24 | 108/108 | All 35 previously blank positions now have pictures. 70/70 independently comparable player samples matched. The other 38 have no corresponding visual reference in this comparison. |
| Playlist 2 | 176 | 726/991 | All 991 labels aligned with the previous visit. The same 265 blanks remained. Row 985 filled in on the final scroll. |
| Playlist 3 | 17 | 67/70 | Recovered row 46 and retained all 66 previously visible pictures. Missing 29, 30, 56. |
| Playlist 5 | 15 | 47/58 | Same 47 as Remote 36, all matched. Still missing 17–19, 29–32, 43–46. |
| Playlist 6 | 18 | 79/79 | The earlier scan reported 18 gaps. |
| Playlist 8 | 17 | 79/79 | The earlier scan reported 18 gaps. |
| Playlist 11 | 3 | 1/1 | Small playlist that interrupted Remote 36. |
| Playlist 31 | 15 + 1 disabled | 58/84 provisional | The phone invalidated the list on the last scroll. The disabled frame adds five positions to the first 79 and completes the clipped tile. Rows 82–84 matched the placeholder shape at 0.9969 correlation. No valid end or automatic continuation. |

### Reproductions

- **Playlist 5.** The repeat pattern alone was insufficient to reproduce the missing pictures. On the cold visit the Companion reported windows of 5, 15, 14, 14, 14 and 9 rows. The opening had positions 1–5. Later frames had no positions. The ordered labels and gaps fit 5–19, 19–32, 32–45, 45–58 and 50–58. This leaves a single repeated song at two page boundaries. The earlier synthetic run allowed two shared rows. The final nine are a shorter scroll over existing rows, not nine new songs.
- **Playlist 31.** Reproduced the failure on a normal visit outside full Sync. The last two views had 14 and 9 unnumbered rows. The last view had no next page, stable labels and eight references. The Pixel reported **List changed**. The final nine displayed labels occur together once, but 79, 80, 81 and 83 repeat 74, 73, 69 and 72 respectively. Remote 37 required every individual row in the final scroll to be unique in the playlist. This is consistent with the failure. A regression test with the same pattern and synthetic row keys reproduces it. No disabled row was selected. The audit returned through **Reload Playlists**.
- **Playlist 3.** The first 70 labels also match playlist 2 in order. Rows 29–30 and 55–56 form consecutive identical pairs. Matching labels alone cannot tell which picture belongs to each recording.

- **Playlist 2.** Of the 726 visible rows, 723 matched Remote 36 on the last available tile. Rows 1–3 had earlier samples with identical 12 × 12 pixels on both visits. An older moving frame made the last readings for those three unreliable. These checks compare continuity only. They do not independently verify the artwork for each recording. Of the 265 remaining gaps, 161 share a display label and 104 do not.
- **Scope.** In the six completed song lists above, 999 of 1,278 rows had pictures, leaving 279 blanks. The 108 playlist headings and the invalidated playlist 31 are separate. Lists 1, 4, 7, 9–10, 12–30 and 32–108 were not visually audited here. The source had no playback request during the audit.

## End of this check

**Verified at 20:59 HKT.** The Pixel showed a Bluetooth connection to the DX340 and **3,728 previews** in Setup at 20:59:27. The 68 network samples from 19:09:33 through 20:59:34 showed both devices offline with Bluetooth on. Wi-Fi was restored on both, along with the Pixel data toggle. At 20:59:55 Android reported a validated default network on both. The Pixel had no active data subscription. No additional Resume, Skip, Clear covers or store submission was performed.

**Later work is separate.** See the [coordinated installation certificate report](2026-12-30-physical-installation-certificates.md) before touching either device. These observations pertain to the Remote 37 artwork APK above. A different Remote 37 and Companion are used for the certificate checks. Never install the legacy artwork-only test APK on a certificate-enabled pair.
